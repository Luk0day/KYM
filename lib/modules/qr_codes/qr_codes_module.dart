import 'package:flutter_modular/flutter_modular.dart';

import 'domain/usecases/watch_qr_stores.dart';
import 'domain/usecases/watch_store_qr_sheet.dart';

/// Dependências da tela QR Codes (as rotas ficam na casca, no `HomeModule`).
/// Exige `StoreRepository` e `EquipmentRepository` no `AppModule`.
class QrCodesModule extends Module {
  @override
  void register(ModularContext c) {
    c
      ..addLazySingleton<WatchQrStores>(WatchQrStores.new)
      ..addLazySingleton<FilterQrStores>(FilterQrStores.new)
      ..addLazySingleton<WatchStoreQrSheet>(WatchStoreQrSheet.new);
  }
}
