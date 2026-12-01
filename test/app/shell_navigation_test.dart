import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/app.dart';
import 'package:kym/app/app_module.dart';
import 'package:kym/app/database/app_database.dart';
import 'package:kym/modules/auth/infra/datasources/fake_auth_datasource.dart';
import 'package:kym/modules/auth/presenter/pages/login_page.dart';
import 'package:kym/modules/home/home_routes.dart';
import 'package:kym/modules/home/presenter/pages/shell_page.dart';
import 'package:kym/modules/scanner/presenter/pages/scanner_page.dart';
import 'package:kym/modules/scanner/scanner_routes.dart';
import 'package:kym/modules/stores/presenter/pages/store_detail_page.dart';
import 'package:kym/modules/stores/presenter/pages/store_form_page.dart';
import 'package:kym/shared/presenter/widgets/kym_form_scaffold.dart';
import 'package:kym/modules/sync/presenter/widgets/sync_status_badge.dart';
import 'package:kym/modules/sync/presenter/widgets/sync_summary_sheet.dart';
import 'package:kym/shared/presenter/widgets/kym_bottom_nav_bar.dart';
import 'package:kym/modules/reminders/domain/entities/reminder.dart';
import 'package:kym/modules/reminders/presenter/widgets/reminder_permission_dialog.dart';

import '../support/reminder_fakes.dart';

/// Como `testWidgets`, mas desmonta o app no fim: ao cancelar os streams da aba
/// Lojas o Drift agenda um timer, e ele não pode ficar pendente.
void shellTest(String name, Future<void> Function(WidgetTester tester) body) {
  testWidgets(name, (tester) async {
    await body(tester);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  });
}

