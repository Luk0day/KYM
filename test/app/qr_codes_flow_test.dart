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
import 'package:kym/modules/qr_codes/presenter/pages/qr_codes_page.dart';
import 'package:kym/modules/qr_codes/presenter/pages/store_qr_codes_page.dart';
import 'package:kym/shared/presenter/widgets/kym_back_link.dart';
import 'package:kym/shared/presenter/widgets/kym_qr_card.dart';

/// Fluxo real com o banco do seed em memória.
Future<void> _signIn(WidgetTester tester, String email) async {
  tester.view.physicalSize = const Size(390, 1600);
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
      ),
      child: const KymApp(),
    ),
  );
  await tester.pumpAndSettle();

  await tester.enterText(find.byType(TextFormField).at(0), email);
  await tester.enterText(find.byType(TextFormField).at(1), 'kym12345');
  await tester.tap(find.byType(FilledButton));
  await tester.pumpAndSettle();
}

Future<void> _closeApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(Duration.zero);
}

void _navigate(WidgetTester tester, String path) =>
    tester.element(find.byType(ShellPage)).navigate(path);

void main() {
  testWidgets('gestor escolhe a loja e vê os QR dela e dos equipamentos', (
    tester,
  ) async {
    await _signIn(tester, 'gestor@kym.test');

    await tester.tap(find.text('QR Codes'));
    await tester.pumpAndSettle();
    expect(find.byType(QrCodesPage), findsOneWidget);
    expect(find.text('Loja Centro'), findsOneWidget);

    await tester.tap(find.text('Loja Centro'));
    await tester.pumpAndSettle();

    expect(find.byType(StoreQrCodesPage), findsOneWidget);
    expect(find.text('Equipamentos (4)'), findsOneWidget);
    expect(find.byType(KymQrCard), findsNWidgets(5));
    expect(
      tester.widget<KymQrCard>(find.byType(KymQrCard).first).content,
      'kym:1:S:00000000-0000-4000-8000-0000000001a1',
    );
    // O equipamento mostra o número de série embaixo do nome.
    expect(find.text('SN-2026-0001'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(KymBackLink),
        matching: find.byType(InkWell),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(QrCodesPage), findsOneWidget);
    await _closeApp(tester);
  });

  for (final email in ['tecnico@kym.test', 'lojista@kym.test']) {
    testWidgets('$email não acessa os QR Codes de uma loja', (tester) async {
      await _signIn(tester, email);

      _navigate(tester, HomeRoutes.qrCodesLoja('qualquer'));
      await tester.pumpAndSettle();
      expect(find.byType(StoreQrCodesPage), findsNothing);

      _navigate(tester, HomeRoutes.qrCodes);
      await tester.pumpAndSettle();
      expect(find.byType(QrCodesPage), findsNothing);
      await _closeApp(tester);
    });
  }
}
