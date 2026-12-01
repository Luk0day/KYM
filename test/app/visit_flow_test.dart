import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/app.dart';
import 'package:kym/app/app_module.dart';
import 'package:kym/app/database/app_database.dart';
import 'package:kym/app/database/seed/fake_data_seeder.dart';
import 'package:kym/modules/auth/infra/datasources/fake_auth_datasource.dart';
import 'package:kym/modules/home/home_routes.dart';
import 'package:kym/modules/home/presenter/pages/shell_page.dart';
import 'package:kym/modules/scanner/scanner_routes.dart';
import 'package:kym/modules/stores/presenter/pages/store_detail_page.dart';
import 'package:kym/modules/visits/domain/services/visit_clock.dart';
import 'package:kym/modules/visits/presenter/pages/store_visit_page.dart';

/// Loja Shopping do seed (sem mapa, que não roda em teste).
const _shopping = '00000000-0000-4000-8000-0000000000a3';
const _boaViagem = '00000000-0000-4000-8000-0000000000a2';
const _shoppingQr = 'kym:1:S:00000000-0000-4000-8000-0000000001a3';
const _boaViagemQr = 'kym:1:S:00000000-0000-4000-8000-0000000001a2';

class _Clock extends VisitClock {
  DateTime value = DateTime(2026, 11, 28, 14, 2);

  @override
  DateTime now() => value;
}

late void Function(String) _detect;

Future<AppDatabase> _signIn(
  WidgetTester tester,
  String email,
  _Clock clock,
) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  await tester.runAsync(() => FakeDataSeeder(db).seedIfEmpty());

  await tester.pumpWidget(
    ModularApp(
      module: AppModule(
        authDataSourceFactory: () => FakeAuthDataSource(latency: Duration.zero),
        databaseFactory: () => db,
        visitClock: clock,
        scannerCameraBuilder:
            (
              context, {
              required active,
              required onDetect,
              required onOpenSettings,
            }) {
              _detect = onDetect;
              return const SizedBox.expand();
            },
      ),
      child: const KymApp(),
    ),
  );
  await tester.pumpAndSettle();

  await tester.enterText(find.byType(TextFormField).at(0), email);
  await tester.enterText(find.byType(TextFormField).at(1), 'kym12345');
  await tester.tap(find.byType(FilledButton));
  await tester.pumpAndSettle();
  return db;
}

/// O Drift roda fora do relógio falso do teste.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
  }
}

Future<void> _scan(WidgetTester tester, String code) async {
  await tester.tap(find.byTooltip('Escanear QR Code'));
  await tester.pumpAndSettle();
  _detect(code);
  await _settle(tester);
}

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text));
  await tester.tap(find.text(text));
  await _settle(tester);
}

Future<void> _closeApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(Duration.zero);
}

Future<List<OutboxEntry>> _outbox(WidgetTester tester, AppDatabase db) async =>
    (await tester.runAsync(() => db.outboxDao.listPending()))!
        .where((e) => e.entity == OutboxEntity.visit)
        .toList();

