import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/storage/key_value_store.dart';
import 'package:kym/app/storage/storage_keys.dart';
import 'package:kym/app/theme/app_theme.dart';
import 'package:kym/modules/auth/domain/entities/authenticated_user.dart';
import 'package:kym/modules/auth/domain/entities/user_role.dart';
import 'package:kym/modules/auth/domain/usecases/get_current_user.dart';
import 'package:kym/modules/auth/domain/usecases/sign_out.dart';
import 'package:kym/modules/auth/infra/datasources/fake_auth_datasource.dart';
import 'package:kym/modules/auth/infra/repositories/auth_repository_impl.dart';
import 'package:kym/modules/auth/presenter/controllers/session_controller.dart';
import 'package:kym/modules/profile/domain/services/app_version_provider.dart';
import 'package:kym/modules/profile/domain/usecases/notification_preference.dart';
import 'package:kym/modules/profile/domain/usecases/prepare_sign_out.dart';
import 'package:kym/modules/profile/domain/usecases/sync_now.dart';
import 'package:kym/modules/profile/infra/services/key_value_notification_settings.dart';
import 'package:kym/modules/profile/presenter/controllers/profile_controller.dart';
import 'package:kym/modules/profile/presenter/pages/profile_page.dart';
import 'package:kym/modules/profile/presenter/widgets/sign_out_dialog.dart';
import 'package:kym/modules/reminders/domain/usecases/reminder_usecases.dart';
import 'package:kym/modules/sync/domain/entities/unsent_operations.dart';
import 'package:kym/modules/sync/domain/usecases/retry_sync.dart';
import 'package:kym/modules/sync/domain/usecases/sync_on_reconnect.dart';
import 'package:kym/modules/sync/domain/usecases/watch_sync_status.dart';
import 'package:kym/modules/sync/presenter/controllers/sync_status_controller.dart';
import 'package:kym/modules/sync/presenter/widgets/sync_status_badge.dart';

import '../../support/reminder_fakes.dart';
import '../../support/sync_fakes.dart';

class _Version implements AppVersionProvider {
  @override
  Future<String> version() async => '1.0.0 (1)';
}

class _FailingWrites extends InMemoryKeyValueStore {
  @override
  Future<void> write(String key, String value) async =>
      throw StateError('disco');
}

