import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/modules/sync/domain/entities/sync_activity.dart';
import 'package:kym/modules/sync/domain/entities/sync_status.dart';
import 'package:kym/modules/sync/domain/usecases/retry_sync.dart';
import 'package:kym/modules/sync/domain/usecases/sync_on_reconnect.dart';
import 'package:kym/modules/sync/domain/usecases/watch_sync_status.dart';

import '../../support/sync_fakes.dart';

void main() {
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

  group('WatchSyncStatus', () {
    test('acompanha as transições de rede, fila e serviço', () async {
      final phases = <SyncPhase>[];
      final sub = WatchSyncStatus(monitor, gateway)()
          .listen((s) => phases.add(s.phase));
      await pumpEventQueue();

      // Um passo por vez: fontes diferentes não garantem ordem entre si.
      for (final step in <void Function()>[
        () => gateway.pending = 1,
        () => monitor.set(false),
        () => monitor.set(true),
        () => gateway.activity = const SyncActivity(running: true),
        () => gateway.pending = 0,
        () => gateway.activity = const SyncActivity(
              lastOutcome: SyncOutcome.reachedServer,
            ),
        () => gateway.failed = 1,
      ]) {
        step();
        await pumpEventQueue();
      }
      await sub.cancel();

      expect(phases, [
        SyncPhase.synced,
        SyncPhase.pending,
        SyncPhase.offline,
        SyncPhase.pending,
        SyncPhase.syncing,
        // A fila esvaziou durante a rodada: mesma fase, contagem nova.
        SyncPhase.syncing,
        SyncPhase.synced,
        SyncPhase.failed,
      ]);
    });

    test('não repete a mesma situação seguida', () async {
      final statuses = <SyncStatus>[];
      final sub = WatchSyncStatus(monitor, gateway)().listen(statuses.add);
      await pumpEventQueue();

      // Mesmo resultado: a rodada terminou de novo sem mudar nada.
      gateway.activity = const SyncActivity(
        lastOutcome: SyncOutcome.reachedServer,
      );
      await pumpEventQueue();
      await sub.cancel();

      expect(statuses, hasLength(1));
    });
  });

  group('SyncOnReconnect', () {
    test('sincroniza 2 s depois de a rede voltar', () {
      fakeAsync((async) {
        monitor = FakeConnectivityMonitor(online: false);
        final reconnect = SyncOnReconnect(monitor, gateway)..start();
        async.flushMicrotasks();

        monitor.set(true);
        async.elapse(const Duration(milliseconds: 1999));
        expect(gateway.syncCalls, 0);

        async.elapse(const Duration(milliseconds: 1));
        expect(gateway.syncCalls, 1);

        reconnect.stop();
        async.flushMicrotasks();
      });
    });

    test('rede oscilando dentro da espera não dispara', () {
      fakeAsync((async) {
        monitor = FakeConnectivityMonitor(online: false);
        final reconnect = SyncOnReconnect(monitor, gateway)..start();
        async.flushMicrotasks();

        monitor.set(true);
        async.elapse(const Duration(seconds: 1));
        monitor.set(false);
        async.elapse(const Duration(seconds: 5));
        expect(gateway.syncCalls, 0);

        // Voltou e ficou: aí sim, uma vez só.
        monitor.set(true);
        async.elapse(const Duration(milliseconds: 500));
        monitor
          ..set(false)
          ..set(true);
        async.elapse(const Duration(seconds: 5));
        expect(gateway.syncCalls, 1);

        reconnect.stop();
        async.flushMicrotasks();
      });
    });

    test('o primeiro valor não conta como volta da rede', () {
      fakeAsync((async) {
        final reconnect = SyncOnReconnect(monitor, gateway)..start();
        async.elapse(const Duration(seconds: 5));

        expect(gateway.syncCalls, 0);
        reconnect.stop();
        async.flushMicrotasks();
      });
    });

    test('erro ao sincronizar na volta da rede não escapa', () {
      final errors = <Object>[];
      runZonedGuarded(
        () => fakeAsync((async) {
          monitor = FakeConnectivityMonitor(online: false);
          gateway.syncError = StateError('drift fechado');
          final reconnect = SyncOnReconnect(monitor, gateway)..start();
          async.flushMicrotasks();

          monitor.set(true);
          async
            ..elapse(const Duration(seconds: 2))
            ..flushMicrotasks();
          expect(gateway.syncCalls, 1);

          reconnect.stop();
          async.flushMicrotasks();
        }),
        (error, _) => errors.add(error),
      );

      expect(errors, isEmpty);
    });

    test('stop cancela a espera e start duas vezes não duplica', () {
      fakeAsync((async) {
        monitor = FakeConnectivityMonitor(online: false);
        final reconnect = SyncOnReconnect(monitor, gateway)
          ..start()
          ..start();
        async.flushMicrotasks();
        expect(reconnect.isStarted, isTrue);

        monitor.set(true);
        reconnect.stop();
        async
          ..flushMicrotasks()
          ..elapse(const Duration(seconds: 5));

        expect(gateway.syncCalls, 0);
        expect(reconnect.isStarted, isFalse);
      });
    });
  });

  test('RetrySync devolve as recusadas à fila e sincroniza', () async {
    await RetrySync(gateway)();

    expect(gateway.retryCalls, 1);
    expect(gateway.syncCalls, 1);
  });
}
