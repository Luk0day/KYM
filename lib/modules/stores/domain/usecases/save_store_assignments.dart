import '../repositories/store_assignment_repository.dart';

/// Grava a diferença entre quem estava atribuído ([previous]) e a seleção
/// atual ([selected]). Devolve quantas mudanças foram enfileiradas.
class SaveStoreAssignments {
  SaveStoreAssignments(this._repository);

  final StoreAssignmentRepository _repository;

  Future<int> call(
    String storeId, {
    required Set<String> previous,
    required Set<String> selected,
    required String actorId,
  }) async {
    final added = selected.difference(previous);
    final removed = previous.difference(selected);
    if (added.isEmpty && removed.isEmpty) return 0;
    await _repository.save(
      storeId,
      added: added,
      removed: removed,
      actorId: actorId,
    );
    return added.length + removed.length;
  }
}
