import '../../../auth/domain/entities/authenticated_user.dart';
import '../../../auth/domain/entities/user_role_permissions.dart';
import '../../../equipment/domain/repositories/equipment_repository.dart';
import '../entities/maintenance_order.dart';
import '../entities/order_situation.dart';
import '../errors/schedule_failure.dart';
import '../repositories/order_repository.dart';

/// Cria uma ordem preventiva já agendada para um técnico. Grava no banco local
/// e na outbox, então funciona offline; só a lista de técnicos exige rede.
class SchedulePreventive {
  SchedulePreventive(
    this._orders,
    this._equipment, {
    this._clock = DateTime.now,
  });

  final OrderRepository _orders;
  final EquipmentRepository _equipment;
  final DateTime Function() _clock;

  /// A loja vem do próprio equipamento, para a ordem nunca apontar para um
  /// equipamento de outra loja (o RLS recusaria o envio). A coluna
  /// `scheduled_for` é `date`, então a ordem guarda só o dia: hoje vale,
  /// ontem não.
  Future<MaintenanceOrder> call({
    required AuthenticatedUser scheduler,
    required String? equipmentId,
    required DateTime? scheduledFor,
    required String? technicianId,
    String? description,
  }) async {
    if (!scheduler.role.canScheduleMaintenance) {
      throw const ScheduleFailure(ScheduleFailureType.notAllowed);
    }
    if (equipmentId == null || equipmentId.isEmpty) {
      throw const ScheduleFailure(ScheduleFailureType.missingEquipment);
    }
    if (scheduledFor == null) {
      throw const ScheduleFailure(ScheduleFailureType.missingDate);
    }
    if (dateOnly(scheduledFor).isBefore(dateOnly(_clock()))) {
      throw const ScheduleFailure(ScheduleFailureType.pastDate);
    }
    if (technicianId == null || technicianId.isEmpty) {
      throw const ScheduleFailure(ScheduleFailureType.missingTechnician);
    }

    final equipment = await _equipment.findById(equipmentId);
    if (equipment == null) {
      throw const ScheduleFailure(ScheduleFailureType.equipmentNotFound);
    }

    final text = description?.trim();
    return _orders.create(
      NewOrder(
        equipmentId: equipment.id,
        storeId: equipment.storeId,
        type: OrderType.preventiva,
        status: OrderStatus.agendada,
        description: text == null || text.isEmpty ? null : text,
        scheduledFor: dateOnly(scheduledFor),
        openedBy: scheduler.id,
        assignedTo: technicianId,
      ),
    );
  }
}
