import '../../../../shared/domain/combine_latest.dart';
import '../../../auth/domain/entities/user_role.dart';
import '../entities/checklist_item.dart';
import '../entities/maintenance_record.dart';
import '../repositories/maintenance_record_repository.dart';
import '../rules/maintenance_record_rules.dart';
import '../services/checklist_templates.dart';

/// Ordem, checklist e fotos juntos, do banco local. Emite `null` se a ordem
/// não existe.
class WatchMaintenanceRecord {
  WatchMaintenanceRecord(this._repository);

  final MaintenanceRecordRepository _repository;

  Stream<MaintenanceRecord?> call(String orderId) => combineLatest3(
    _repository.watchOrder(orderId),
    _repository.watchChecklist(orderId),
    _repository.watchPhotoCount(orderId),
    (OrderWithPlace? place, List<ChecklistItem> items, int photos) =>
        place == null
        ? null
        : MaintenanceRecord(
            order: place.order,
            equipmentName: place.equipmentName,
            equipmentCategory: place.equipmentCategory,
            storeName: place.storeName,
            checklist: items,
            photoCount: photos,
          ),
  );
}

/// Abrir a ordem pela primeira vez (B36): ela vai para em andamento com
/// `started_at` e o checklist nasce do modelo. Só o técnico atribuído inicia,
/// e só uma ordem aberta ou agendada: a que já está em andamento foi iniciada
/// (talvez em outro aparelho) e o checklist dela vem do servidor.
class StartOrder {
  StartOrder(
    this._repository, {
    this._templates = const GenericChecklistTemplates(),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final MaintenanceRecordRepository _repository;
  final ChecklistTemplates _templates;
  final DateTime Function() _clock;

  /// Devolve se algo foi gravado.
  Future<bool> call(
    MaintenanceRecord record, {
    required String userId,
    required UserRole role,
  }) async {
    final order = record.order;
    final readOnly = MaintenanceRecordRules.readOnlyReason(
      order,
      userId: userId,
      role: role,
    );
    if (readOnly != null) return false;
    if (!MaintenanceRecordRules.needsStart(order)) return false;
    return _repository.start(
      order.id,
      startedAt: order.startedAt ?? _clock(),
      checklist: _templates.itemsFor(
        type: order.type,
        equipmentCategory: record.equipmentCategory,
      ),
      actorId: userId,
    );
  }
}

class ToggleChecklistItem {
  ToggleChecklistItem(this._repository);

  final MaintenanceRecordRepository _repository;

  Future<void> call(String itemId, {required bool done}) =>
      _repository.setItemDone(itemId, done);
}

/// Grava as observações no rascunho. Texto vazio vira `null`.
class SaveOrderNotes {
  SaveOrderNotes(this._repository);

  final MaintenanceRecordRepository _repository;

  Future<void> call(String orderId, String notes) {
    final trimmed = notes.trim();
    return _repository.saveNotesDraft(orderId, trimmed.isEmpty ? null : notes);
  }
}

/// Leva o rascunho à outbox (ao sair da tela ou ao concluir).
class SubmitOrderDraft {
  SubmitOrderDraft(this._repository);

  final MaintenanceRecordRepository _repository;

  Future<int> call(String orderId, {required String actorId}) =>
      _repository.submitDraft(orderId, actorId: actorId);
}
