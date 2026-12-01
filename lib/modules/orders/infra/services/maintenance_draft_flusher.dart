import '../../../sync/domain/services/draft_flusher.dart';
import '../../domain/repositories/maintenance_record_repository.dart';

/// Rascunho do registro de manutenção (B36): itens marcados e observações.
class MaintenanceDraftFlusher implements DraftFlusher {
  MaintenanceDraftFlusher(this._repository);

  final MaintenanceRecordRepository _repository;

  @override
  Future<void> flush() => _repository.submitAllDrafts();
}
