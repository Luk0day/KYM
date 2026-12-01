import '../repositories/store_assignment_repository.dart';

/// Grava a diferença entre quem estava atribuído ([previous]) e a seleção
/// atual ([selected]). Devolve quantas mudanças foram enfileiradas.
///
/// Com [discardFailed], grava mesmo sem diferença: o repositório descarta as
/// alterações desta loja que esgotaram as tentativas, e a lista vista pelo
/// gestor passa a valer.
class SaveStoreAssignments {
  SaveStoreAssignments(this._repository);

  final StoreAssignmentRepository _repository;

  Future<int> call(
    String storeId, {
    required Set<String> previous,
    required Set<String> selected,
    required String actorId,
    bool discardFailed = false,
  }) async {
    final added = selected.difference(previous);
    final removed = previous.difference(selected);
    if (added.isEmpty && removed.isEmpty && !discardFailed) return 0;
    await _repository.save(
      storeId,
      added: added,
      removed: removed,
      actorId: actorId,
    );
    return added.length + removed.length;
  }
}
