import '../entities/sync_activity.dart';
import '../entities/sync_conflict_notice.dart';
import '../entities/sync_status.dart';

/// Decide a situação do indicador a partir da rede, da fila e do serviço.
///
/// Prioridade, da mais forte para a mais fraca:
/// 1. sem rede → offline (é a causa de tudo o mais);
/// 2. rodada em andamento → sincronizando;
/// 3. a última tentativa não alcançou o servidor → offline (Wi-Fi sem
///    internet, por exemplo);
/// 4. itens recusados ou erro na baixada → falha;
/// 5. alteração descartada por conflito ainda não vista → conflito (B22);
/// 6. fila com itens → pendências;
/// 7. nenhuma rodada terminou ainda → aguardando (não afirma "em dia" sem ter
///    falado com o servidor);
/// 8. senão → sincronizado.
class ResolveSyncStatus {
  const ResolveSyncStatus();

  SyncStatus call({
    required bool online,
    required int pendingCount,
    required int failedCount,
    required SyncActivity activity,
    List<SyncConflictNotice> conflicts = const [],
  }) {
    final outcome = activity.lastOutcome;
    final phase = switch (true) {
      _ when !online => SyncPhase.offline,
      _ when activity.running => SyncPhase.syncing,
      _ when outcome == SyncOutcome.offline => SyncPhase.offline,
      _ when failedCount > 0 || outcome == SyncOutcome.serverError =>
        SyncPhase.failed,
      _ when conflicts.isNotEmpty => SyncPhase.conflict,
      _ when pendingCount > 0 => SyncPhase.pending,
      _ when outcome == null => SyncPhase.waiting,
      _ => SyncPhase.synced,
    };
    return SyncStatus(
      phase: phase,
      pendingCount: pendingCount,
      failedCount: failedCount,
      lastSuccessAt: activity.lastSuccessAt,
      pullFailed: outcome == SyncOutcome.serverError,
      conflicts: conflicts,
    );
  }
}
