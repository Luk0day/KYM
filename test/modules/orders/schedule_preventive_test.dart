import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/database/app_database.dart' as local;
import 'package:kym/modules/auth/domain/entities/authenticated_user.dart';
import 'package:kym/modules/auth/domain/entities/user_role.dart';
import 'package:kym/modules/equipment/infra/repositories/equipment_repository_impl.dart';
import 'package:kym/modules/orders/domain/entities/maintenance_order.dart';
import 'package:kym/modules/orders/domain/errors/schedule_failure.dart';
import 'package:kym/modules/orders/domain/usecases/schedule_preventive.dart';
import 'package:kym/modules/orders/infra/repositories/order_repository_impl.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/schedule_fakes.dart';

void main() {
  setUpAll(registerScheduleFallbacks);

  late MockOrderRepository orders;
  late MockEquipmentRepository equipment;
  late SchedulePreventive schedule;

  setUp(() {
    orders = MockOrderRepository();
    equipment = MockEquipmentRepository();
    schedule = SchedulePreventive(orders, equipment, clock: () => today);
    when(() => equipment.findById('eq-1'))
        .thenAnswer((_) async => equipmentFor());
    stubCreate(orders);
  });

  Future<MaintenanceOrder> run({
    AuthenticatedUser scheduler = gestor,
    String? equipmentId = 'eq-1',
    DateTime? scheduledFor,
    String? technicianId = 'tec-1',
    String? description,
  }) => schedule(
    scheduler: scheduler,
    equipmentId: equipmentId,
    scheduledFor: scheduledFor ?? DateTime(2026, 12, 3, 14),
    technicianId: technicianId,
    description: description,
  );

  Future<void> expectFailure(
    Future<Object?> Function() action,
    ScheduleFailureType type,
  ) async {
    await expectLater(action(), throwsA(isScheduleFailure(type)));
    verifyNever(() => orders.create(any()));
  }

  test('cria preventiva agendada para o técnico, aberta pelo gestor', () async {
    final order = await run(description: '  Limpeza dos filtros  ');

    final created =
        verify(() => orders.create(captureAny())).captured.single as NewOrder;
    expect(created.type, OrderType.preventiva);
    expect(created.status, OrderStatus.agendada);
    expect(created.equipmentId, 'eq-1');
    expect(created.storeId, 'loja-1');
    expect(created.openedBy, 'gestor-1');
    expect(created.assignedTo, 'tec-1');
    expect(created.scheduledFor, DateTime(2026, 12, 3));
    expect(created.description, 'Limpeza dos filtros');
    expect(order.status, OrderStatus.agendada);
  });

  test('a loja vem do equipamento escolhido', () async {
    when(() => equipment.findById('eq-2'))
        .thenAnswer((_) async => equipmentFor(id: 'eq-2', storeId: 'loja-9'));

    final order = await run(equipmentId: 'eq-2');

    expect(order.storeId, 'loja-9');
  });

  test('descrição em branco não é gravada', () async {
    final order = await run(description: '   ');

    expect(order.description, isNull);
  });

  test('aceita hoje, mesmo num horário que já passou', () async {
    final order = await run(scheduledFor: DateTime(2026, 11, 29, 8));

    expect(order.scheduledFor, DateTime(2026, 11, 29));
  });

  group('não agenda', () {
    for (final role in [UserRole.tecnico, UserRole.lojista]) {
      test('quem não é gestor (${role.name})', () async {
        await expectFailure(
          () => run(
            scheduler: AuthenticatedUser(
              id: 'u',
              email: 'u@kym.test',
              role: role,
            ),
          ),
          ScheduleFailureType.notAllowed,
        );
      });
    }

    test('sem equipamento', () async {
      await expectFailure(
        () => run(equipmentId: null),
        ScheduleFailureType.missingEquipment,
      );
      await expectFailure(
        () => run(equipmentId: ''),
        ScheduleFailureType.missingEquipment,
      );
    });

    test('sem data', () async {
      await expectFailure(
        () => schedule(
          scheduler: gestor,
          equipmentId: 'eq-1',
          scheduledFor: null,
          technicianId: 'tec-1',
        ),
        ScheduleFailureType.missingDate,
      );
    });

    test('com data no passado', () async {
      await expectFailure(
        () => run(scheduledFor: DateTime(2026, 11, 28, 23, 59)),
        ScheduleFailureType.pastDate,
      );
    });

    test('sem técnico', () async {
      await expectFailure(
        () => run(technicianId: null),
        ScheduleFailureType.missingTechnician,
      );
      await expectFailure(
        () => run(technicianId: ''),
        ScheduleFailureType.missingTechnician,
      );
    });

    test('com equipamento que não está no aparelho', () async {
      when(() => equipment.findById('sumiu')).thenAnswer((_) async => null);

      await expectFailure(
        () => run(equipmentId: 'sumiu'),
        ScheduleFailureType.equipmentNotFound,
      );
    });
  });

  test('erro ao gravar no banco local sobe para quem chamou', () async {
    when(() => orders.create(any())).thenThrow(StateError('disco cheio'));

    await expectLater(run(), throwsStateError);
  });

  test('a falha descreve o tipo', () {
    expect(
      const ScheduleFailure(ScheduleFailureType.pastDate).toString(),
      'ScheduleFailure: pastDate',
    );
  });

  group('com o banco local de verdade', () {
    late local.AppDatabase db;

    setUp(() async {
      db = local.AppDatabase.forTesting(NativeDatabase.memory());
      await db.storesDao.upsert(
        local.StoresCompanion.insert(
          id: 'loja-1',
          name: 'Centro',
          qrToken: 'q1',
        ),
      );
      await db.equipmentsDao.upsert(
        local.EquipmentsCompanion.insert(
          id: 'eq-1',
          storeId: 'loja-1',
          name: 'Câmara fria',
          qrToken: 'q-eq-1',
        ),
      );
    });

    tearDown(() => db.close());

    test('grava a ordem e enfileira o envio em nome do gestor', () async {
      final repository = OrderRepositoryImpl(
        db,
        idGenerator: () => 'ordem-1',
        clock: () => today,
      );
      final useCase = SchedulePreventive(
        repository,
        EquipmentRepositoryImpl(db.equipmentsDao),
        clock: () => today,
      );

      await useCase(
        scheduler: gestor,
        equipmentId: 'eq-1',
        scheduledFor: DateTime(2026, 12, 3, 14),
        technicianId: 'tec-1',
      );

      final agenda = await repository.watchAgenda(assignedTo: 'tec-1').first;
      expect(agenda.single.order.id, 'ordem-1');
      expect(agenda.single.storeName, 'Centro');

      final queued = (await db.outboxDao.listPending()).single;
      expect(queued.userId, 'gestor-1');
      final payload = jsonDecode(queued.payload) as Map<String, dynamic>;
      expect(payload['type'], 'preventiva');
      expect(payload['status'], 'agendada');
      expect(payload['opened_by'], 'gestor-1');
      expect(payload['assigned_to'], 'tec-1');
      expect(payload['store_id'], 'loja-1');
      expect(payload['scheduled_for'], '2026-12-03');
    });

    test('agendada às 21h ou depois continua no mesmo dia', () async {
      final repository = OrderRepositoryImpl(
        db,
        idGenerator: () => 'ordem-noite',
        clock: () => today,
      );
      final useCase = SchedulePreventive(
        repository,
        EquipmentRepositoryImpl(db.equipmentsDao),
        clock: () => today,
      );

      final order = await useCase(
        scheduler: gestor,
        equipmentId: 'eq-1',
        scheduledFor: DateTime(2026, 12, 3, 23, 30),
        technicianId: 'tec-1',
      );

      expect(order.scheduledFor, DateTime(2026, 12, 3));
      final queued = (await db.outboxDao.listPending()).single;
      final payload = jsonDecode(queued.payload) as Map<String, dynamic>;
      expect(payload['scheduled_for'], '2026-12-03');
    });
  });
}
