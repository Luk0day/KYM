/// Rascunhos que ficam só no banco local até a pessoa sair da tela (o registro
/// de manutenção, B36) e por isso ainda não estão na fila de envio.
abstract interface class DraftFlusher {
  /// Leva os rascunhos à fila. Antes de contar o que falta enviar ao sair da
  /// conta (B16): sem isso, a contagem não os vê e a limpeza os apaga.
  Future<void> flush();
}
