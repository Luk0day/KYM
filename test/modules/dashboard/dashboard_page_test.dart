import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/theme/app_theme.dart';
import 'package:kym/modules/agenda/domain/entities/agenda_filter.dart';
import 'package:kym/modules/agenda/domain/usecases/build_agenda.dart';
import 'package:kym/modules/agenda/domain/usecases/watch_agenda.dart';
import 'package:kym/modules/auth/domain/entities/authenticated_user.dart';
import 'package:kym/modules/auth/domain/entities/user_role.dart';
import 'package:kym/modules/dashboard/domain/usecases/build_dashboard.dart';
import 'package:kym/modules/dashboard/domain/usecases/build_done_by_week.dart';
import 'package:kym/modules/dashboard/presenter/controllers/dashboard_controller.dart';
import 'package:kym/modules/dashboard/presenter/pages/dashboard_page.dart';
import 'package:kym/modules/dashboard/presenter/widgets/dashboard_charts.dart';
import 'package:kym/modules/dashboard/presenter/widgets/dashboard_visit_card.dart';
import 'package:kym/modules/orders/domain/entities/agenda_item.dart';
import 'package:kym/modules/orders/domain/entities/maintenance_order.dart';
import 'package:kym/modules/orders/domain/repositories/order_repository.dart';
import 'package:mocktail/mocktail.dart';

class _MockOrderRepository extends Mock implements OrderRepository {}

final _now = DateTime(2026, 11, 15, 10);

const _tecnico = AuthenticatedUser(
  id: 'tec',
  email: 'lucas@kym.test',
  displayName: 'Lucas Gomes',
  role: UserRole.tecnico,
);

AgendaItem _item(
  String name,
  DateTime? date, {
  String store = 'Loja Centro',
  OrderType type = OrderType.preventiva,
  OrderStatus status = OrderStatus.agendada,
}) => AgendaItem(
  equipmentName: name,
  storeName: store,
  order: MaintenanceOrder(
    id: name,
    equipmentId: 'eq-$name',
    storeId: 'loja',
    type: type,
    status: status,
    scheduledFor: date,
    assignedTo: 'tec',
    createdAt: _now,
    updatedAt: _now,
  ),
);

const _gestor = AuthenticatedUser(
  id: 'ges',
  email: 'ana@kym.test',
  displayName: 'Ana Souza',
  role: UserRole.gestor,
);

final _orders = [
  _item('Ar-condicionado Split', DateTime(2026, 11, 15, 14)),
  _item(
    'Freezer vertical 03',
    DateTime(2026, 11, 15, 16, 30),
    store: 'Loja Shopping',
    type: OrderType.corretiva,
  ),
  _item('Câmara fria', DateTime(2026, 11, 16, 9), store: 'Loja Norte'),
  _item('Iluminação de vitrine', DateTime(2026, 11, 19, 10, 30)),
  _item('Esteira', DateTime(2026, 11, 13, 9)),
  _item('Gerador', DateTime(2026, 11, 3), status: OrderStatus.concluida),
];

