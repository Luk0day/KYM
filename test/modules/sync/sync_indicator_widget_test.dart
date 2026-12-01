import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/theme/app_theme.dart';
import 'package:kym/modules/sync/domain/entities/sync_activity.dart';
import 'package:kym/modules/sync/domain/entities/sync_conflict_notice.dart';
import 'package:kym/modules/sync/domain/usecases/dismiss_sync_conflicts.dart';
import 'package:kym/modules/sync/domain/usecases/retry_sync.dart';
import 'package:kym/modules/sync/domain/usecases/sync_on_reconnect.dart';
import 'package:kym/modules/sync/domain/usecases/watch_sync_status.dart';
import 'package:kym/modules/sync/presenter/controllers/sync_status_controller.dart';
import 'package:kym/modules/sync/presenter/widgets/sync_status_badge.dart';
import 'package:kym/modules/sync/presenter/widgets/sync_summary_sheet.dart';
import 'package:kym/shared/presenter/widgets/kym_sync_indicator.dart';

import '../../support/sync_fakes.dart';

void main() {
  late FakeConnectivityMonitor monitor;
  late FakeSyncGateway gateway;
  final now = DateTime(2026, 11, 24, 18);

  setUp(() {
    monitor = FakeConnectivityMonitor();
    gateway = FakeSyncGateway();
  });

  tearDown(() async {
    await monitor.close();
    await gateway.close();
  });

  SyncStatusController controller() {
    final c = SyncStatusController(
      WatchSyncStatus(monitor, gateway),
      SyncOnReconnect(monitor, gateway, delay: Duration.zero),
      RetrySync(gateway),
      dismissConflicts: DismissSyncConflicts(gateway),
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<SyncStatusController> pumpBadge(
    WidgetTester tester, {
    SyncStatusController? using,
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final c = using ?? controller();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: Scaffold(
            body: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Expanded(child: Text('Lojas')),
                    const SizedBox(width: 12),
                    Flexible(
                      child: SyncStatusBadge(controller: c, clock: () => now),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    // A rodada em andamento tem animação infinita: pump, não pumpAndSettle.
    await tester.runAsync(pumpEventQueue);
    await tester.pump();
    return c;
  }

  KymSyncIndicator indicator(WidgetTester tester) =>
      tester.widget<KymSyncIndicator>(find.byType(KymSyncIndicator).first);

  group('os 5 visuais', () {
    testWidgets('sincronizado: verde', (tester) async {
      await pumpBadge(tester);

      expect(find.text('Sincronizado'), findsOneWidget);
      expect(indicator(tester).tone, KymSyncTone.done);
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    });

    testWidgets('pendências: "N pendentes"', (tester) async {
      gateway = FakeSyncGateway(pending: 3);
      await pumpBadge(tester);

      expect(find.text('3 pendentes'), findsOneWidget);
      expect(indicator(tester).tone, KymSyncTone.pending);
    });

    testWidgets('sincronizando: com animação', (tester) async {
      gateway = FakeSyncGateway(activity: const SyncActivity(running: true));
      await pumpBadge(tester);

      expect(find.text('Sincronizando'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('offline: cinza, com as pendências', (tester) async {
      monitor = FakeConnectivityMonitor(online: false);
      gateway = FakeSyncGateway(pending: 1);
      await pumpBadge(tester);

      expect(find.text('Offline · 1 pendente'), findsOneWidget);
      expect(indicator(tester).tone, KymSyncTone.offline);
      expect(find.byIcon(Icons.cloud_off_rounded), findsOneWidget);
    });

    testWidgets('erro: vermelho, "Falha ao sincronizar"', (tester) async {
      gateway = FakeSyncGateway(pending: 1, failed: 1);
      await pumpBadge(tester);

      expect(find.text('Falha ao sincronizar'), findsOneWidget);
      expect(indicator(tester).tone, KymSyncTone.error);
    });

    testWidgets('modo fake: neutro', (tester) async {
      final c = SyncStatusController.unavailable();
      addTearDown(c.dispose);
      await pumpBadge(tester, using: c);

      expect(find.text('Sem sincronização'), findsOneWidget);
      expect(indicator(tester).tone, KymSyncTone.neutral);
    });

    testWidgets('muda sozinho quando a rede cai', (tester) async {
      await pumpBadge(tester);
      expect(find.text('Sincronizado'), findsOneWidget);

      monitor.set(false);
      await tester.runAsync(pumpEventQueue);
      await tester.pump();

      expect(find.text('Offline'), findsOneWidget);
    });
  });

  group('resumo', () {
    Future<void> open(WidgetTester tester) async {
      await tester.tap(find.byType(SyncStatusBadge));
      await tester.pumpAndSettle();
    }

    testWidgets('mostra pendências, último envio e explica a situação', (
      tester,
    ) async {
      gateway = FakeSyncGateway(
        pending: 2,
        activity: SyncActivity(
          lastOutcome: SyncOutcome.reachedServer,
          lastSuccessAt: DateTime(2026, 11, 24, 14, 32),
        ),
      );
      await pumpBadge(tester);
      await open(tester);

      expect(find.text('Sincronização'), findsOneWidget);
      expect(find.text('Pendentes'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('hoje às 14:32'), findsOneWidget);
      expect(find.textContaining('2 operações esperando envio'), findsOneWidget);
      expect(find.text('Tentar de novo'), findsOneWidget);
    });

    testWidgets('erro: mostra as recusadas e tentar de novo reenvia', (
      tester,
    ) async {
      gateway = FakeSyncGateway(pending: 1, failed: 1);
      await pumpBadge(tester);
      await open(tester);

      expect(find.text('Recusadas pelo servidor'), findsOneWidget);
      expect(find.text('O servidor recusou 1 operação.'), findsOneWidget);
      expect(find.text('Ainda não nesta sessão'), findsOneWidget);

      await tester.tap(find.text('Tentar de novo'));
      await tester.runAsync(pumpEventQueue);
      await tester.pump();

      expect(gateway.retryCalls, 1);
      expect(gateway.syncCalls, 1);
      expect(find.text(retryErrorMessage), findsNothing);
    });

    testWidgets('falha inesperada ao tentar de novo avisa', (tester) async {
      gateway = FakeSyncGateway(failed: 1)..syncError = StateError('boom');
      await pumpBadge(tester);
      await open(tester);

      await tester.tap(find.text('Tentar de novo'));
      await tester.runAsync(pumpEventQueue);
      await tester.pump();

      expect(find.text(retryErrorMessage), findsOneWidget);
    });

    testWidgets('sincronizado não oferece tentar de novo', (tester) async {
      await pumpBadge(tester);
      await open(tester);

      expect(find.text('Tudo o que você fez já está na nuvem.'), findsOneWidget);
      expect(find.text('Tentar de novo'), findsNothing);
    });

    testWidgets('modo fake explica que não sincroniza', (tester) async {
      final c = SyncStatusController.unavailable();
      addTearDown(c.dispose);
      await pumpBadge(tester, using: c);
      await open(tester);

      expect(find.textContaining('desligada'), findsOneWidget);
      expect(find.text('Pendentes'), findsNothing);
      expect(find.text('Tentar de novo'), findsNothing);
    });
  });

  group('acessibilidade e layout', () {
    testWidgets('atende às guidelines de toque, rótulo e contraste', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      gateway = FakeSyncGateway(pending: 1, failed: 1);
      await pumpBadge(tester);

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));

      expect(
        tester.getSemantics(find.byType(KymSyncIndicator)),
        matchesSemantics(
          label: 'Sincronização: Falha ao sincronizar',
          hint: 'Toque para ver o resumo',
          isButton: true,
          hasTapAction: true,
          hasFocusAction: true,
          isFocusable: true,
        ),
      );
      handle.dispose();
    });

    testWidgets('os outros visuais também têm contraste', (tester) async {
      final handle = tester.ensureSemantics();
      for (final setup in <void Function()>[
        () {},
        () => gateway.pending = 2,
        () => monitor.set(false),
      ]) {
        setup();
        await pumpBadge(tester);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }
      handle.dispose();
    });

    testWidgets('resumo atende às guidelines', (tester) async {
      final handle = tester.ensureSemantics();
      gateway = FakeSyncGateway(pending: 1, failed: 1);
      await pumpBadge(tester);
      await tester.tap(find.byType(SyncStatusBadge));
      await tester.pumpAndSettle();

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    });

    for (final (name, size) in [
      ('tela pequena', const Size(320, 568)),
      ('paisagem', const Size(844, 390)),
    ]) {
      testWidgets('$name não estoura', (tester) async {
        monitor = FakeConnectivityMonitor(online: false);
        gateway = FakeSyncGateway(pending: 12);
        await pumpBadge(tester, size: size);
        await tester.tap(find.byType(SyncStatusBadge));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('fonte do sistema em 200% não quebra o layout', (
      tester,
    ) async {
      monitor = FakeConnectivityMonitor(online: false);
      gateway = FakeSyncGateway(pending: 12);
      await pumpBadge(tester, textScale: 2);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byType(SyncStatusBadge));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Offline · 12 pendentes'), findsWidgets);
    });
  });

  group('conflitos (B22)', () {
    final conflict = SyncConflictNotice(
      id: 1,
      subject: ConflictSubject.order,
      label: 'Freezer · Loja Centro',
      detectedAt: now,
    );
    const message = 'A ordem de Freezer · Loja Centro foi alterada por outra '
        'pessoa. A sua alteração foi descartada.';

    Future<void> openWithConflict(WidgetTester tester) async {
      gateway.conflicts = [conflict];
      await pumpBadge(tester);
      await tester.tap(find.byType(SyncStatusBadge));
      await tester.pumpAndSettle();
    }

    testWidgets('o selo avisa e o resumo lista o que foi descartado', (
      tester,
    ) async {
      await openWithConflict(tester);

      expect(find.text('1 alteração descartada'), findsWidgets);
      expect(indicator(tester).tone, KymSyncTone.warning);
      expect(find.text('Alterações descartadas'), findsOneWidget);
      expect(find.text(message), findsOneWidget);
      expect(find.text('Tentar de novo'), findsNothing);
    });

    testWidgets('"Entendi" dispensa os avisos', (tester) async {
      await openWithConflict(tester);

      await tester.tap(find.text('Entendi'));
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();

      expect(gateway.dismissCalls, 1);
      expect(find.text(message), findsNothing);
      expect(find.text('Sincronizado'), findsWidgets);
    });

    testWidgets('erro ao dispensar avisa e mantém a lista', (tester) async {
      gateway.dismissError = StateError('banco');
      await openWithConflict(tester);

      await tester.tap(find.text('Entendi'));
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();

      expect(find.text(dismissErrorMessage), findsOneWidget);
      expect(find.text(message), findsOneWidget);
    });

    testWidgets('acessível e sem estourar com fonte em 200%', (tester) async {
      final handle = tester.ensureSemantics();
      gateway.conflicts = [conflict];
      await pumpBadge(tester, size: const Size(320, 568), textScale: 2);
      await tester.tap(find.byType(SyncStatusBadge));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    });
  });
}
