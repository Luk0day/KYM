import '../../../../app/storage/key_value_store.dart';
import '../../../../app/storage/storage_keys.dart';
import '../../domain/services/notification_settings.dart';

class KeyValueNotificationSettings implements NotificationSettings {
  KeyValueNotificationSettings(this._store);

  final KeyValueStore _store;

  @override
  Future<bool> isEnabled() async =>
      await _store.read(StorageKeys.notificationsEnabled) != 'false';

  @override
  Future<void> setEnabled(bool enabled) =>
      _store.write(StorageKeys.notificationsEnabled, '$enabled');
}
