import '../repositories/store_write_repository.dart';

/// Desativa (ou reativa) a loja. Não há exclusão, para preservar o histórico.
class SetStoreActive {
  SetStoreActive(this._repository);

  final StoreWriteRepository _repository;

  Future<void> call(
    String id, {
    required bool active,
    required String actorId,
  }) => _repository.setActive(id, active, actorId: actorId);
}
