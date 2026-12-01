/// Versão instalada do app, mostrada no rodapé do perfil (útil na B52).
abstract interface class AppVersionProvider {
  /// Por exemplo "1.0.0 (1)".
  Future<String> version();
}
