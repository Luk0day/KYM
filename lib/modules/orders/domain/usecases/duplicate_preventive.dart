import '../../../auth/domain/entities/authenticated_user.dart';
import '../../../auth/domain/entities/user_role_permissions.dart';
import '../entities/maintenance_order.dart';
import '../errors/schedule_failure.dart';
import '../repositories/order_repository.dart';
import 'schedule_preventive.dart';

/// Substitui a recorrência (fora do escopo da B44): copia uma preventiva com
/// outra data, mantendo o equipamento e, se não vier outra, a descrição. O
/// técnico precisa vir escolhido, porque o da original pode ter saído da loja.
class DuplicatePreventive {
  DuplicatePreventive(this._orders, this._schedule);

  final OrderRepository _orders;
  final SchedulePreventive _schedule;

  Future<MaintenanceOrder> call({
    required AuthenticatedUser scheduler,
    required String orderId,
    required DateTime? scheduledFor,
    String? technicianId,
    String? description,
  }) async {
    if (!scheduler.role.canScheduleMaintenance) {
      throw const ScheduleFailure(ScheduleFailureType.notAllowed);
    }

    final source = await _orders.findById(orderId);
    if (source == null) {
      throw const ScheduleFailure(ScheduleFailureType.orderNotFound);
    }
    if (source.type != OrderType.preventiva) {
      throw const ScheduleFailure(ScheduleFailureType.notPreventive);
    }

    return _schedule(
      scheduler: scheduler,
      equipmentId: source.equipmentId,
      scheduledFor: scheduledFor,
      technicianId: technicianId,
      description: description ?? source.description,
    );
  }
}
