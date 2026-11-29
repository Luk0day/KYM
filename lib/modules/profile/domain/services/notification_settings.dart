/// Preferência de lembretes de manutenção (B16/B49), guardada no aparelho.
abstract interface class NotificationSettings {
  /// Ligada por padrão, até o usuário desligar.
  Future<bool> isEnabled();

  Future<void> setEnabled(bool enabled);
}
