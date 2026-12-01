import '../repositories/store_write_repository.dart';

/// Observa se o servidor recusou a loja por código repetido (B29). Enquanto
/// for `true`, a loja não sobe e as edições dela ficam esperando.
class WatchStoreCodeRejected {
  WatchStoreCodeRejected(this._repository);

  final StoreWriteRepository _repository;

  Stream<bool> call(String storeId) => _repository.watchCodeRejected(storeId);
}
