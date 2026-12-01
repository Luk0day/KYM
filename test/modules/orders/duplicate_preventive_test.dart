import 'package:flutter_test/flutter_test.dart';
import 'package:kym/modules/orders/domain/entities/maintenance_order.dart';
import 'package:kym/modules/orders/domain/errors/schedule_failure.dart';
import 'package:kym/modules/orders/domain/usecases/duplicate_preventive.dart';
import 'package:kym/modules/orders/domain/usecases/schedule_preventive.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/schedule_fakes.dart';

MaintenanceOrder source({
  OrderType type = OrderType.preventiva,
  String? assignedTo = 'tec-1',
}) => MaintenanceOrder(
  id: 'origem',
  equipmentId: 'eq-1',
  storeId: 'loja-1',
  type: type,
  status: OrderStatus.concluida,
  description: 'Limpeza dos filtros',
  scheduledFor: DateTime(2026, 9, 1, 9),
  openedBy: 'gestor-1',
  assignedTo: assignedTo,
  createdAt: DateTime(2026, 8, 20),
  updatedAt: DateTime(2026, 9, 1),
);

void main() {
  setUpAll(registerScheduleFallbacks);

  late MockOrderRepository orders;
  late MockEquipmentRepository equipment;
  late DuplicatePreventive duplicate;

  setUp(() {
    orders = MockOrderRepository();
    equipment = MockEquipmentRepository();
    duplicate = DuplicatePreventive(
      orders,
      SchedulePreventive(orders, equipment, clock: () => today),
    );
    when(() => equipment.findById('eq-1'))
        .thenAnswer((_) async => equipmentFor());
    when(() => orders.findById('origem')).thenAnswer((_) async => source());
    stubCreate(orders);
  });

  NewOrder created() =>
      verify(() => orders.create(captureAny())).captured.single as NewOrder;

  test('copia equipamento e descrição com a nova data e o técnico', () async {
    final order = await duplicate(
      scheduler: gestor,
      orderId: 'origem',
      scheduledFor: DateTime(2026, 12, 1, 9),
      technicianId: 'tec-1',
    );

    final copy = created();
    expect(copy.equipmentId, 'eq-1');
    expect(copy.storeId, 'loja-1');
    expect(copy.description, 'Limpeza dos filtros');
    expect(copy.assignedTo, 'tec-1');
    expect(copy.scheduledFor, DateTime(2026, 12, 1));
    expect(copy.status, OrderStatus.agendada);
    expect(copy.openedBy, 'gestor-1');
    expect(order.id, isNot('origem'));
  });

  test('troca o técnico quando outro é escolhido', () async {
    await duplicate(
      scheduler: gestor,
      orderId: 'origem',
      scheduledFor: DateTime(2026, 12, 1),
      technicianId: 'tec-2',
    );

    expect(created().assignedTo, 'tec-2');
  });

  group('não duplica', () {
    Future<void> expectFailure(
      Future<Object?> Function() action,
      ScheduleFailureType type,
    ) async {
      await expectLater(action(), throwsA(isScheduleFailure(type)));
      verifyNever(() => orders.create(any()));
    }

    test('para quem não é gestor', () async {
      await expectFailure(
        () => duplicate(
          scheduler: tecnico,
          orderId: 'origem',
          scheduledFor: DateTime(2026, 12, 1),
        ),
        ScheduleFailureType.notAllowed,
      );
      verifyNever(() => orders.findById(any()));
    });

    test('ordem que não existe', () async {
      when(() => orders.findById('x')).thenAnswer((_) async => null);

      await expectFailure(
        () => duplicate(
          scheduler: gestor,
          orderId: 'x',
          scheduledFor: DateTime(2026, 12, 1),
        ),
        ScheduleFailureType.orderNotFound,
      );
    });

    test('chamado corretivo', () async {
      when(() => orders.findById('origem'))
          .thenAnswer((_) async => source(type: OrderType.corretiva));

      await expectFailure(
        () => duplicate(
          scheduler: gestor,
          orderId: 'origem',
          scheduledFor: DateTime(2026, 12, 1),
        ),
        ScheduleFailureType.notPreventive,
      );
    });

    test('para uma data no passado', () async {
      await expectFailure(
        () => duplicate(
          scheduler: gestor,
          orderId: 'origem',
          scheduledFor: DateTime(2026, 11, 1),
        ),
        ScheduleFailureType.pastDate,
      );
    });

    test('sem técnico escolhido, mesmo com o da original', () async {
      await expectFailure(
        () => duplicate(
          scheduler: gestor,
          orderId: 'origem',
          scheduledFor: DateTime(2026, 12, 1),
        ),
        ScheduleFailureType.missingTechnician,
      );
    });

    test('preventiva antiga sem técnico, se nenhum for escolhido', () async {
      when(() => orders.findById('origem'))
          .thenAnswer((_) async => source(assignedTo: null));

      await expectFailure(
        () => duplicate(
          scheduler: gestor,
          orderId: 'origem',
          scheduledFor: DateTime(2026, 12, 1),
        ),
        ScheduleFailureType.missingTechnician,
      );
    });
  });
}
