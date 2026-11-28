import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/theme/app_theme.dart';
import 'package:kym/modules/qr_codes/domain/usecases/watch_qr_stores.dart';
import 'package:kym/modules/qr_codes/domain/usecases/watch_store_qr_sheet.dart';
import 'package:kym/modules/qr_codes/presenter/controllers/qr_stores_controller.dart';
import 'package:kym/modules/qr_codes/presenter/controllers/store_qr_codes_controller.dart';
import 'package:kym/modules/qr_codes/presenter/pages/qr_codes_page.dart';
import 'package:kym/modules/qr_codes/presenter/pages/store_qr_codes_page.dart';
import 'package:kym/modules/stores/domain/entities/store.dart';
import 'package:kym/shared/domain/qr_payload.dart';
import 'package:kym/shared/presenter/widgets/kym_qr_card.dart';
import 'package:mocktail/mocktail.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../support/equipment_fakes.dart';
import 'qr_codes_fixtures.dart';

class _MockWatchStores extends Mock implements WatchQrStores {}

class _MockWatchSheet extends Mock implements WatchStoreQrSheet {}

Future<void> _expectAccessible(WidgetTester tester) async {
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
}

Widget _app(Widget home, {double textScale = 1}) => MediaQuery(
  data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
  child: MaterialApp(theme: AppTheme.light, home: home),
);

