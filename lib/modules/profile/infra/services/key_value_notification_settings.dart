import '../../../../app/storage/key_value_store.dart';
import '../../../../app/storage/storage_keys.dart';
import '../../domain/services/notification_settings.dart';

class KeyValueNotificationSettings implements NotificationSettings {
  /// [userId] devolve o usuário logado: a preferência é de cada usuário, não
  /// do aparelho. Sem usuário (ou sem a função), vale a chave base.
  KeyValueNotificationSettings(this._store, {this.userId});

  final KeyValueStore _store;
  final String? Function()? userId;

  String get _key {
    final id = userId?.call();
    return id == null
        ? StorageKeys.notificationsEnabled
        : '${StorageKeys.notificationsEnabled}.$id';
  }

  @override
  Future<bool> isEnabled() async => await _store.read(_key) != 'false';

  @override
  Future<void> setEnabled(bool enabled) => _store.write(_key, '$enabled');

  /// A permissão do sistema é do aparelho, não do usuário: a marca também.
  @override
  Future<bool> wasPermissionAsked() async =>
      await _store.read(StorageKeys.notificationsPermissionAsked) == 'true';

  @override
  Future<void> markPermissionAsked() =>
      _store.write(StorageKeys.notificationsPermissionAsked, 'true');
}
