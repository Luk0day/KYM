import 'package:flutter_modular/flutter_modular.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../app/database/app_database.dart';
import '../../app/storage/key_value_store.dart';
import '../../app/storage/preferences_key_value_store.dart';
import '../scanner/domain/services/app_settings_service.dart';
import '../scanner/domain/usecases/open_app_settings.dart';
import '../scanner/external/services/permission_handler_app_settings_service.dart';
import 'domain/repositories/order_photo_repository.dart';
import 'domain/services/photo_capture_service.dart';
import 'domain/usecases/order_photo_usecases.dart';
import 'external/services/image_picker_photo_capture_service.dart';
import 'infra/repositories/order_photo_repository_impl.dart';

/// Fotos do serviço (B38). Exige o `AppDatabase` registrado no `AppModule`.
class PhotosModule extends Module {
  PhotosModule({this.captureFactory});

  /// Troca a câmera real, para testes.
  final PhotoCaptureService Function()? captureFactory;

  @override
  void register(ModularContext c) {
    c
      ..addLazySingleton<PhotoCaptureService>(
        captureFactory ??
            () => ImagePickerPhotoCaptureService(
              // Só abre as preferências quando uma foto é tirada ou recuperada.
              _LazyKeyValueStore(
                () => PreferencesKeyValueStore(SharedPreferencesAsync()),
              ),
            ),
      )
      ..addLazySingleton<OrderPhotoRepository>(
        (AppDatabase db) => OrderPhotoRepositoryImpl(db),
      )
      ..addLazySingleton<WatchOrderPhotos>(WatchOrderPhotos.new)
      ..addLazySingleton<AddOrderPhoto>(
        (PhotoCaptureService capture, OrderPhotoRepository repository) =>
            AddOrderPhoto(
              capture,
              repository,
              idGenerator: () => const Uuid().v4(),
            ),
      )
      ..addLazySingleton<RecoverLostOrderPhoto>(
        (PhotoCaptureService capture, OrderPhotoRepository repository) =>
            RecoverLostOrderPhoto(capture, repository),
      )
      ..addLazySingleton<RemoveOrderPhoto>(RemoveOrderPhoto.new)
      // O ScannerModule tem rota própria e não compartilha os dele: a câmera
      // negada aqui também precisa abrir as configurações.
      ..addLazySingleton<AppSettingsService>(
        () => PermissionHandlerAppSettingsService(),
      )
      ..addLazySingleton<OpenAppSettings>(OpenAppSettings.new);
  }
}

class _LazyKeyValueStore implements KeyValueStore {
  _LazyKeyValueStore(this._create);

  final KeyValueStore Function() _create;
  late final KeyValueStore _store = _create();

  @override
  Future<String?> read(String key) => _store.read(key);

  @override
  Future<void> write(String key, String value) => _store.write(key, value);

  @override
  Future<void> delete(String key) => _store.delete(key);
}