void _setSize(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  group('QrCodesPage', () {
    late List<Store> selected;

    QrStoresController controllerFor(List<Store> stores) {
      final controller = QrStoresController(
        WatchQrStores(FakeStoreRepository(stores)),
        const FilterQrStores(),
      );
      addTearDown(controller.dispose);
      return controller;
    }

    Future<void> pump(
      WidgetTester tester,
      QrStoresController controller, {
      double textScale = 1,
    }) async {
      selected = [];
      await tester.pumpWidget(
        _app(
          QrCodesPage(
            key: UniqueKey(),
            controller: controller,
            onStoreSelected: selected.add,
          ),
          textScale: textScale,
        ),
      );
      await tester.pumpAndSettle();
    }

    final stores = [
      store(),
      store(
        id: 's2',
        name: 'Loja Shopping',
        code: 'LJ-003',
        city: 'Olinda',
        active: false,
      ),
    ];

    testWidgets('lista as lojas e marca a desativada', (tester) async {
      await pump(tester, controllerFor(stores));

      expect(find.text('QR Codes'), findsOneWidget);
      expect(find.text('Loja Centro'), findsOneWidget);
      expect(find.text('LJ-001 · Recife'), findsOneWidget);
      expect(find.text('INATIVA'), findsOneWidget);
    });

    testWidgets('busca filtra e tocar na loja a escolhe', (tester) async {
      await pump(tester, controllerFor(stores));

      await tester.enterText(find.byType(TextFormField), 'olinda');
      await tester.pumpAndSettle();

      expect(find.text('Loja Centro'), findsNothing);
      await tester.tap(find.text('Loja Shopping'));
      expect(selected.single.id, 's2');
    });

    testWidgets('busca sem resultado e banco vazio', (tester) async {
      await pump(tester, controllerFor(stores));
      await tester.enterText(find.byType(TextFormField), 'zzz');
      await tester.pumpAndSettle();
      expect(find.text('Nenhuma loja encontrada'), findsOneWidget);

      await pump(tester, controllerFor(const []));
      expect(find.text('Nenhuma loja cadastrada'), findsOneWidget);
    });

    testWidgets('erro mostra aviso e tentar de novo', (tester) async {
      final watch = _MockWatchStores();
      when(
        () => watch(),
      ).thenAnswer((_) => Stream<List<Store>>.error(StateError('banco')));
      final controller = QrStoresController(watch, const FilterQrStores());
      addTearDown(controller.dispose);

      await pump(tester, controller);
      expect(find.text(qrStoresLoadErrorMessage), findsOneWidget);

      when(() => watch()).thenAnswer((_) => Stream.value([store()]));
      await tester.tap(find.text('Tentar novamente'));
      await tester.pumpAndSettle();

      expect(find.text('Loja Centro'), findsOneWidget);
    });

    testWidgets('atende às guidelines e cabe com fonte a 200%', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pump(tester, controllerFor(stores));
      await _expectAccessible(tester);
      handle.dispose();

      _setSize(tester, const Size(320, 568));
      await pump(tester, controllerFor(stores), textScale: 2);
      expect(tester.takeException(), isNull);
    });
  });

  group('StoreQrCodesPage', () {
    StoreQrCodesController controllerWith({
      int equipmentCount = 3,
      bool active = true,
    }) {
      final watch = _MockWatchSheet();
      when(() => watch(any())).thenAnswer(
        (_) => Stream.value(
          sheet(equipmentCount: equipmentCount, active: active),
        ),
      );
      final controller = StoreQrCodesController(watch);
      addTearDown(controller.dispose);
      return controller;
    }

    Future<int> pump(
      WidgetTester tester,
      StoreQrCodesController controller, {
      double textScale = 1,
    }) async {
      var back = 0;
      await tester.pumpWidget(
        _app(
          StoreQrCodesPage(
            key: UniqueKey(),
            storeId: 's1',
            controller: controller,
            onBack: () => back++,
          ),
          textScale: textScale,
        ),
      );
      await tester.pumpAndSettle();
      return back;
    }

    testWidgets('QR da loja e de cada equipamento, com nome e código', (
      tester,
    ) async {
      _setSize(tester, const Size(390, 2000));
      await pump(tester, controllerWith());

      expect(find.text('Equipamentos (3)'), findsOneWidget);
      expect(find.byType(KymQrCard), findsNWidgets(4));
      expect(find.text('LJ-001'), findsOneWidget);
      expect(find.text('SN-123'), findsNWidgets(3));

      final cards = tester.widgetList<KymQrCard>(find.byType(KymQrCard));
      expect(cards.first.type, QrTargetType.store);
      for (final card in cards) {
        expect(QrPayload.parse(card.content), isA<QrValid>());
      }
    });

    testWidgets('QR usa correção de erro Q e rótulo de acessibilidade', (
      tester,
    ) async {
      _setSize(tester, const Size(390, 2000));
      await pump(tester, controllerWith(equipmentCount: 1));

      final images = tester.widgetList<QrImageView>(find.byType(QrImageView));
      expect(images.map((i) => i.errorCorrectionLevel).toSet(), {
        QrErrorCorrectLevel.Q,
      });
      expect(images.map((i) => i.semanticsLabel), [
        'QR Code da loja Loja Centro',
        'QR Code do equipamento Equipamento 1',
      ]);
    });

    testWidgets('loja sem equipamentos e loja desativada', (tester) async {
      await pump(tester, controllerWith(equipmentCount: 0, active: false));

      expect(
        find.text('Esta loja ainda não tem equipamentos cadastrados.'),
        findsOneWidget,
      );
      expect(find.text('INATIVA'), findsOneWidget);
    });

    testWidgets('tocar no QR amplia e Fechar volta', (tester) async {
      await pump(tester, controllerWith(equipmentCount: 0));

      await tester.tap(find.byType(KymQrCard));
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsOneWidget);
      await tester.tap(find.text('Fechar'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
    });

    testWidgets('loja inexistente, erro e voltar', (tester) async {
      final watch = _MockWatchSheet();
      when(() => watch(any())).thenAnswer((_) => Stream.value(null));
      final notFound = StoreQrCodesController(watch);
      addTearDown(notFound.dispose);
      await pump(tester, notFound);
      expect(find.text(storeQrNotFoundMessage), findsOneWidget);

      when(
        () => watch(any()),
      ).thenAnswer((_) => Stream.error(StateError('banco')));
      final failing = StoreQrCodesController(watch);
      addTearDown(failing.dispose);
      await pump(tester, failing);
      expect(find.text(storeQrLoadErrorMessage), findsOneWidget);
    });

    testWidgets('link de voltar chama onBack', (tester) async {
      var back = 0;
      await tester.pumpWidget(
        _app(
          StoreQrCodesPage(
            storeId: 's1',
            controller: controllerWith(),
            onBack: () => back++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsLabel('Voltar para QR Codes'));
      expect(back, 1);
    });

    testWidgets('atende às guidelines', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester, controllerWith(equipmentCount: 2));

      await _expectAccessible(tester);
      handle.dispose();
    });

    testWidgets('paisagem, tela pequena e fonte a 200% não quebram', (
      tester,
    ) async {
      _setSize(tester, const Size(844, 390));
      await pump(tester, controllerWith());
      expect(tester.takeException(), isNull);

      _setSize(tester, const Size(320, 568));
      await pump(tester, controllerWith(), textScale: 2);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byType(KymQrCard).first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
