import 'package:flutter_test/flutter_test.dart';
import 'package:kym/modules/sync/domain/entities/sync_activity.dart';
import 'package:kym/modules/sync/domain/entities/sync_status.dart';
import 'package:kym/modules/sync/domain/usecases/resolve_sync_status.dart';

void main() {
  const resolve = ResolveSyncStatus();
  const reached = SyncActivity(lastOutcome: SyncOutcome.reachedServer);

  SyncPhase phase({
    bool online = true,
    int pending = 0,
    int failed = 0,
    SyncActivity activity = reached,
  }) =>
      resolve(
        online: online,
        pendingCount: pending,
        failedCount: failed,
        activity: activity,
      ).phase;

  test('online, fila vazia e última rodada no servidor: sincronizado', () {
    expect(phase(), SyncPhase.synced);
  });

  test('online com itens na fila: pendências', () {
    expect(phase(pending: 2), SyncPhase.pending);
  });

  test('rodada em andamento: sincronizando', () {
    expect(
      phase(
        pending: 2,
        failed: 1,
        activity: const SyncActivity(running: true),
      ),
      SyncPhase.syncing,
    );
  });

  test('sem rede: offline, mesmo com rodada, falha ou pendência', () {
    expect(
      phase(
        online: false,
        pending: 3,
        failed: 1,
        activity: const SyncActivity(running: true),
      ),
      SyncPhase.offline,
    );
  });

  test('Wi-Fi sem internet: a última tentativa não alcançou o servidor', () {
    expect(
      phase(activity: const SyncActivity(lastOutcome: SyncOutcome.offline)),
      SyncPhase.offline,
    );
  });

  test('itens recusados: falha', () {
    expect(phase(pending: 1, failed: 1), SyncPhase.failed);
  });

  test('erro na baixada: falha, mesmo com a fila vazia', () {
    final status = resolve(
      online: true,
      pendingCount: 0,
      failedCount: 0,
      activity: const SyncActivity(lastOutcome: SyncOutcome.serverError),
    );

    expect(status.phase, SyncPhase.failed);
    expect(status.pullFailed, isTrue);
  });

  test('nenhuma rodada terminou ainda: aguardando, não sincronizado', () {
    expect(phase(activity: const SyncActivity()), SyncPhase.waiting);
    expect(
      phase(pending: 1, activity: const SyncActivity()),
      SyncPhase.pending,
    );
  });

  test('leva as contagens e o último envio', () {
    final at = DateTime(2026, 11, 24, 14, 32);
    final status = resolve(
      online: true,
      pendingCount: 4,
      failedCount: 1,
      activity: SyncActivity(
        lastOutcome: SyncOutcome.reachedServer,
        lastSuccessAt: at,
      ),
    );

    expect(status.pendingCount, 4);
    expect(status.failedCount, 1);
    expect(status.lastSuccessAt, at);
    expect(status.pullFailed, isFalse);
  });

  test('SyncStatus compara por valor e se descreve', () {
    const a = SyncStatus(phase: SyncPhase.pending, pendingCount: 1);
    const b = SyncStatus(phase: SyncPhase.pending, pendingCount: 1);
    const c = SyncStatus(phase: SyncPhase.pending, pendingCount: 2);

    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a, isNot(c));
    expect(a.toString(), contains('pending'));
  });
}
