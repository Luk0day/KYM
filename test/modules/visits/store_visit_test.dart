import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/theme/app_theme.dart';
import 'package:kym/modules/auth/domain/entities/user_role.dart';
import 'package:kym/modules/visits/domain/usecases/visit_usecases.dart';
import 'package:kym/modules/visits/presenter/controllers/current_visit_controller.dart';
import 'package:kym/modules/visits/presenter/controllers/store_visit_controller.dart';
import 'package:kym/modules/visits/presenter/pages/store_visit_page.dart';
import 'package:kym/modules/visits/presenter/utils/visit_time.dart';
import 'package:kym/shared/presenter/widgets/kym_in_service_badge.dart';

import '../../support/equipment_fakes.dart';
import 'visit_fakes.dart';

Future<void> _expectAccessible(WidgetTester tester) async {
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
}

void main() {
  late FakeVisitRepository visits;
  late FixedVisitClock clock;
  late FakeStoreRepository stores;

  final t0 = DateTime(2026, 11, 28, 14, 2);

  setUp(() {
    visits = FakeVisitRepository();
    clock = FixedVisitClock(t0);
    stores = FakeStoreRepository([
      visitStore('1', 'Loja Centro'),
      visitStore('2', 'Loja Shopping'),
    ]);
  });

  tearDown(() => visits.close());

  StoreVisitController controller({
    UserRole role = UserRole.tecnico,
    StoreVisitEntry entry = StoreVisitEntry.qrCode,
  }) {
    final c = StoreVisitController(
      ResolveStoreVisit(stores, visits),
      CheckIn(visits, clock),
      CheckOut(visits, clock),
      technicianId: 'tec',
      role: role,
      entry: entry,
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<void> openAt(String storeId) =>
      CheckIn(visits, clock)(storeId: storeId, technicianId: 'tec', role: UserRole.tecnico);

  group('visitTime', () {
    test('mesmo dia mostra só a hora', () {
      expect(visitTime(t0, t0.add(const Duration(hours: 3))), '14:02');
    });

    test('outro dia mostra a data', () {
      expect(visitTime(t0, DateTime(2026, 11, 29, 8)), '28/11 às 14:02');
    });
  });

  group('StoreVisitController', () {
    test('sem visita aberta faz o check-in na hora', () async {
      final c = controller();

      await c.start('1');

      expect(c.status, StoreVisitStatus.checkedIn);
      expect(c.store!.name, 'Loja Centro');
      expect(c.visit!.checkedInAt, t0);
      expect(visits.visits, hasLength(1));
    });

    test('visita aberta nesta loja pergunta e só fecha ao confirmar', () async {
      await openAt('1');
      final c = controller();

      await c.start('1');
      expect(c.status, StoreVisitStatus.confirmCheckOut);
      expect(visits.visits.single.isOpen, isTrue);

      clock.value = t0.add(const Duration(hours: 1));
      await c.confirmCheckOut();

      expect(c.status, StoreVisitStatus.checkedOut);
      expect(c.visit!.checkedOutAt, clock.value);
      expect(visits.visits.single.isOpen, isFalse);
    });

    test('visita em outra loja avisa e troca ao confirmar', () async {
      await openAt('2');
      final c = controller();

      await c.start('1');
      expect(c.status, StoreVisitStatus.confirmSwitch);
      expect(c.openStoreName, 'Loja Shopping');

      await c.confirmSwitch();

      expect(c.status, StoreVisitStatus.checkedIn);
      expect(visits.visits.first.isOpen, isFalse);
      expect(visits.visits.last.storeId, '1');
    });

    test('confirmar fora da hora não faz nada', () async {
      final c = controller();
      await c.confirmCheckOut();
      await c.confirmSwitch();

      expect(c.status, StoreVisitStatus.loading);
      expect(visits.visits, isEmpty);
    });

    test('loja inexistente vira notFound', () async {
      final c = controller();

      await c.start('nada');

      expect(c.status, StoreVisitStatus.notFound);
    });

    test('lojista vira erro, sem gravar', () async {
      final c = controller(role: UserRole.lojista);

      await c.start('1');

      expect(c.status, StoreVisitStatus.error);
      expect(visits.visits, isEmpty);
    });

    test('falha ao gravar vira erro e tentar de novo grava', () async {
      visits.writeError = StateError('disco');
      final c = controller();

      await c.start('1');
      expect(c.status, StoreVisitStatus.error);

      visits.writeError = null;
      c.retry();
      await pumpEventQueue();
      expect(c.status, StoreVisitStatus.checkedIn);
    });

    test('falha no check-out vira erro', () async {
      await openAt('1');
      final c = controller();
      await c.start('1');
      visits.writeError = StateError('disco');

      await c.confirmCheckOut();

      expect(c.status, StoreVisitStatus.error);
    });

    group('pelo botão de check-out', () {
      test('visita aberta nesta loja pergunta e encerra', () async {
        await openAt('1');
        final c = controller(entry: StoreVisitEntry.checkOut);

        await c.start('1');
        expect(c.status, StoreVisitStatus.confirmCheckOut);

        await c.confirmCheckOut();
        expect(c.status, StoreVisitStatus.checkedOut);
      });

      test('sem visita aberta nunca faz check-in, nem tentando de novo',
          () async {
        final c = controller(entry: StoreVisitEntry.checkOut);

        await c.start('1');
        expect(c.status, StoreVisitStatus.noOpenVisit);

        c.retry();
        await pumpEventQueue();
        expect(c.status, StoreVisitStatus.noOpenVisit);
        expect(visits.visits, isEmpty);
      });

      test('visita aberta em outra loja não oferece a troca', () async {
        await openAt('2');
        final c = controller(entry: StoreVisitEntry.checkOut);

        await c.start('1');
        await c.confirmSwitch();

        expect(c.status, StoreVisitStatus.noOpenVisit);
        expect(visits.visits.single.storeId, '2');
        expect(visits.visits.single.isOpen, isTrue);
      });

      test('duas telas empilhadas: a segunda não faz check-in', () async {
        await openAt('1');
        final below = controller(entry: StoreVisitEntry.checkOut);
        final top = controller(entry: StoreVisitEntry.checkOut);
        await below.start('1');
        await top.start('1');

        await top.confirmCheckOut();
        await below.confirmCheckOut();

        expect(top.status, StoreVisitStatus.checkedOut);
        expect(below.status, StoreVisitStatus.noOpenVisit);
        expect(visits.visits, hasLength(1));
      });
    });

    test('QR que virou check-out não faz check-in ao tentar de novo', () async {
      await openAt('1');
      final c = controller();
      await c.start('1');
      visits.writeError = StateError('disco');
      await c.confirmCheckOut();
      expect(c.status, StoreVisitStatus.error);

      // Encerrada por outra tela antes do "Tentar novamente".
      visits.writeError = null;
      await CheckOut(visits, clock)(
        storeId: '1',
        technicianId: 'tec',
        role: UserRole.tecnico,
      );
      c.retry();
      await pumpEventQueue();

      expect(c.status, StoreVisitStatus.noOpenVisit);
      expect(visits.visits, hasLength(1));
    });

    test('dispose durante o check-in não notifica', () async {
      final c = StoreVisitController(
        ResolveStoreVisit(stores, visits),
        CheckIn(visits, clock),
        CheckOut(visits, clock),
        technicianId: 'tec',
        role: UserRole.tecnico,
        entry: StoreVisitEntry.qrCode,
      );
      final pending = c.start('1');
      c.dispose();

      await expectLater(pending, completes);
    });
  });

  group('CurrentVisitController', () {
    test('acompanha a visita aberta da loja', () async {
      final c = CurrentVisitController(
        WatchCurrentVisit(visits),
        technicianId: 'tec',
      );
      addTearDown(c.dispose);
      await pumpEventQueue();
      expect(c.openAt('1'), isNull);

      await openAt('1');
      await pumpEventQueue();

      expect(c.openAt('1')!.checkedInAt, t0);
      expect(c.openAt('2'), isNull);
      expect(c.visit, isNotNull);
    });

    test('sem técnico não observa nada', () {
      final c = CurrentVisitController(
        WatchCurrentVisit(visits),
        technicianId: null,
      );
      addTearDown(c.dispose);

      expect(c.visit, isNull);
    });
  });

  group('StoreVisitPage', () {
    Future<({List<String> events})> pump(
      WidgetTester tester,
      StoreVisitController c, {
      String storeId = '1',
      double textScale = 1,
    }) async {
      final events = <String>[];
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: MaterialApp(
            theme: AppTheme.light,
            home: StoreVisitPage(
              key: UniqueKey(),
              storeId: storeId,
              controller: c,
              clock: clock,
              onDone: () => events.add('done'),
              onOpenStore: () => events.add('store'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return (events: events);
    }

    testWidgets('check-in mostra a loja e o horário', (tester) async {
      final result = await pump(tester, controller());

      expect(find.text('Check-in na Loja Centro às 14:02'), findsOneWidget);

      await tester.tap(find.text('Ver detalhes da loja'));
      await tester.tap(find.text('Concluir'));
      expect(result.events, ['store', 'done']);
    });

    testWidgets('pergunta antes de encerrar e mostra o check-out', (
      tester,
    ) async {
      await tester.runAsync(() => openAt('1'));
      clock.value = DateTime(2026, 11, 28, 15, 30);
      await pump(tester, controller());

      expect(find.text('Encerrar a visita?'), findsOneWidget);
      expect(find.textContaining('desde 14:02'), findsOneWidget);

      await tester.tap(find.text('Encerrar visita'));
      await tester.pumpAndSettle();

      expect(find.text('Check-out na Loja Centro às 15:30'), findsOneWidget);
    });

    testWidgets('continuar em atendimento não encerra', (tester) async {
      await tester.runAsync(() => openAt('1'));
      final result = await pump(tester, controller());

      await tester.tap(find.text('Continuar em atendimento'));

      expect(result.events, ['done']);
      expect(visits.visits.single.isOpen, isTrue);
    });

    testWidgets('visita em outra loja avisa e oferece encerrar', (tester) async {
      await tester.runAsync(() => openAt('2'));
      await pump(tester, controller());

      expect(
        find.text('Você está em atendimento na Loja Shopping'),
        findsOneWidget,
      );

      await tester.tap(find.text('Encerrar e fazer check-in'));
      await tester.pumpAndSettle();

      expect(find.text('Check-in na Loja Centro às 14:02'), findsOneWidget);
    });

    testWidgets('check-out sem visita aberta avisa e só fecha', (tester) async {
      final handle = tester.ensureSemantics();
      final result = await pump(
        tester,
        controller(entry: StoreVisitEntry.checkOut),
      );

      expect(find.text(visitNoOpenMessage), findsOneWidget);
      expect(find.text('Tentar novamente'), findsNothing);
      await _expectAccessible(tester);
      handle.dispose();

      await tester.tap(find.text('Fechar'));
      expect(result.events, ['done']);
      expect(visits.visits, isEmpty);
    });

    testWidgets('loja inexistente e erro', (tester) async {
      await pump(tester, controller(), storeId: 'nada');
      expect(find.text(visitStoreNotFoundMessage), findsOneWidget);

      visits.writeError = StateError('disco');
      await pump(tester, controller());
      expect(find.text(visitErrorMessage), findsOneWidget);

      visits.writeError = null;
      await tester.tap(find.text('Tentar novamente'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Check-in na Loja Centro'), findsOneWidget);
    });

    testWidgets('fechar chama onDone', (tester) async {
      final result = await pump(tester, controller());

      await tester.tap(find.byTooltip('Fechar'));

      expect(result.events, ['done']);
    });

    testWidgets('atende às guidelines e cabe a 200% em tela pequena', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.runAsync(() => openAt('2'));
      await pump(tester, controller());
      await _expectAccessible(tester);
      handle.dispose();

      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pump(tester, controller(), textScale: 2);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('KymInServiceBadge mostra o horário em texto', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(body: KymInServiceBadge(since: '14:02')),
      ),
    );

    expect(find.text('Em atendimento desde 14:02'), findsOneWidget);
  });
}
