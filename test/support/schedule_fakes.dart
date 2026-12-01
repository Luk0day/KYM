import 'package:flutter_test/flutter_test.dart';
import 'package:kym/modules/auth/domain/entities/authenticated_user.dart';
import 'package:kym/modules/auth/domain/entities/user_role.dart';
import 'package:kym/modules/equipment/domain/entities/equipment.dart';
import 'package:kym/modules/equipment/domain/entities/equipment_status.dart';
import 'package:kym/modules/equipment/domain/repositories/equipment_repository.dart';
import 'package:kym/modules/orders/domain/entities/maintenance_order.dart';
import 'package:kym/modules/orders/domain/errors/schedule_failure.dart';
import 'package:kym/modules/orders/domain/repositories/order_repository.dart';
import 'package:kym/modules/technicians/domain/entities/technician.dart';
import 'package:kym/modules/technicians/domain/errors/technician_failure.dart';
import 'package:kym/modules/technicians/domain/repositories/technician_repository.dart';
import 'package:mocktail/mocktail.dart';

class MockOrderRepository extends Mock implements OrderRepository {}

class MockEquipmentRepository extends Mock implements EquipmentRepository {}

const gestor = AuthenticatedUser(
  id: 'gestor-1',
  email: 'gestor@kym.test',
  role: UserRole.gestor,
);

const tecnico = AuthenticatedUser(
  id: 'tec-1',
  email: 'tecnico@kym.test',
  role: UserRole.tecnico,
);

final today = DateTime(2026, 11, 29, 10);

void registerScheduleFallbacks() {
  registerFallbackValue(
    const NewOrder(equipmentId: '', storeId: '', type: OrderType.preventiva),
  );
}

Equipment equipmentFor({String id = 'eq-1', String storeId = 'loja-1'}) =>
    Equipment(
      id: id,
      storeId: storeId,
      name: 'Câmara fria',
      qrToken: 'qr-$id',
      status: EquipmentStatus.operando,
      createdAt: DateTime(2026),
    );

MaintenanceOrder orderFrom(NewOrder order, {String id = 'nova'}) =>
    MaintenanceOrder(
      id: id,
      equipmentId: order.equipmentId,
      storeId: order.storeId,
      type: order.type,
      status: order.status,
      description: order.description,
      scheduledFor: order.scheduledFor,
      openedBy: order.openedBy,
      assignedTo: order.assignedTo,
      createdAt: today,
      updatedAt: today,
    );

void stubCreate(MockOrderRepository orders) {
  when(() => orders.create(any())).thenAnswer(
    (invocation) async =>
        orderFrom(invocation.positionalArguments.single as NewOrder),
  );
}

Matcher isScheduleFailure(ScheduleFailureType type) =>
    isA<ScheduleFailure>().having((failure) => failure.type, 'type', type);

/// Devolve as respostas na ordem; a última se repete. Uma
/// `TechnicianFailure` na fila é lançada em vez de devolvida.
class QueuedTechnicianRepository implements TechnicianRepository {
  QueuedTechnicianRepository(this.responses);

  final List<Object> responses;
  final calls = <String>[];

  @override
  Future<List<Technician>> listByStore(String storeId) async {
    calls.add(storeId);
    final next = responses.length > 1
        ? responses.removeAt(0)
        : responses.single;
    if (next is TechnicianFailure) throw next;
    return next as List<Technician>;
  }
}

const lucas = Technician(id: 'tec-1', name: 'Lucas Gomes');
const marina = Technician(id: 'tec-2', name: 'Marina Souza');
