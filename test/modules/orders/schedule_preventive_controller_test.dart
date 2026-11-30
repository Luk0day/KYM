import 'package:flutter_test/flutter_test.dart';
import 'package:kym/modules/equipment/domain/entities/equipment.dart';
import 'package:kym/modules/equipment/domain/entities/equipment_status.dart';
import 'package:kym/modules/orders/domain/entities/maintenance_order.dart';
import 'package:kym/modules/orders/domain/errors/schedule_failure.dart';
import 'package:kym/modules/orders/domain/usecases/duplicate_preventive.dart';
import 'package:kym/modules/orders/domain/usecases/schedule_preventive.dart';
import 'package:kym/modules/orders/presenter/controllers/schedule_preventive_controller.dart';
import 'package:kym/modules/orders/presenter/utils/schedule_messages.dart';
import 'package:kym/modules/stores/domain/entities/store.dart';
import 'package:kym/modules/technicians/domain/entities/technician.dart';
import 'package:kym/modules/technicians/domain/errors/technician_failure.dart';
import 'package:kym/modules/technicians/domain/usecases/list_store_technicians.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/equipment_fakes.dart';
import '../../support/schedule_fakes.dart';

Equipment machine({
  String id = 'e1',
  String storeId = 's1',
  String name = 'Câmara fria',
}) => Equipment(
  id: id,
  storeId: storeId,
  name: name,
  qrToken: 'qr-$id',
  status: EquipmentStatus.operando,
  createdAt: DateTime(2026),
);

Store store(String id, String name, {bool active = true}) => Store(
  id: id,
  name: name,
  qrToken: 'qr-$id',
  active: active,
  createdAt: DateTime(2026),
);

