import '../services/notification_settings.dart';

/// Lê a preferência de lembretes. Na dúvida (erro ao ler), ligada.
class GetNotificationsEnabled {
  GetNotificationsEnabled(this._settings);

  final NotificationSettings _settings;

  Future<bool> call() async {
    try {
      return await _settings.isEnabled();
    } catch (_) {
      return true;
    }
  }
}

/// Liga ou desliga os lembretes. A B49 reagenda (ou cancela) a partir dela.
class SetNotificationsEnabled {
  SetNotificationsEnabled(this._settings);

  final NotificationSettings _settings;

  Future<void> call(bool enabled) => _settings.setEnabled(enabled);
}
