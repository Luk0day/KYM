import 'package:flutter_test/flutter_test.dart';
import 'package:kym/modules/sync/domain/entities/sync_activity.dart';
import 'package:kym/modules/sync/domain/entities/sync_conflict_notice.dart';
import 'package:kym/modules/sync/domain/entities/sync_status.dart';
import 'package:kym/modules/sync/domain/usecases/dismiss_sync_conflicts.dart';
import 'package:kym/modules/sync/domain/usecases/resolve_sync_status.dart';
import 'package:kym/modules/sync/domain/usecases/retry_sync.dart';
import 'package:kym/modules/sync/domain/usecases/sync_on_reconnect.dart';
import 'package:kym/modules/sync/domain/usecases/watch_sync_status.dart';
import 'package:kym/modules/sync/presenter/controllers/sync_status_controller.dart';
import 'package:kym/modules/sync/presenter/utils/sync_status_messages.dart';
import 'package:kym/shared/presenter/widgets/kym_sync_indicator.dart';

import '../../support/sync_fakes.dart';

/// Avisos de alterações descartadas por conflito (B22) no indicador.
void main() {
  final at = DateTime(2026, 11, 29, 9);

  SyncConflictNotice notice(
    int id, {
    ConflictSubject subject = ConflictSubject.order,
    String? label = 'Freezer · Loja Centro',
  }) =>
      SyncConflictNotice(
        id: id,
        subject: subject,
        label: label,
        detectedAt: at,
      );

  group('ResolveSyncStatus', () {
    const resolve = ResolveSyncStatus();
    const reached = SyncActivity(lastOutcome: SyncOutcome.reachedServer);

    SyncStatus status({
      bool online = true,
      int pending = 0,
      int failed = 0,
      SyncActivity activity = reached,
      List<SyncConflictNotice>? conflicts,
    }) =>
        resolve(
          online: online,
          pendingCount: pending,
          failedCount: failed,
          activity: activity,
          conflicts: conflicts ?? [notice(1)],
        );

    test('aviso não visto vira a situação "conflito"', () {
      final s = status();
      expect(s.phase, SyncPhase.conflict);
      expect(s.conflicts, [notice(1)]);
    });

    test('vem antes das pendências e depois das falhas', () {
      expect(status(pending: 2).phase, SyncPhase.conflict);
      expect(status(failed: 1).phase, SyncPhase.failed);
      expect(status(online: false).phase, SyncPhase.offline);
      expect(
        status(activity: const SyncActivity(running: true)).phase,
        SyncPhase.syncing,
      );
    });

    test('sem avisos, segue as regras da B21', () {
      expect(status(conflicts: const []).phase, SyncPhase.synced);
    });
  });

  group('SyncStatus', () {
    test('compara os avisos pelo conteúdo', () {
      SyncStatus s(List<SyncConflictNotice> c) =>
          SyncStatus(phase: SyncPhase.conflict, conflicts: c);

      expect(s([notice(1)]), s([notice(1)]));
      expect(s([notice(1)]).hashCode, s([notice(1)]).hashCode);
      expect(s([notice(1)]), isNot(s([notice(2)])));
      expect(s([notice(1)]), isNot(s([notice(1), notice(2)])));
      expect(s([notice(1)]).toString(), contains('conflicts: 1'));
    });
  });

  group('textos', () {
    test('rótulo, tom e explicação', () {
      final one = SyncStatus(phase: SyncPhase.conflict, conflicts: [notice(1)]);
      final two = SyncStatus(
        phase: SyncPhase.conflict,
        conflicts: [notice(1), notice(2)],
      );

      expect(one.label, '1 alteração descartada');
      expect(two.label, '2 alterações descartadas');
      expect(one.tone, KymSyncTone.warning);
      expect(one.description, contains('versão dela foi mantida'));
      expect(one.offersRetry, isFalse);
    });

    test('mensagem de cada aviso', () {
      expect(
        notice(1).message,
        'A ordem de Freezer · Loja Centro foi alterada por outra pessoa. '
        'A sua alteração foi descartada.',
      );
      expect(
        notice(1, label: null).message,
        startsWith('A ordem foi alterada'),
      );
      expect(
        notice(1, subject: ConflictSubject.equipment, label: 'Freezer')
            .message,
        startsWith('O equipamento Freezer foi alterado'),
      );
      expect(
        notice(1, subject: ConflictSubject.store, label: 'Loja Centro')
            .message,
        startsWith('A loja Loja Centro foi alterada'),
      );
      expect(
        notice(1, subject: ConflictSubject.photo, label: null).message,
        startsWith('A foto foi alterada'),
      );
      expect(
        notice(1, subject: ConflictSubject.visit, label: 'Loja Centro')
            .message,
        startsWith('A visita em Loja Centro foi alterada'),
      );
    });
  });

  group('SyncStatusController', () {
    late FakeConnectivityMonitor monitor;
    late FakeSyncGateway gateway;

    setUp(() {
      monitor = FakeConnectivityMonitor();
      gateway = FakeSyncGateway();
    });

    tearDown(() async {
      await monitor.close();
      await gateway.close();
    });

    SyncStatusController build() {
      final c = SyncStatusController(
        WatchSyncStatus(monitor, gateway),
        SyncOnReconnect(monitor, gateway, delay: Duration.zero),
        RetrySync(gateway),
        dismissConflicts: DismissSyncConflicts(gateway),
      );
      addTearDown(c.dispose);
      return c;
    }

    test('mostra os avisos e o "Entendi" os dispensa', () async {
      final c = build();
      gateway.conflicts = [notice(1)];
      await pumpEventQueue();
      expect(c.status.phase, SyncPhase.conflict);

      expect(await c.dismissConflicts(), isTrue);
      await pumpEventQueue();

      expect(gateway.dismissCalls, 1);
      expect(c.status.phase, SyncPhase.synced);
      expect(c.status.conflicts, isEmpty);
    });

    test('erro ao dispensar devolve false', () async {
      final c = build();
      gateway.dismissError = StateError('banco');

      expect(await c.dismissConflicts(), isFalse);
    });

    test('sem o caso de uso (modo fake) não faz nada', () async {
      final c = SyncStatusController.unavailable();
      addTearDown(c.dispose);

      expect(await c.dismissConflicts(), isFalse);
    });
  });
}