void main() {
  setUpAll(registerScheduleFallbacks);

  late MockOrderRepository orders;
  late FakeEquipmentRepository equipment;
  late FakeStoreRepository stores;
  late QueuedTechnicianRepository technicians;

  setUp(() {
    orders = MockOrderRepository();
    stubCreate(orders);
    equipment = FakeEquipmentRepository([
      machine(),
      machine(id: 'e2', name: 'Freezer'),
      machine(id: 'e3', storeId: 's2', name: 'Split'),
    ]);
    stores = FakeStoreRepository([
      store('s1', 'Loja Centro'),
      store('s2', 'Loja Sul'),
      store('s3', 'Loja Fechada', active: false),
    ]);
    technicians = QueuedTechnicianRepository([
      [lucas, marina],
    ]);
  });

  SchedulePreventiveController build(ScheduleRequest request) {
    final schedule = SchedulePreventive(orders, equipment, clock: () => today);
    final controller = SchedulePreventiveController(
      schedule: schedule,
      duplicate: DuplicatePreventive(orders, schedule),
      listTechnicians: ListStoreTechnicians(technicians),
      stores: stores,
      equipment: equipment,
      user: gestor,
      request: request,
      clock: () => today,
    );
    addTearDown(controller.dispose);
    return controller;
  }

  group('aberta pelo equipamento', () {
    test('carrega equipamento, loja e técnicos', () async {
      final c = build(const ScheduleFromEquipment('e1'));
      await c.load();

      expect(c.status, ScheduleLoadStatus.ready);
      expect(c.equipment?.name, 'Câmara fria');
      expect(c.store?.name, 'Loja Centro');
      expect(c.techniciansStatus, TechniciansStatus.ready);
      expect(c.technicians, [lucas, marina]);
      expect(c.technicianId, isNull);
      expect(c.choosesEquipment, isFalse);
      expect(c.isDuplicate, isFalse);
      expect(technicians.calls, ['s1']);
    });

    test('com um técnico só, ele já vem escolhido', () async {
      technicians.responses
        ..clear()
        ..add([lucas]);
      final c = build(const ScheduleFromEquipment('e1'));
      await c.load();

      expect(c.technicianId, 'tec-1');
    });

    test('equipamento fora do aparelho', () async {
      final c = build(const ScheduleFromEquipment('sumiu'));
      await c.load();

      expect(c.status, ScheduleLoadStatus.equipmentMissing);
    });

    test('erro ao ler o banco local', () async {
      equipment = FakeEquipmentRepository()..error = StateError('x');
      stores = _ThrowingStores();
      final c = build(const ScheduleFromAgenda());
      await c.load();

      expect(c.status, ScheduleLoadStatus.error);
    });

    test('sem internet mostra offline e tenta de novo', () async {
      technicians.responses
        ..clear()
        ..addAll([
          const TechnicianFailure(TechnicianFailureType.network),
          [lucas],
        ]);
      final c = build(const ScheduleFromEquipment('e1'));
      await c.load();
      expect(c.techniciansStatus, TechniciansStatus.offline);

      await c.loadTechnicians();
      expect(c.techniciansStatus, TechniciansStatus.ready);
      expect(c.technicians, [lucas]);
    });

    test('erro do servidor vira erro', () async {
      technicians.responses
        ..clear()
        ..add(const TechnicianFailure(TechnicianFailureType.server));
      final c = build(const ScheduleFromEquipment('e1'));
      await c.load();

      expect(c.techniciansStatus, TechniciansStatus.error);
    });

    test('salva com data, técnico e descrição', () async {
      final c = build(const ScheduleFromEquipment('e1'));
      await c.load();
      c
        ..selectTechnician('tec-2')
        ..selectDate(DateTime(2026, 12, 3, 23))
        ..changeDescription('Limpeza');

      final order = await c.submit();

      expect(order, isNotNull);
      final created =
          verify(() => orders.create(captureAny())).captured.single as NewOrder;
      expect(created.assignedTo, 'tec-2');
      expect(created.scheduledFor, DateTime(2026, 12, 3));
      expect(created.description, 'Limpeza');
      expect(c.saving, isFalse);
      expect(c.failure, isNull);
    });

    test('guarda só o dia escolhido', () async {
      final c = build(const ScheduleFromEquipment('e1'));
      await c.load();
      c.selectDate(DateTime(2026, 12, 3, 22, 15));

      expect(c.date, DateTime(2026, 12, 3));
      expect(c.today, DateTime(2026, 11, 29));
    });

    test('sem data não salva e diz o motivo', () async {
      final c = build(const ScheduleFromEquipment('e1'));
      await c.load();
      c.selectTechnician('tec-1');

      expect(await c.submit(), isNull);
      expect(c.failure, ScheduleFailureType.missingDate);
      expect(scheduleFailureMessage(c.failure!), 'Escolha a data.');

      c.selectDate(DateTime(2026, 12, 3));
      expect(c.failure, isNull);
    });

    test('erro ao gravar vira saveFailed', () async {
      when(() => orders.create(any())).thenThrow(StateError('disco'));
      final c = build(const ScheduleFromEquipment('e1'));
      await c.load();
      c
        ..selectTechnician('tec-1')
        ..selectDate(DateTime(2026, 12, 3));

      expect(await c.submit(), isNull);
      expect(c.saveFailed, isTrue);
    });
  });

  group('aberta pela agenda', () {
    test('lista só lojas ativas e espera a loja para os técnicos', () async {
      final c = build(const ScheduleFromAgenda());
      await c.load();

      expect(c.choosesEquipment, isTrue);
      expect(c.storeOptions.map((s) => s.name), ['Loja Centro', 'Loja Sul']);
      expect(c.techniciansStatus, TechniciansStatus.idle);
      expect(technicians.calls, isEmpty);
    });

    test('escolher a loja carrega equipamentos e técnicos', () async {
      final c = build(const ScheduleFromAgenda());
      await c.load();

      await c.selectStore(c.storeOptions.first);
      expect(c.equipmentOptions.map((e) => e.id), ['e1', 'e2']);
      expect(c.techniciansStatus, TechniciansStatus.ready);

      c.selectEquipment(c.equipmentOptions.last);
      c.selectTechnician('tec-1');
      await c.selectStore(c.storeOptions.last);

      expect(c.equipment, isNull);
      expect(c.technicianId, isNull);
      expect(c.equipmentOptions.map((e) => e.id), ['e3']);
      expect(technicians.calls, ['s1', 's2']);
    });

    test('escolher a mesma loja não recarrega', () async {
      final c = build(const ScheduleFromAgenda());
      await c.load();
      await c.selectStore(c.storeOptions.first);
      await c.selectStore(c.storeOptions.first);

      expect(technicians.calls, ['s1']);
    });

    test('limpar a loja limpa o resto', () async {
      final c = build(const ScheduleFromAgenda());
      await c.load();
      await c.selectStore(c.storeOptions.first);
      await c.selectStore(null);

      expect(c.store, isNull);
      expect(c.equipmentOptions, isEmpty);
      expect(c.techniciansStatus, TechniciansStatus.idle);
      await c.loadTechnicians();
      expect(technicians.calls, ['s1']);
    });

    test('sem equipamento escolhido não salva', () async {
      final c = build(const ScheduleFromAgenda());
      await c.load();
      await c.selectStore(c.storeOptions.first);
      c
        ..selectTechnician('tec-1')
        ..selectDate(DateTime(2026, 12, 3));

      expect(await c.submit(), isNull);
      expect(c.failure, ScheduleFailureType.missingEquipment);
    });

    test('erro ao listar equipamentos vira erro', () async {
      final c = build(const ScheduleFromAgenda());
      await c.load();
      equipment.error = StateError('x');
      await c.selectStore(c.storeOptions.first);

      expect(c.status, ScheduleLoadStatus.error);
    });
  });

  group('duplicar', () {
    final source = MaintenanceOrder(
      id: 'origem',
      equipmentId: 'e1',
      storeId: 's1',
      type: OrderType.preventiva,
      status: OrderStatus.concluida,
      description: ' Limpeza dos filtros ',
      scheduledFor: DateTime(2026, 9, 1, 14, 30),
      assignedTo: 'tec-2',
      createdAt: DateTime(2026, 8, 1),
      updatedAt: DateTime(2026, 9, 1),
    );

    setUp(() {
      when(() => orders.findById('origem')).thenAnswer((_) async => source);
    });

    test('traz técnico e descrição da original', () async {
      final c = build(DuplicateOrder(source));
      await c.load();

      expect(c.isDuplicate, isTrue);
      expect(c.technicianId, 'tec-2');
      expect(c.description, 'Limpeza dos filtros');
      expect(c.date, isNull);
    });

    test('técnico que saiu da loja não vem escolhido', () async {
      technicians.responses
        ..clear()
        ..add([lucas, const Technician(id: 'tec-9', name: 'Outro')]);
      final c = build(DuplicateOrder(source));
      await c.load();

      expect(c.technicianId, isNull);
    });

    test(
      'técnico que saiu da loja: salvar sem escolher pede o técnico',
      () async {
        technicians.responses
          ..clear()
          ..add([lucas, const Technician(id: 'tec-9', name: 'Outro')]);
        final c = build(DuplicateOrder(source));
        await c.load();
        c.selectDate(DateTime(2026, 12, 10));

        expect(await c.submit(), isNull);
        expect(c.failure, ScheduleFailureType.missingTechnician);
        verifyNever(() => orders.create(any()));
      },
    );

    test('offline: salvar sem técnico não grava a cópia', () async {
      technicians.responses
        ..clear()
        ..add(const TechnicianFailure(TechnicianFailureType.network));
      final c = build(DuplicateOrder(source));
      await c.load();
      c.selectDate(DateTime(2026, 12, 10));

      expect(c.techniciansStatus, TechniciansStatus.offline);
      expect(await c.submit(), isNull);
      expect(c.failure, ScheduleFailureType.missingTechnician);
      verifyNever(() => orders.create(any()));
    });

    test('salva a cópia com a nova data e a descrição editada', () async {
      final c = build(DuplicateOrder(source));
      await c.load();
      c
        ..selectDate(DateTime(2026, 12, 10))
        ..changeDescription('Limpeza e troca do filtro');

      expect(await c.submit(), isNotNull);
      final created =
          verify(() => orders.create(captureAny())).captured.single as NewOrder;
      expect(created.scheduledFor, DateTime(2026, 12, 10));
      expect(created.assignedTo, 'tec-2');
      expect(created.description, 'Limpeza e troca do filtro');
    });
  });

  test('não salva duas vezes ao mesmo tempo', () async {
    final c = build(const ScheduleFromEquipment('e1'));
    await c.load();
    c
      ..selectTechnician('tec-1')
      ..selectDate(DateTime(2026, 12, 3));

    final first = c.submit();
    expect(c.saving, isTrue);
    expect(await c.submit(), isNull);
    expect(await first, isNotNull);
    verify(() => orders.create(any())).called(1);
  });

  test('mensagens e iniciais', () {
    for (final type in ScheduleFailureType.values) {
      expect(scheduleFailureMessage(type), isNotEmpty);
    }
    expect(technicianInitials('Lucas Gomes'), 'LG');
    expect(technicianInitials('ana maria souza'), 'AS');
    expect(technicianInitials('Lucas'), 'L');
    expect(technicianInitials('  '), '');
    expect(twoDigits(7), '07');
  });
}

class _ThrowingStores extends FakeStoreRepository {
  @override
  Stream<List<Store>> watchAll() => Stream.error(StateError('x'));
}