void main() {
  group('mensagem depois de sincronizar e sair', () {
    test('só esperando conexão fala de conexão', () {
      expect(
        stillPendingMessage(const UnsentOperations(own: 2)),
        'Ainda falta enviar 2 operações. Confira a conexão e tente de novo.',
      );
    });

    test('só recusadas não fala de conexão', () {
      final text = stillPendingMessage(
        const UnsentOperations(own: 1, refused: 1),
      );
      expect(text, contains('O servidor recusou 1 operação'));
      expect(text, contains('ela será perdida'));
      expect(text, isNot(contains('conexão')));
    });

    test('recusadas e esperando conexão aparecem separadas', () {
      expect(
        stillPendingMessage(const UnsentOperations(own: 3, refused: 2)),
        'O servidor recusou 2 operações, e 1 operação ainda espera conexão. '
        'Confira a conexão e tente de novo.',
      );
    });
  });


  late FakeConnectivityMonitor monitor;
  late FakeSyncGateway gateway;
  late InMemoryKeyValueStore prefs;
  late int signedOut;
  late int refreshes;
  final now = DateTime(2026, 11, 29, 18);

  setUp(() {
    monitor = FakeConnectivityMonitor();
    gateway = FakeSyncGateway();
    prefs = InMemoryKeyValueStore();
    signedOut = 0;
    refreshes = 0;
  });

  tearDown(() async {
    await monitor.close();
    await gateway.close();
  });

  SessionController session(UserRole role) {
    final repository = AuthRepositoryImpl(
      FakeAuthDataSource(latency: Duration.zero),
    );
    final controller =
        SessionController(GetCurrentUser(repository), SignOut(repository));
    // Sair encerra a sessão; quem navega para o login é a casca.
    controller.addListener(() {
      if (controller.user == null) signedOut++;
    });
    return controller
      ..start(
        AuthenticatedUser(
          id: 'u1',
          email: 'maria@kym.test',
          role: role,
          displayName: 'Maria da Silva',
        ),
      );
  }

  Future<ProfileController> pump(
    WidgetTester tester, {
    UserRole role = UserRole.tecnico,
    Size size = const Size(390, 844),
    double textScale = 1,
    FakeReminderNotifications? reminders,
    bool permissionAsked = false,
    Widget? syncIndicator,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final settings = KeyValueNotificationSettings(prefs);
    final sessionController = session(role);
    if (permissionAsked) {
      await prefs.write(StorageKeys.notificationsPermissionAsked, 'true');
    }
    final controller = ProfileController(
      sessionController,
      GetNotificationsEnabled(settings),
      SetNotificationsEnabled(settings),
      CountUnsentOperations(gateway, FakeDraftFlusher()),
      SyncBeforeSignOut(gateway, FakeDraftFlusher()),
      SyncNow(gateway),
      _Version(),
      permission: reminders == null
          ? null
          : AskReminderPermission(settings, reminders),
      onRemindersChanged: reminders == null ? null : () async => refreshes++,
      testReminder: reminders == null
          ? null
          : ScheduleTestReminder(reminders, clock: () => now),
    );
    final status = SyncStatusController(
      WatchSyncStatus(monitor, gateway),
      SyncOnReconnect(monitor, gateway, delay: Duration.zero),
      RetrySync(gateway),
    );
    addTearDown(controller.dispose);
    addTearDown(status.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          // Como a casca: sem sessão, a tela de perfil dá lugar ao login.
          child: ListenableBuilder(
            listenable: sessionController,
            builder: (context, _) => sessionController.user == null
                ? const Scaffold(body: Text('login'))
                : ProfilePage(
                    controller: controller,
                    syncStatus: status,
                    syncIndicator: syncIndicator ??
                        SyncStatusBadge(controller: status, clock: () => now),
                    clock: () => now,
                  ),
          ),
        ),
      ),
    );
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();
    return controller;
  }

  Future<void> tapSignOut(WidgetTester tester) async {
    await tester.scrollUntilVisible(find.text('Sair da conta'), 200);
    await tester.tap(find.text('Sair da conta'));
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();
  }

  testWidgets('mostra nome, e-mail, perfil, sincronização e versão', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text('MS'), findsOneWidget);
    expect(find.text('Maria da Silva'), findsOneWidget);
    expect(find.text('maria@kym.test'), findsOneWidget);
    expect(find.text('TÉCNICO'), findsOneWidget);
    expect(find.text('Sincronização'), findsOneWidget);
    expect(find.text('Pendentes'), findsOneWidget);
    expect(find.byType(SyncStatusBadge), findsOneWidget);
    expect(find.text('Lembretes de manutenção'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Versão 1.0.0 (1)'), 200);
    expect(find.text('Versão 1.0.0 (1)'), findsOneWidget);
  });

  testWidgets('o indicador de sync fica alinhado à direita do título', (
    tester,
  ) async {
    // Largura fixa: a fonte de teste é mais larga que a real e faria o
    // selo ocupar a metade da linha por acaso.
    const badge = Key('selo');
    await pump(
      tester,
      syncIndicator: const SizedBox(key: badge, width: 80, height: 28),
    );

    // Tela de 390 com margem lateral de 20.
    expect(tester.getTopRight(find.byKey(badge)).dx, 370);
  });

  testWidgets('lojista não vê os lembretes', (tester) async {
    await pump(tester, role: UserRole.lojista);

    expect(find.text('LOJISTA'), findsOneWidget);
    expect(find.text('Lembretes de manutenção'), findsNothing);
  });

  testWidgets('o switch liga e desliga os lembretes', (tester) async {
    await pump(tester);

    await tester.tap(find.byType(Switch));
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();

    expect(await prefs.read('kym.prefs.notifications_enabled'), 'false');
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
  });

  testWidgets('sincronizar agora faz a baixada completa', (tester) async {
    await pump(tester);

    await tester.tap(find.text('Sincronizar agora'));
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();

    expect(gateway.fullSyncCalls, 1);
    expect(find.text(syncNowErrorMessage), findsNothing);
  });

  testWidgets('erro ao sincronizar agora avisa', (tester) async {
    gateway.syncError = StateError('boom');
    await pump(tester);

    await tester.tap(find.text('Sincronizar agora'));
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();

    expect(find.text(syncNowErrorMessage), findsOneWidget);
  });

  group('lembretes (B49)', () {
    testWidgets('permissão negada aparece no switch', (tester) async {
      final reminders = FakeReminderNotifications()..granted = false;
      await pump(tester, reminders: reminders, permissionAsked: true);

      expect(find.text(permissionDeniedMessage), findsOneWidget);
    });

    testWidgets('sem pedido anterior, não mostra permissão negada', (
      tester,
    ) async {
      final reminders = FakeReminderNotifications()..granted = false;
      await pump(tester, reminders: reminders);

      expect(find.text(permissionDeniedMessage), findsNothing);
    });

    testWidgets('ao voltar ao app com a permissão liberada, o aviso some', (
      tester,
    ) async {
      final reminders = FakeReminderNotifications()..granted = false;
      await pump(tester, reminders: reminders, permissionAsked: true);
      expect(find.text(permissionDeniedMessage), findsOneWidget);

      reminders.granted = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();

      expect(find.text(permissionDeniedMessage), findsNothing);
    });

    testWidgets('religar o switch pede a permissão de novo', (tester) async {
      final reminders = FakeReminderNotifications()..granted = false;
      await pump(tester, reminders: reminders, permissionAsked: true);

      await tester.tap(find.byType(Switch));
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();
      expect(find.text(permissionDeniedMessage), findsNothing);
      expect(reminders.requestCalls, 0);

      await tester.tap(find.byType(Switch));
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();

      expect(reminders.requestCalls, 1);
      expect(find.text(permissionDeniedMessage), findsNothing);
      expect(refreshes, 2);
    });

    testWidgets('continua negada: o aviso volta', (tester) async {
      final reminders = FakeReminderNotifications()
        ..granted = false
        ..grantOnRequest = false;
      await pump(tester, reminders: reminders, permissionAsked: true);

      await tester.tap(find.byType(Switch));
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Switch));
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();

      expect(find.text(permissionDeniedMessage), findsOneWidget);
    });

    testWidgets('sem salvar a preferência, reagenda com o valor antigo', (
      tester,
    ) async {
      prefs = _FailingWrites();
      await pump(tester, reminders: FakeReminderNotifications());

      await tester.tap(find.byType(Switch));
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();

      expect(find.text(notificationsErrorMessage), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      expect(refreshes, 1);
    });

    testWidgets('testar lembrete (debug) agenda e avisa', (tester) async {
      final reminders = FakeReminderNotifications();
      await pump(tester, reminders: reminders);

      await tester.scrollUntilVisible(
        find.text('Testar lembrete em 10 s'),
        200,
      );
      await tester.tap(find.text('Testar lembrete em 10 s'));
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();

      expect(reminders.tests, hasLength(1));
      expect(find.text(testReminderScheduledMessage), findsOneWidget);
    });

    testWidgets('erro no lembrete de teste avisa', (tester) async {
      final reminders = FakeReminderNotifications();
      await pump(tester, reminders: reminders);
      reminders.error = StateError('plugin');

      await tester.scrollUntilVisible(
        find.text('Testar lembrete em 10 s'),
        200,
      );
      await tester.tap(find.text('Testar lembrete em 10 s'));
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();

      expect(find.text(testReminderErrorMessage), findsOneWidget);
    });

    testWidgets('sem o agendador (B16), não há botão de teste', (tester) async {
      await pump(tester);
      expect(find.text('Testar lembrete em 10 s'), findsNothing);
    });
  });

  testWidgets('durante o sincronizar agora, o sair fica desabilitado', (
    tester,
  ) async {
    gateway.syncGate = Completer<void>();
    await pump(tester);

    await tester.tap(find.text('Sincronizar agora'));
    await tester.pump();

    await tester.scrollUntilVisible(find.text('Sair da conta'), 200);
    final signOut = find.widgetWithText(OutlinedButton, 'Sair da conta');
    expect(tester.widget<OutlinedButton>(signOut).onPressed, isNull);
    await tester.tap(find.text('Sair da conta'), warnIfMissed: false);
    await tester.pump();
    expect(signedOut, 0);

    gateway.syncGate!.complete();
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();
    expect(tester.widget<OutlinedButton>(signOut).onPressed, isNotNull);
  });

  group('sair', () {
    testWidgets('sem pendências sai direto', (tester) async {
      await pump(tester);

      await tapSignOut(tester);

      expect(find.byType(AlertDialog), findsNothing);
      expect(signedOut, 1);
    });

    testWidgets('com pendências mostra o aviso com o número', (tester) async {
      gateway = FakeSyncGateway(pending: 3);
      await pump(tester);

      await tapSignOut(tester);

      expect(find.text('Sair com pendências?'), findsOneWidget);
      expect(
        find.text(pendingWarning(const UnsentOperations(own: 3))),
        findsOneWidget,
      );
      expect(signedOut, 0);
    });

    testWidgets('cancelar fica no perfil', (tester) async {
      gateway = FakeSyncGateway(pending: 1);
      await pump(tester);
      await tapSignOut(tester);

      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(signedOut, 0);
    });

    testWidgets('sair mesmo assim sai', (tester) async {
      gateway = FakeSyncGateway(pending: 1);
      await pump(tester);
      await tapSignOut(tester);

      await tester.tap(find.text('Sair mesmo assim'));
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();

      expect(signedOut, 1);
    });

    testWidgets('sincronizar e sair: sai quando a fila zera', (tester) async {
      gateway = FakeSyncGateway(pending: 2)..pendingAfterSync = 0;
      await pump(tester);
      await tapSignOut(tester);

      await tester.tap(find.text('Sincronizar e sair'));
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();

      expect(signedOut, 1);
    });

    testWidgets('sincronizar e sair: avisa o que sobrou e fica', (
      tester,
    ) async {
      gateway = FakeSyncGateway(pending: 2)..pendingAfterSync = 1;
      await pump(tester);
      await tapSignOut(tester);

      await tester.tap(find.text('Sincronizar e sair'));
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();

      expect(
        find.text(stillPendingMessage(const UnsentOperations(own: 1))),
        findsOneWidget,
      );
      expect(signedOut, 0);
    });

    testWidgets('com pendências de outro usuário, mostra o parágrafo dele', (
      tester,
    ) async {
      gateway = FakeSyncGateway()
        ..unsent = const UnsentOperations(own: 2, others: 3);
      await pump(tester);

      await tapSignOut(tester);

      expect(
        find.text(pendingWarning(const UnsentOperations(own: 2))),
        findsOneWidget,
      );
      expect(find.text(othersWarning(3)), findsOneWidget);
      expect(find.text('Sincronizar e sair'), findsOneWidget);
    });

    testWidgets('só de outro usuário: sem o botão de sincronizar', (
      tester,
    ) async {
      gateway = FakeSyncGateway()..unsent = const UnsentOperations(others: 1);
      await pump(tester);

      await tapSignOut(tester);

      expect(find.text(othersWarning(1)), findsOneWidget);
      expect(find.textContaining('que ainda não foi'), findsNothing);
      expect(find.text('Sincronizar e sair'), findsNothing);
      expect(find.text('Sair mesmo assim'), findsOneWidget);
    });

    testWidgets(
      'sincronizar e sair: sobrando só as de outro, reabre sem o botão',
      (tester) async {
        gateway = FakeSyncGateway(pending: 1)
          ..unsentAfterSync = const UnsentOperations(others: 2);
        await pump(tester);
        await tapSignOut(tester);

        await tester.tap(find.text('Sincronizar e sair'));
        await tester.runAsync(pumpEventQueue);
        await tester.pumpAndSettle();

        expect(find.text(othersWarning(2)), findsOneWidget);
        expect(find.text('Sincronizar e sair'), findsNothing);
        expect(signedOut, 0);
      },
    );
  });

  test('textos do aviso', () {
    expect(
      pendingWarning(const UnsentOperations(own: 1)),
      startsWith('Há 1 operação que ainda não foi'),
    );
    expect(pendingWarning(null), startsWith('Há operações que ainda não'));
    expect(
      stillPendingMessage(const UnsentOperations(own: 2)),
      contains('2 operações'),
    );
    expect(stillPendingMessage(null), startsWith('Ainda há operações'));
  });

  group('acessibilidade e layout', () {
    testWidgets('atende às guidelines de toque, rótulo e contraste', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pump(tester);

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    });

    testWidgets('o diálogo também atende às guidelines', (tester) async {
      final handle = tester.ensureSemantics();
      gateway = FakeSyncGateway(pending: 2);
      await pump(tester);
      await tapSignOut(tester);

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    });

    testWidgets('o perfil é lido como um rótulo só', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester);

      expect(find.bySemanticsLabel('Perfil: Técnico'), findsOneWidget);
      handle.dispose();
    });

    for (final (name, size, scale) in [
      ('tela pequena', const Size(320, 568), 1.0),
      ('paisagem', const Size(844, 390), 1.0),
      ('fonte em 200%', const Size(390, 844), 2.0),
    ]) {
      testWidgets('$name não estoura', (tester) async {
        gateway = FakeSyncGateway(pending: 12);
        await pump(tester, size: size, textScale: scale);
        expect(tester.takeException(), isNull);

        await tapSignOut(tester);
        expect(tester.takeException(), isNull);
        expect(find.text('Sair com pendências?'), findsOneWidget);
      });
    }
  });
}
