import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/app.dart';
import 'package:kym/app/app_module.dart';
import 'package:kym/app/database/app_database.dart';
import 'package:kym/app/database/seed/fake_data_seeder.dart';
import 'package:kym/modules/auth/infra/datasources/fake_auth_datasource.dart';
import 'package:kym/modules/equipment/presenter/pages/equipment_detail_page.dart';
import 'package:kym/modules/scanner/domain/entities/qr_resolution.dart';
import 'package:kym/modules/scanner/presenter/pages/scanner_page.dart';
import 'package:kym/modules/scanner/presenter/utils/qr_rejection_message.dart';
import 'package:kym/modules/stores/presenter/pages/store_detail_page.dart';
import 'package:kym/modules/visits/presenter/pages/store_visit_page.dart';
import 'package:kym/shared/presenter/widgets/kym_back_link.dart';

/// Tokens do [FakeDataSeeder]: Loja Shopping (sem mapa, que não roda em teste)
/// e o ar-condicionado da Loja Centro.
const _storeQr = 'kym:1:S:00000000-0000-4000-8000-0000000001a3';
const _equipmentQr = 'kym:1:E:00000000-0000-4000-8000-0000000001e1';

late void Function(String) _detect;

/// Fluxo real: login, botão de QR, leitura simulada, banco local do seed.
Future<void> _openScanner(WidgetTester tester, String email) async {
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

  await tester.tap(find.byTooltip('Escanear QR Code'));
  await tester.pumpAndSettle();
  expect(find.byType(ScannerPage), findsOneWidget);
}

/// A busca no Drift roda fora do relógio falso do teste.
Future<void> _read(WidgetTester tester, String code) async {
  await tester.runAsync(() async {
    _detect(code);
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });
  await tester.pumpAndSettle();
}

Future<void> _closeApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(Duration.zero);
}

void main() {
  testWidgets('lojista lê o QR do equipamento e volta para a aba anterior', (
    tester,
  ) async {
    await _openScanner(tester, 'lojista@kym.test');

    await _read(tester, _equipmentQr);

    expect(find.byType(ScannerPage), findsNothing);
    expect(find.byType(EquipmentDetailPage), findsOneWidget);
    expect(find.text('Ar-condicionado Salão'), findsWidgets);

    await tester.tap(find.byType(KymBackLink));
    await tester.pumpAndSettle();

    expect(find.byType(EquipmentDetailPage), findsNothing);
    expect(find.byType(ScannerPage), findsNothing);
    expect(find.text('Buscar loja'), findsOneWidget);
    await _closeApp(tester);
  });

  testWidgets('técnico lê o QR da loja e cai no check-in (B33)', (
    tester,
  ) async {
    await _openScanner(tester, 'tecnico@kym.test');

    await _read(tester, _storeQr);

    expect(find.byType(ScannerPage), findsNothing);
    expect(find.byType(StoreVisitPage), findsOneWidget);
    expect(find.textContaining('Check-in na Loja Shopping'), findsOneWidget);
    await _closeApp(tester);
  });

  testWidgets('lojista não lê o QR da loja', (tester) async {
    await _openScanner(tester, 'lojista@kym.test');

    await _read(tester, _storeQr);

    expect(find.byType(ScannerPage), findsOneWidget);
    expect(find.byType(StoreDetailPage), findsNothing);
    expect(find.byType(StoreVisitPage), findsNothing);
    expect(
      find.text(qrRejectionMessage(QrRejection.storeQrNotAllowed)),
      findsOneWidget,
    );
    await _closeApp(tester);
  });

  testWidgets('QR de outro sistema mostra aviso e mantém o leitor', (
    tester,
  ) async {
    await _openScanner(tester, 'tecnico@kym.test');

    await _read(tester, 'https://exemplo.com');

    expect(find.byType(ScannerPage), findsOneWidget);
    expect(find.text('Este QR Code não é do KYM.'), findsOneWidget);
    await _closeApp(tester);
  });

  testWidgets('QR válido fora do banco local sugere sincronizar', (
    tester,
  ) async {
    await _openScanner(tester, 'lojista@kym.test');

    await _read(tester, 'kym:1:E:99999999-9999-4999-8999-999999999999');

    expect(find.byType(ScannerPage), findsOneWidget);
    expect(find.textContaining('Não encontrado ou sem acesso'), findsOneWidget);
    await _closeApp(tester);
  });
}