void main() {
  late _MockOrderRepository repository;
  late StreamController<List<AgendaItem>> items;
  late List<AgendaFilter> opened;

  setUp(() {
    repository = _MockOrderRepository();
    items = StreamController<List<AgendaItem>>.broadcast();
    opened = [];
    when(() => repository.watchAgenda(assignedTo: any(named: 'assignedTo')))
        .thenAnswer((_) => items.stream);
  });

  tearDown(() => items.close());

  Future<void> pumpPage(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    Widget? syncIndicator,
    AuthenticatedUser user = _tecnico,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final controller = DashboardController(
      WatchAgenda(repository),
      BuildDashboard(BuildAgenda()),
      BuildDoneByWeek(),
      user,
      clock: () => _now,
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: DashboardPage(
          controller: controller,
          onOpenAgenda: opened.add,
          syncIndicator: syncIndicator,
        ),
      ),
    );
  }

  Future<void> emit(WidgetTester tester, List<AgendaItem> value) async {
    items.add(value);
    await tester.pumpAndSettle();
  }

  testWidgets('carregando mostra a saudação e o indicador', (tester) async {
    await pumpPage(tester);

    expect(find.text('Olá, Lucas'), findsOneWidget);
    expect(find.text('Técnico'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('mostra contadores e próximas visitas como no Figma', (
    tester,
  ) async {
    await pumpPage(tester);
    await emit(tester, _orders);

    expect(find.text('Técnico · 2 visitas hoje'), findsOneWidget);
    expect(find.text('PENDENTES'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    expect(find.text('ATRASADAS'), findsOneWidget);
    expect(find.text('CONCLUÍDAS'), findsOneWidget);
    expect(find.text('1'), findsNWidgets(2));
    expect(find.text('Próximas visitas'), findsOneWidget);
    expect(find.byType(DashboardVisitCard), findsNWidgets(4));
    expect(find.text('Loja Centro · Hoje, 14:00'), findsOneWidget);
    expect(find.text('Loja Shopping · Hoje, 16:30'), findsOneWidget);
    expect(find.text('Loja Norte · Amanhã, 09:00'), findsOneWidget);
    expect(find.text('Loja Centro · Qui, 10:30'), findsOneWidget);
    expect(find.text('CORRETIVA'), findsOneWidget);
    expect(find.text('PREVENTIVA'), findsNWidgets(3));
    expect(find.text('Esteira'), findsNothing);
  });

  testWidgets('tocar num contador abre a agenda com o filtro dele', (
    tester,
  ) async {
    await pumpPage(tester);
    await emit(tester, _orders);

    await tester.tap(find.text('ATRASADAS'));
    await tester.tap(find.text('PENDENTES'));

    expect(opened.map((f) => f.situation), [
      AgendaSituationFilter.atrasadas,
      AgendaSituationFilter.pendentes,
    ]);
    expect(opened.last.end, DateTime(2026, 11, 19));
  });

  testWidgets('contadores mudam sem recarregar quando a ordem é concluída', (
    tester,
  ) async {
    await pumpPage(tester);
    await emit(tester, [_item('Câmara fria', DateTime(2026, 11, 15, 9))]);

    expect(
      find.bySemanticsLabel('1 pendente. Abrir na agenda'),
      findsOneWidget,
    );

    await emit(tester, [
      _item(
        'Câmara fria',
        DateTime(2026, 11, 15, 9),
        status: OrderStatus.concluida,
      ),
    ]);

    expect(
      find.bySemanticsLabel('0 pendentes. Abrir na agenda'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel('1 concluída no mês. Abrir na agenda'),
      findsOneWidget,
    );
  });

  testWidgets('sem visitas mostra o estado vazio', (tester) async {
    await pumpPage(tester);
    await emit(tester, const []);

    expect(find.text('Técnico · 0 visitas hoje'), findsOneWidget);
    expect(find.text('Nenhuma visita agendada.'), findsOneWidget);
    expect(find.byType(DashboardVisitCard), findsNothing);
  });

  testWidgets('erro mostra a mensagem e tenta de novo', (tester) async {
    await pumpPage(tester);
    items.addError(Exception('banco indisponível'));
    await tester.pumpAndSettle();

    expect(find.text('Não foi possível carregar o painel.'), findsOneWidget);

    await tester.tap(find.text('Tentar novamente'));
    await tester.pump();
    await emit(tester, _orders);

    expect(find.text('Não foi possível carregar o painel.'), findsNothing);
    expect(find.byType(DashboardVisitCard), findsNWidgets(4));
    verify(() => repository.watchAgenda(assignedTo: 'tec')).called(2);
  });

  testWidgets('mostra o selo de sincronização no canto quando houver', (
    tester,
  ) async {
    await pumpPage(tester, syncIndicator: const Text('Sincronizado'));

    expect(find.text('Sincronizado'), findsOneWidget);
  });

  testWidgets('celular pequeno com fonte em 200% não quebra', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await pumpPage(tester, size: const Size(320, 640));
    await emit(tester, _orders);

    expect(tester.takeException(), isNull);
    expect(find.text('PENDENTES'), findsOneWidget);
  });

  testWidgets('com fonte em 200% o chip desce e o nome usa o cartão todo', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await pumpPage(tester, size: const Size(320, 640));
    await emit(tester, _orders);
    final title = find.text('Freezer vertical 03');
    await tester.scrollUntilVisible(
      title,
      200,
      scrollable: find.byType(Scrollable).first,
    );

    final card = tester.getRect(
      find.ancestor(of: title, matching: find.byType(DashboardVisitCard)),
    );
    final chip = tester.getRect(find.text('CORRETIVA'));

    expect(tester.getRect(title).left, lessThan(card.left + 20));
    expect(chip.bottom, lessThanOrEqualTo(tester.getRect(title).top));
  });

  testWidgets('com fonte normal o chip fica à direita do nome', (tester) async {
    await pumpPage(tester);
    await emit(tester, _orders);

    final title = tester.getRect(find.text('Freezer vertical 03'));
    final chip = tester.getRect(find.text('CORRETIVA'));

    expect(chip.left, greaterThan(title.right));
  });

  testWidgets('paisagem não quebra', (tester) async {
    await pumpPage(tester, size: const Size(844, 390));
    await emit(tester, _orders);

    expect(tester.takeException(), isNull);
    expect(find.text('PENDENTES'), findsOneWidget);
  });

  testWidgets('segue as diretrizes de acessibilidade', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpPage(tester);
    await emit(tester, _orders);

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));

    handle.dispose();
  });

  testWidgets('técnico não vê os gráficos', (tester) async {
    await pumpPage(tester);
    await emit(tester, _orders);

    expect(find.text('Por situação'), findsNothing);
    expect(find.byType(DashboardSituationChart), findsNothing);
    expect(find.byType(DashboardWeeklyChart), findsNothing);
  });

  testWidgets('gestor vê os gráficos abaixo das próximas visitas', (
    tester,
  ) async {
    await pumpPage(tester, user: _gestor, size: const Size(390, 1600));
    await emit(tester, _orders);

    expect(find.text('Gestor · 2 visitas hoje'), findsOneWidget);
    expect(find.text('Por situação'), findsOneWidget);
    expect(find.text('Concluídas por semana'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Por situação')).dy,
      greaterThan(tester.getTopLeft(find.text('Próximas visitas')).dy),
    );
    expect(find.byType(DashboardSituationChart), findsOneWidget);
    expect(find.byType(DashboardWeeklyChart), findsOneWidget);
  });

  testWidgets('gestor com fonte em 200% em celular pequeno não quebra', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await pumpPage(tester, user: _gestor, size: const Size(320, 640));
    await emit(tester, _orders);
    await tester.scrollUntilVisible(
      find.byType(DashboardWeeklyChart),
      300,
      scrollable: find.byType(Scrollable).first,
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets('gestor em paisagem não quebra', (tester) async {
    await pumpPage(tester, user: _gestor, size: const Size(844, 390));
    await emit(tester, _orders);
    await tester.scrollUntilVisible(
      find.byType(DashboardWeeklyChart),
      300,
      scrollable: find.byType(Scrollable).first,
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets('gráficos seguem as diretrizes de acessibilidade', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpPage(tester, user: _gestor, size: const Size(390, 1600));
    await emit(tester, _orders);

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));

    handle.dispose();
  });
}