Future<void> _pumpApp(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  FakeReminderNotifications? reminders,
  Duration authLatency = Duration.zero,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  // A aba Lojas lê o banco local, então o teste usa um em memória.
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);

  await tester.pumpWidget(
    ModularApp(
      module: AppModule(
        authDataSourceFactory: () => FakeAuthDataSource(latency: authLatency),
        databaseFactory: () => db,
        reminderNotificationsFactory:
            reminders == null ? null : () => reminders,
        // O scanner real não roda em teste: a câmera vira um espaço vazio.
        scannerCameraBuilder: (
          context, {
          required active,
          required onDetect,
          required onOpenSettings,
        }) => const SizedBox.expand(),
      ),
      child: const KymApp(),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _signIn(WidgetTester tester, String email) async {
  await tester.enterText(find.byType(TextFormField).at(0), email);
  await tester.enterText(find.byType(TextFormField).at(1), 'kym12345');
  await tester.ensureVisible(find.byType(FilledButton));
  await tester.pumpAndSettle();
  await tester.tap(find.byType(FilledButton));
  await tester.pumpAndSettle();
}

Future<void> _signOut(WidgetTester tester) async {
  await tester.tap(find.text('Perfil'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Sair da conta'));
  await tester.pumpAndSettle();
}

List<String> _barLabels(WidgetTester tester) {
  final bar = tester.widget<KymBottomNavBar>(find.byType(KymBottomNavBar));
  return [for (final item in bar.items) item.label];
}

void _navigateFromRoot(WidgetTester tester, String path) {
  tester.element(find.byType(ShellPage)).navigate(path);
}

void main() {
  reminderTests();

  group('barra por perfil', () {
    shellTest('técnico: Painel, Lojas, Escanear, Agenda e Perfil', (
      tester,
    ) async {
      await _pumpApp(tester);
      await _signIn(tester, 'tecnico@kym.test');

      expect(_barLabels(tester), [
        'Painel',
        'Lojas',
        'Escanear',
        'Agenda',
        'Perfil',
      ]);
      expect(find.text('Olá, Técnico'), findsOneWidget);
      expect(find.text('Técnico · 0 visitas hoje'), findsOneWidget);
    });

    shellTest('gestor: Painel, Lojas, Agenda, QR Codes e Perfil', (
      tester,
    ) async {
      await _pumpApp(tester);
      await _signIn(tester, 'gestor@kym.test');

      expect(_barLabels(tester), [
        'Painel',
        'Lojas',
        'Agenda',
        'QR Codes',
        'Perfil',
      ]);
      expect(find.text('Escanear'), findsNothing);
      expect(find.text('Olá, Gestor'), findsOneWidget);
    });

    shellTest('lojista: Lojas, Escanear e Perfil, abrindo em Lojas', (
      tester,
    ) async {
      await _pumpApp(tester);
      await _signIn(tester, 'lojista@kym.test');

      expect(_barLabels(tester), ['Lojas', 'Escanear', 'Perfil']);
      expect(find.text('Painel'), findsNothing);
      expect(find.text('Agenda'), findsNothing);
      expect(find.text('Lojas'), findsNWidgets(2));
    });
  });

  group('navegação', () {
    shellTest('trocar de aba mantém a barra e mostra a nova tela', (
      tester,
    ) async {
      await _pumpApp(tester);
      await _signIn(tester, 'tecnico@kym.test');

      await tester.tap(find.text('Agenda'));
      await tester.pumpAndSettle();

      expect(find.byType(KymBottomNavBar), findsOneWidget);
      expect(find.text('Agenda'), findsNWidgets(2));
      final bar = tester.widget<KymBottomNavBar>(find.byType(KymBottomNavBar));
      expect(bar.selectedIndex, 3);
    });

    shellTest('tocar na aba aberta não refaz a transição de tela', (
      tester,
    ) async {
      await _pumpApp(tester);
      await _signIn(tester, 'tecnico@kym.test');

      await tester.tap(find.text('Painel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Olá, Técnico'), findsOneWidget);

      await tester.pumpAndSettle();
      expect(find.text('Olá, Técnico'), findsOneWidget);
    });

    shellTest('botão central abre o leitor em tela cheia e volta', (
      tester,
    ) async {
      await _pumpApp(tester);
      await _signIn(tester, 'tecnico@kym.test');

      await tester.tap(find.byTooltip('Escanear QR Code'));
      await tester.pumpAndSettle();

      expect(find.byType(ScannerPage), findsOneWidget);
      expect(find.text('Leitor de QR Code'), findsOneWidget);

      await tester.tap(find.byTooltip('Voltar'));
      await tester.pumpAndSettle();

      expect(find.byType(ScannerPage), findsNothing);
      expect(find.text('Olá, Técnico'), findsOneWidget);
    });

    shellTest('trocar de aba durante a saída ainda termina no login', (
      tester,
    ) async {
      // Saída lenta, como um "Sincronizar e sair" enviando fotos.
      await _pumpApp(tester, authLatency: const Duration(seconds: 2));
      await _signIn(tester, 'tecnico@kym.test');
      await tester.tap(find.text('Perfil'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Sair da conta'));
      await tester.pump(const Duration(milliseconds: 100));
      // A tela de perfil sai de cena antes de a saída terminar.
      await tester.tap(find.text('Lojas'));
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      expect(find.byType(ShellPage), findsNothing);
      expect(find.byType(LoginPage), findsOneWidget);
    });

    shellTest('sair e entrar com outro perfil troca a barra', (tester) async {
      await _pumpApp(tester);
      await _signIn(tester, 'tecnico@kym.test');
      await _signOut(tester);

      expect(find.byType(TextFormField), findsNWidgets(2));

      await _signIn(tester, 'lojista@kym.test');

      expect(_barLabels(tester), ['Lojas', 'Escanear', 'Perfil']);
    });
  });

  group('guards', () {
    shellTest('técnico na rota de QR Codes volta para o Painel', (
      tester,
    ) async {
      await _pumpApp(tester);
      await _signIn(tester, 'tecnico@kym.test');
      await tester.tap(find.text('Lojas'));
      await tester.pumpAndSettle();

      _navigateFromRoot(tester, HomeRoutes.qrCodes);
      await tester.pumpAndSettle();

      expect(find.text('QR Codes'), findsNothing);
      expect(find.text('Olá, Técnico'), findsOneWidget);
    });

    shellTest('gestor não abre o leitor de QR', (tester) async {
      await _pumpApp(tester);
      await _signIn(tester, 'gestor@kym.test');

      _navigateFromRoot(tester, ScannerRoutes.root);
      await tester.pumpAndSettle();

      expect(find.byType(ScannerPage), findsNothing);
      expect(find.text('Olá, Gestor'), findsOneWidget);
    });

    shellTest('lojista na Agenda volta para Lojas', (tester) async {
      await _pumpApp(tester);
      await _signIn(tester, 'lojista@kym.test');
      await tester.tap(find.text('Perfil'));
      await tester.pumpAndSettle();

      _navigateFromRoot(tester, HomeRoutes.agenda);
      await tester.pumpAndSettle();

      expect(find.text('Lojas'), findsNWidgets(2));
      expect(find.text('Agenda'), findsNothing);
    });

    shellTest('/home abre a aba inicial do perfil', (tester) async {
      await _pumpApp(tester);
      await _signIn(tester, 'gestor@kym.test');
      await tester.tap(find.text('Perfil'));
      await tester.pumpAndSettle();

      _navigateFromRoot(tester, HomeRoutes.root);
      await tester.pumpAndSettle();

      expect(find.text('Olá, Gestor'), findsOneWidget);
    });
  });

  group('layout e acessibilidade', () {
    shellTest('tela larga usa NavigationRail com os mesmos destinos', (
      tester,
    ) async {
      await _pumpApp(tester, size: const Size(1024, 768));
      await _signIn(tester, 'tecnico@kym.test');

      expect(find.byType(KymBottomNavBar), findsNothing);
      final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
      expect(rail.destinations, hasLength(5));
      expect(rail.selectedIndex, 0);
      expect(rail.groupAlignment, 0);

      await tester.tap(find.text('Agenda'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<NavigationRail>(find.byType(NavigationRail))
            .selectedIndex,
        3,
      );
    });

    shellTest('girar a tela mantém a aba atual', (tester) async {
      await _pumpApp(tester);
      await _signIn(tester, 'tecnico@kym.test');
      await tester.tap(find.text('Agenda'));
      await tester.pumpAndSettle();

      tester.view.physicalSize = const Size(844, 390);
      await tester.pumpAndSettle();

      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.text('Agenda'), findsNWidgets(2));
    });

    shellTest('celular pequeno com fonte em 200% não quebra a barra', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await _pumpApp(tester, size: const Size(320, 640));
      await _signIn(tester, 'tecnico@kym.test');

      expect(tester.takeException(), isNull);
      expect(find.byType(KymBottomNavBar), findsOneWidget);
    });

    shellTest('indicador de sync no Painel, nas Lojas e no Perfil', (
      tester,
    ) async {
      await _pumpApp(tester);
      await _signIn(tester, 'tecnico@kym.test');

      // Modo fake: sem sincronização, o selo fica neutro.
      for (final tab in ['Painel', 'Lojas', 'Perfil']) {
        await tester.tap(find.text(tab).last);
        await tester.pumpAndSettle();
        expect(find.byType(SyncStatusBadge), findsOneWidget, reason: tab);
        expect(find.text('Sem sincronização'), findsOneWidget, reason: tab);
      }

      await tester.tap(find.byType(SyncStatusBadge));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(SyncSummarySheet),
          matching: find.textContaining('desligada'),
        ),
        findsOneWidget,
      );
    });

    shellTest('barra segue as diretrizes de acessibilidade', (tester) async {
      final handle = tester.ensureSemantics();
      await _pumpApp(tester);
      await _signIn(tester, 'tecnico@kym.test');

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    });
  });
}

String? _selectedTab(WidgetTester tester) {
  final bar = tester.widget<KymBottomNavBar>(find.byType(KymBottomNavBar));
  final index = bar.selectedIndex;
  return index == null ? null : bar.items[index].label;
}

void reminderTests() {
  group('lembretes (B49)', () {
    shellTest('técnico sem permissão: explica e pede no primeiro acesso', (
      tester,
    ) async {
      final reminders = FakeReminderNotifications()..granted = false;
      addTearDown(reminders.close);
      await _pumpApp(tester, reminders: reminders);
      await _signIn(tester, 'tecnico@kym.test');

      expect(find.text(reminderPermissionExplanation), findsOneWidget);
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();

      expect(reminders.requestCalls, 1);
      // Sem ordens no banco, a lista agendada fica vazia.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(reminders.scheduled, isEmpty);

      // Saiu e entrou de novo: não pergunta outra vez.
      await _signOut(tester);
      await _signIn(tester, 'tecnico@kym.test');
      expect(find.text(reminderPermissionExplanation), findsNothing);
    });

    shellTest('lojista não vê a explicação', (tester) async {
      final reminders = FakeReminderNotifications()..granted = false;
      addTearDown(reminders.close);
      await _pumpApp(tester, reminders: reminders);
      await _signIn(tester, 'lojista@kym.test');

      expect(find.text(reminderPermissionExplanation), findsNothing);
      expect(reminders.cancelAllCalls, greaterThan(0));
    });

    shellTest('o resumo do gestor abre a agenda', (tester) async {
      final reminders = FakeReminderNotifications()
        ..launchTarget = const OverdueOrdersTarget()
        ..launchUserId = 'fake-gestor-id';
      addTearDown(reminders.close);
      await _pumpApp(tester, reminders: reminders);
      await _signIn(tester, 'gestor@kym.test');

      expect(_selectedTab(tester), 'Agenda');

      await tester.tap(find.text('Painel'));
      await tester.pumpAndSettle();
      expect(_selectedTab(tester), 'Painel');

      reminders.tap(const OverdueOrdersTarget(), userId: 'fake-gestor-id');
      await tester.pumpAndSettle();
      expect(_selectedTab(tester), 'Agenda');
    });

    shellTest('toque guardado antes de a casca existir abre depois do '
        'primeiro quadro, sem erro', (tester) async {
      final reminders = FakeReminderNotifications();
      addTearDown(reminders.close);
      await _pumpApp(tester, reminders: reminders);
      await _signIn(tester, 'gestor@kym.test');
      await _signOut(tester);

      // Sem sessão e sem casca: o toque fica guardado.
      reminders.tap(const OverdueOrdersTarget(), userId: 'fake-gestor-id');
      await tester.pump();

      // A casca nova entrega o toque guardado fora do `initState`.
      await _signIn(tester, 'gestor@kym.test');

      expect(tester.takeException(), isNull);
      expect(find.byType(ShellPage), findsOneWidget);
      expect(_selectedTab(tester), 'Agenda');
    });

    shellTest('o resumo fecha a tela aberta por cima antes de ir à agenda', (
      tester,
    ) async {
      final reminders = FakeReminderNotifications();
      addTearDown(reminders.close);
      await _pumpApp(tester, reminders: reminders);
      await _signIn(tester, 'gestor@kym.test');
      await tester.tap(find.text('Lojas'));
      await tester.pumpAndSettle();
      tester
          .element(find.byType(ShellPage))
          .pushNamed(HomeRoutes.loja('s1'))
          .ignore();
      await tester.pumpAndSettle();
      expect(find.byType(StoreDetailPage), findsOneWidget);

      reminders.tap(const OverdueOrdersTarget(), userId: 'fake-gestor-id');
      await tester.pumpAndSettle();

      expect(find.byType(StoreDetailPage), findsNothing);
      expect(_selectedTab(tester), 'Agenda');
    });

    shellTest('o resumo não descarta um formulário preenchido sem perguntar', (
      tester,
    ) async {
      final reminders = FakeReminderNotifications();
      addTearDown(reminders.close);
      await _pumpApp(tester, reminders: reminders);
      await _signIn(tester, 'gestor@kym.test');
      await tester.tap(find.text('Lojas'));
      await tester.pumpAndSettle();
      tester
          .element(find.byType(ShellPage))
          .pushNamed(HomeRoutes.novaLoja)
          .ignore();
      await tester.pumpAndSettle();
      expect(find.byType(StoreFormPage), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, 'Loja nova');
      await tester.pumpAndSettle();

      reminders.tap(const OverdueOrdersTarget(), userId: 'fake-gestor-id');
      await tester.pumpAndSettle();

      // O formulário pergunta antes de descartar, e a aba não muda por baixo.
      expect(find.text(KymFormScaffold.discardTitle), findsOneWidget);
      expect(find.byType(StoreFormPage), findsOneWidget);
      final shell = tester.element(
        find.byType(ShellPage, skipOffstage: false),
      );
      expect(shell.routeState().uri.path, HomeRoutes.lojas);

      await tester.tap(find.text('Continuar editando'));
      await tester.pumpAndSettle();
      expect(find.text('Loja nova'), findsOneWidget);
    });

    shellTest('o resumo fecha um formulário sem alterações e um diálogo', (
      tester,
    ) async {
      final reminders = FakeReminderNotifications();
      addTearDown(reminders.close);
      await _pumpApp(tester, reminders: reminders);
      await _signIn(tester, 'gestor@kym.test');
      await tester.tap(find.text('Lojas'));
      await tester.pumpAndSettle();
      tester
          .element(find.byType(ShellPage))
          .pushNamed(HomeRoutes.novaLoja)
          .ignore();
      await tester.pumpAndSettle();
      showDialog<void>(
        context: tester.element(find.byType(StoreFormPage)),
        builder: (_) => const AlertDialog(content: Text('aberto')),
      ).ignore();
      await tester.pumpAndSettle();

      reminders.tap(const OverdueOrdersTarget(), userId: 'fake-gestor-id');
      await tester.pumpAndSettle();

      expect(find.text('aberto'), findsNothing);
      expect(find.byType(StoreFormPage), findsNothing);
      expect(_selectedTab(tester), 'Agenda');
    });
  });
}
