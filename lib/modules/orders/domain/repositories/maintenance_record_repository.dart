import '../entities/checklist_item.dart';
import '../entities/maintenance_order.dart';

/// Ordem com o nome do equipamento e da loja.
typedef OrderWithPlace = ({
  MaintenanceOrder order,
  String equipmentName,
  String? equipmentCategory,
  String storeName,
});

/// Registro de manutenção (B36), sempre no banco local.
///
/// O rascunho (checklist marcado e observações) é gravado a cada mudança,
/// mas só vai para a outbox em [submitDraft], ao sair da tela ou ao concluir:
/// cada toque na fila geraria um envio.
abstract class MaintenanceRecordRepository {
  /// `null` se a ordem não existe no aparelho.
  Stream<OrderWithPlace?> watchOrder(String orderId);

  Stream<List<ChecklistItem>> watchChecklist(String orderId);

  Stream<int> watchPhotoCount(String orderId);

  /// Passa a ordem para em andamento com [startedAt] (se ainda não começou)
  /// e cria o checklist com [checklist] (se ainda não existe), no banco local
  /// e na outbox, na mesma transação. Devolve se algo mudou.
  Future<bool> start(
    String orderId, {
    required DateTime startedAt,
    required List<String> checklist,
    required String actorId,
  });

  /// Lança [StateError] se o item não existe.
  Future<void> setItemDone(String itemId, bool done);

  Future<void> saveNotesDraft(String orderId, String? notes);

  /// Enfileira uma operação por item alterado e uma para as observações, se
  /// mudaram. Devolve quantas operações foram enfileiradas.
  Future<int> submitDraft(String orderId, {required String actorId});

  /// Leva à outbox os rascunhos de todas as ordens (itens marcados e
  /// observações ainda só no banco), em nome do técnico atribuído a cada uma:
  /// só ele edita o registro. Usado antes de sair da conta (B16), quando o
  /// registro pode ter ficado aberto (app encerrado pelo sistema). Devolve
  /// quantas operações foram enfileiradas.
  Future<int> submitAllDrafts();
}