void main() {
  testWidgets('técnico faz check-in pelo QR e check-out pelos detalhes', (
    tester,
  ) async {
    final clock = _Clock();
    final db = await _signIn(tester, 'tecnico@kym.test', clock);

    await _scan(tester, _shoppingQr);
    expect(find.text('Check-in na Loja Shopping às 14:02'), findsOneWidget);

    await _tap(tester, 'Ver detalhes da loja');
    expect(find.byType(StoreDetailPage), findsOneWidget);
    expect(find.text('Em atendimento desde 14:02'), findsOneWidget);

    clock.value = DateTime(2026, 11, 28, 15, 30);
    await _tap(tester, checkOutLabel);
    expect(find.text('Encerrar a visita?'), findsOneWidget);

    await _tap(tester, 'Encerrar visita');
    expect(find.text('Check-out na Loja Shopping às 15:30'), findsOneWidget);

    await _tap(tester, 'Concluir');
    expect(find.byType(StoreDetailPage), findsOneWidget);
    expect(find.text('Em atendimento desde 14:02'), findsNothing);
    expect(find.text(checkInLabel), findsOneWidget);

    final entries = await _outbox(tester, db);
    expect(entries.map((e) => e.operation), [
      OutboxOperation.insert,
      OutboxOperation.update,
    ]);
    expect(entries.first.userId, FakeDataSeeder.tecnicoId);
    expect(jsonDecode(entries.first.payload)['store_id'], _shopping);
    await _closeApp(tester);
  });

  testWidgets('QR de outra loja com visita aberta avisa e troca', (
    tester,
  ) async {
    final clock = _Clock();
    final db = await _signIn(tester, 'tecnico@kym.test', clock);
    await _scan(tester, _shoppingQr);
    await _tap(tester, 'Concluir');

    await _scan(tester, _boaViagemQr);
    expect(
      find.text('Você está em atendimento na Loja Shopping'),
      findsOneWidget,
    );

    await _tap(tester, 'Encerrar e fazer check-in');
    expect(find.text('Check-in na Loja Boa Viagem às 14:02'), findsOneWidget);
    expect((await _outbox(tester, db)), hasLength(3));
    await _closeApp(tester);
  });

  testWidgets('check-in começado nos detalhes volta para eles, sem duplicar', (
    tester,
  ) async {
    await _signIn(tester, 'tecnico@kym.test', _Clock());
    tester
        .element(find.byType(ShellPage))
        .pushNamed(HomeRoutes.loja(_shopping));
    await _settle(tester);

    await _tap(tester, checkInLabel);
    _detect(_shoppingQr);
    await _settle(tester);
    expect(find.text('Check-in na Loja Shopping às 14:02'), findsOneWidget);

    await _tap(tester, 'Ver detalhes da loja');
    expect(find.byType(StoreVisitPage), findsNothing);
    expect(
      find.byType(StoreDetailPage, skipOffstage: false),
      findsOneWidget,
    );

    tester.element(find.byType(StoreDetailPage)).pop();
    await _settle(tester);
    expect(find.byType(StoreDetailPage), findsNothing);
    expect(find.byType(ShellPage), findsOneWidget);
    await _closeApp(tester);
  });

  testWidgets('QR de outra loja lido nos detalhes abre a loja lida', (
    tester,
  ) async {
    final db = await _signIn(tester, 'tecnico@kym.test', _Clock());
    // Parte da Boa Viagem (sem coordenadas, para não abrir o mapa); o QR lido
    // é o da Shopping.
    await tester.runAsync(
      () => (db.update(db.stores)..where((s) => s.id.equals(_boaViagem))).write(
        const StoresCompanion(latitude: Value(null), longitude: Value(null)),
      ),
    );
    tester
        .element(find.byType(ShellPage))
        .pushNamed(HomeRoutes.loja(_boaViagem));
    await _settle(tester);
    tester.element(find.byType(StoreDetailPage)).pushNamed(ScannerRoutes.root);
    await _settle(tester);
    _detect(_shoppingQr);
    await _settle(tester);

    await _tap(tester, 'Ver detalhes da loja');

    final pages = tester.widgetList<StoreDetailPage>(
      find.byType(StoreDetailPage, skipOffstage: false),
    );
    expect(pages.map((p) => p.storeId), [_boaViagem, _shopping]);
    await _closeApp(tester);
  });

  testWidgets('a rota de check-out sem visita aberta não faz check-in', (
    tester,
  ) async {
    final db = await _signIn(tester, 'tecnico@kym.test', _Clock());
    tester
        .element(find.byType(ShellPage))
        .pushNamed(HomeRoutes.visitaCheckOut(_shopping));
    await _settle(tester);

    expect(find.text(visitNoOpenMessage), findsOneWidget);
    expect(await _outbox(tester, db), isEmpty);
    await _closeApp(tester);
  });

  testWidgets('lojista não abre as rotas de visita', (tester) async {
    await _signIn(tester, 'lojista@kym.test', _Clock());

    for (final route in [
      HomeRoutes.visitaCheckIn(_shopping),
      HomeRoutes.visitaCheckOut(_shopping),
    ]) {
      tester.element(find.byType(ShellPage)).navigate(route);
      await tester.pumpAndSettle();

      expect(find.byType(StoreVisitPage), findsNothing, reason: route);
    }
    await _closeApp(tester);
  });
}
