import '../entities/sync_activity.dart';

/// A sincronização do app vista pelo indicador: fila local e serviço.
abstract interface class SyncGateway {
  /// Operações que ainda não chegaram ao servidor (pendentes, em envio ou
  /// recusadas).
  Stream<int> watchPendingCount();

  /// Operações recusadas pelo servidor.
  Stream<int> watchFailedCount();

  /// O estado atual do serviço e cada mudança dele.
  Stream<SyncActivity> watchActivity();

  /// Envia a fila e baixa as novidades. Não lança por falta de rede: o
  /// resultado aparece em [watchActivity].
  Future<void> syncNow();

  /// Devolve à fila, com as tentativas zeradas, as operações recusadas.
  Future<void> retryFailed();
}
