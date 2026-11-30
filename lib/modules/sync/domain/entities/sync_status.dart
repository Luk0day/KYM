/// Situação da sincronização mostrada no indicador (B21).
enum SyncPhase {
  /// Sem sincronização neste modo do app (modo fake, só com o seed local).
  unavailable,

  /// Online, mas nenhuma rodada terminou ainda nesta sessão.
  waiting,

  /// Online, fila vazia e a última rodada chegou ao servidor.
  synced,

  /// Online, com operações ainda não enviadas.
  pending,

  /// Rodada em andamento.
  syncing,

  /// Sem rede, ou a última tentativa não alcançou o servidor.
  offline,

  /// Itens recusados pelo servidor ou erro na baixada.
  failed,
}

class SyncStatus {
  const SyncStatus({
    required this.phase,
    this.pendingCount = 0,
    this.failedCount = 0,
    this.lastSuccessAt,
    this.pullFailed = false,
  });

  static const unavailable = SyncStatus(phase: SyncPhase.unavailable);

  final SyncPhase phase;

  /// Operações que ainda não chegaram ao servidor (inclui as recusadas).
  final int pendingCount;

  /// Operações recusadas pelo servidor.
  final int failedCount;

  /// Quando terminou a última rodada bem-sucedida (chegou ao servidor e nada
  /// foi recusado). Nulo se ainda não houve nesta sessão.
  final DateTime? lastSuccessAt;

  /// A última baixada parou com erro do servidor.
  final bool pullFailed;

  @override
  bool operator ==(Object other) =>
      other is SyncStatus &&
      other.phase == phase &&
      other.pendingCount == pendingCount &&
      other.failedCount == failedCount &&
      other.lastSuccessAt == lastSuccessAt &&
      other.pullFailed == pullFailed;

  @override
  int get hashCode =>
      Object.hash(phase, pendingCount, failedCount, lastSuccessAt, pullFailed);

  @override
  String toString() => 'SyncStatus(${phase.name}, pending: $pendingCount, '
      'failed: $failedCount, lastSuccessAt: $lastSuccessAt, '
      'pullFailed: $pullFailed)';
}
