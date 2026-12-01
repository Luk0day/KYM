/// Preferência de lembretes de manutenção (B16/B49), guardada no aparelho.
abstract interface class NotificationSettings {
  /// Ligada por padrão, até o usuário desligar.
  Future<bool> isEnabled();

  Future<void> setEnabled(bool enabled);

  /// Se o app já explicou e pediu a permissão de notificações (B49). Assim o
  /// pedido aparece uma vez só; depois, só pelo switch do perfil.
  Future<bool> wasPermissionAsked();

  Future<void> markPermissionAsked();
}
