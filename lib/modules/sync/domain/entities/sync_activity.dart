/// Como terminou a última rodada de sincronização.
enum SyncOutcome {
  /// Falou com o servidor do começo ao fim.
  reachedServer,

  /// Parou por falta de rede ou de sessão.
  offline,

  /// A baixada parou com erro do servidor.
  serverError,
}

/// O que o serviço de sincronização está fazendo.
class SyncActivity {
  const SyncActivity({
    this.running = false,
    this.lastOutcome,
    this.lastSuccessAt,
  });

  final bool running;

  /// Nulo antes da primeira rodada terminar.
  final SyncOutcome? lastOutcome;

  /// Quando terminou a última rodada bem-sucedida: chegou ao servidor e
  /// nada foi recusado.
  final DateTime? lastSuccessAt;
}
