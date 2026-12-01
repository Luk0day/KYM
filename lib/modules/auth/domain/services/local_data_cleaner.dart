/// Apaga os dados do usuário guardados no aparelho (banco local e arquivos
/// das fotos). Usado no logout (B16): o aparelho pode ser compartilhado.
abstract interface class LocalDataCleaner {
  Future<void> clearAll();

  /// Refaz a limpeza que não terminou (falha de disco, app encerrado no
  /// meio). Sem pendência, não faz nada.
  Future<void> clearIfPending();
}
