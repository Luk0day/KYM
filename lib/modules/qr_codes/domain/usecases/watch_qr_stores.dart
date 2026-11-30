import '../../../stores/domain/entities/store.dart';
import '../../../stores/domain/repositories/store_repository.dart';
import '../../../stores/domain/utils/text_normalizer.dart';

/// Lojas para gerar QR Codes, por nome. É tela do gestor, que vê também as
/// desativadas.
class WatchQrStores {
  WatchQrStores(this._stores);

  final StoreRepository _stores;

  Stream<List<Store>> call() => _stores.watchAll();
}

/// Busca por nome, código ou cidade, sem diferenciar maiúsculas e acentos.
class FilterQrStores {
  const FilterQrStores();

  List<Store> call(List<Store> stores, String query) {
    final term = TextNormalizer.normalize(query);
    if (term.isEmpty) return stores;
    return [
      for (final store in stores)
        if ([store.name, store.code, store.city].any(
          (field) =>
              field != null && TextNormalizer.normalize(field).contains(term),
        ))
          store,
    ];
  }
}
