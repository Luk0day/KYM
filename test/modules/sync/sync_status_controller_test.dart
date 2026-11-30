import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kym/modules/sync/domain/entities/sync_activity.dart';
import 'package:kym/modules/sync/domain/entities/sync_status.dart';
import 'package:kym/modules/sync/domain/usecases/retry_sync.dart';
import 'package:kym/modules/sync/domain/usecases/sync_on_reconnect.dart';
import 'package:kym/modules/sync/domain/usecases/watch_sync_status.dart';
import 'package:kym/modules/sync/presenter/controllers/sync_status_controller.dart';
import 'package:kym/modules/sync/presenter/utils/sync_status_messages.dart';
import 'package:kym/shared/presenter/widgets/kym_sync_indicator.dart';

import '../../support/sync_fakes.dart';

void main() {
  late FakeConnectivityMonitor monitor;
  late FakeSyncGateway gateway;
  late SyncOnReconnect reconnect;

  setUp(() {
    monitor = FakeConnectivityMonitor();
    gateway = FakeSyncGateway();
    reconnect = SyncOnReconnect(monitor, gateway, delay: Duration.zero);
  });

  tearDown(() async {
    await monitor.close();
    await gateway.close();
  });

  SyncStatusController build() {
    final controller = SyncStatusController(
      WatchSyncStatus(monitor, gateway),
      reconnect,
      RetrySync(gateway),
    );
    addTearDown(controller.dispose);
    return controller;
  }

  group('SyncStatusController', () {
    test('começa aguardando e segue a situação calculada', () async {
      final controller = build();
      // Antes das fontes emitirem: aguardando, não "sincronização desligada".
      expect(controller.status.phase, SyncPhase.waiting);

      await pumpEventQueue();
      expect(controller.status.phase, SyncPhase.synced);

      var notified = 0;
      controller.addListener(() => notified++);
      gateway.pending = 2;
      await pumpEventQueue();

      expect(controller.status.phase, SyncPhase.pending);
      expect(controller.status.pendingCount, 2);
      expect(notified, 1);
    });

    test('liga o gatilho de reconexão e o desliga no dispose', () async {
      final controller = SyncStatusController(
        WatchSyncStatus(monitor, gateway),
        reconnect,
        RetrySync(gateway),
      );
      expect(reconnect.isStarted, isTrue);

      monitor
        ..set(false)
        ..set(true);
      await Future<void>.delayed(Duration.zero);
      await pumpEventQueue();
      expect(gateway.syncCalls, 1);

      controller.dispose();
      await pumpEventQueue();
      expect(reconnect.isStarted, isFalse);
    });

    test('tentar de novo devolve as recusadas e sincroniza', () async {
      final controller = build();
      gateway.syncGate = Completer<void>();

      final future = controller.retry();
      expect(controller.isRetrying, isTrue);
      expect(controller.canRetry, isFalse);
      expect(await controller.retry(), isFalse, reason: 'já em andamento');

      gateway.syncGate!.complete();
      expect(await future, isTrue);
      expect(controller.isRetrying, isFalse);
      expect(gateway.retryCalls, 1);
      expect(gateway.syncCalls, 1);
    });

    test('erro inesperado ao tentar de novo devolve false', () async {
      final controller = build();
      gateway.syncError = StateError('boom');

      expect(await controller.retry(), isFalse);
      expect(controller.isRetrying, isFalse);
    });

    test('sem sincronização fica neutro e não tenta', () async {
      final controller = SyncStatusController.unavailable();
      addTearDown(controller.dispose);

      expect(controller.status, SyncStatus.unavailable);
      expect(controller.canRetry, isFalse);
      expect(await controller.retry(), isFalse);
    });

    test('mudança depois do dispose é ignorada', () async {
      final controller = SyncStatusController(
        WatchSyncStatus(monitor, gateway),
        reconnect,
        RetrySync(gateway),
      );
      await pumpEventQueue();
      controller.dispose();

      gateway.pending = 5;
      await pumpEventQueue();
      expect(controller.status.pendingCount, 0);
    });
  });

  group('textos', () {
    SyncStatus status(
      SyncPhase phase, {
      int pending = 0,
      int failed = 0,
      bool pullFailed = false,
    }) =>
        SyncStatus(
          phase: phase,
          pendingCount: pending,
          failedCount: failed,
          pullFailed: pullFailed,
        );

    test('rótulo e tom de cada situação', () {
      expect(status(SyncPhase.synced).label, 'Sincronizado');
      expect(status(SyncPhase.synced).tone, KymSyncTone.done);
      expect(status(SyncPhase.pending, pending: 1).label, '1 pendente');
      expect(status(SyncPhase.pending, pending: 3).label, '3 pendentes');
      expect(status(SyncPhase.pending).tone, KymSyncTone.pending);
      expect(status(SyncPhase.syncing).label, 'Sincronizando');
      expect(status(SyncPhase.syncing).tone, KymSyncTone.busy);
      expect(status(SyncPhase.offline).label, 'Offline');
      expect(
        status(SyncPhase.offline, pending: 2).label,
        'Offline · 2 pendentes',
      );
      expect(status(SyncPhase.offline).tone, KymSyncTone.offline);
      expect(status(SyncPhase.failed).label, 'Falha ao sincronizar');
      expect(status(SyncPhase.failed).tone, KymSyncTone.error);
      expect(status(SyncPhase.waiting).label, 'Aguardando');
      expect(status(SyncPhase.waiting).tone, KymSyncTone.neutral);
      expect(SyncStatus.unavailable.label, 'Sem sincronização');
      expect(SyncStatus.unavailable.tone, KymSyncTone.neutral);
    });

    test('a explicação da falha diz o que deu errado', () {
      expect(
        status(SyncPhase.failed, failed: 1).description,
        'O servidor recusou 1 operação.',
      );
      expect(
        status(SyncPhase.failed, failed: 2, pullFailed: true).description,
        'O servidor recusou 2 operações. Não foi possível baixar as '
        'novidades do servidor.',
      );
      for (final phase in SyncPhase.values) {
        expect(status(phase, pending: 1).description, isNotEmpty);
      }
    });

    test('tentar de novo só onde faz sentido', () {
      expect(status(SyncPhase.failed).offersRetry, isTrue);
      expect(status(SyncPhase.offline).offersRetry, isTrue);
      expect(status(SyncPhase.pending).offersRetry, isTrue);
      expect(status(SyncPhase.waiting).offersRetry, isTrue);
      expect(status(SyncPhase.synced).offersRetry, isFalse);
      expect(status(SyncPhase.syncing).offersRetry, isFalse);
      expect(SyncStatus.unavailable.offersRetry, isFalse);
    });

    test('último envio em relação a hoje', () {
      final now = DateTime(2026, 11, 24, 18);
      expect(lastSyncLabel(null, now), 'Ainda não nesta sessão');
      expect(
        lastSyncLabel(DateTime(2026, 11, 24, 14, 32), now),
        'hoje às 14:32',
      );
      expect(
        lastSyncLabel(DateTime(2026, 11, 23, 9, 5), now),
        'ontem às 09:05',
      );
      expect(
        lastSyncLabel(DateTime(2026, 11, 18, 21, 40), now),
        '18/11 às 21:40',
      );
    });
  });

  test('SyncActivity guarda o que recebe', () {
    final at = DateTime(2026);
    const empty = SyncActivity();
    final activity = SyncActivity(
      running: true,
      lastOutcome: SyncOutcome.offline,
      lastSuccessAt: at,
    );

    expect(empty.running, isFalse);
    expect(activity.lastOutcome, SyncOutcome.offline);
    expect(activity.lastSuccessAt, at);
  });
}
