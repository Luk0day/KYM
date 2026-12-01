import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/app.dart';
import 'package:kym/app/app_module.dart';
import 'package:kym/app/database/app_database.dart';
import 'package:kym/app/database/seed/fake_data_seeder.dart';
import 'package:kym/modules/agenda/presenter/pages/agenda_page.dart';
import 'package:kym/modules/agenda/presenter/utils/agenda_clock.dart';
import 'package:kym/modules/auth/infra/datasources/fake_auth_datasource.dart';
import 'package:kym/modules/dashboard/presenter/pages/dashboard_page.dart';
import 'package:kym/modules/dashboard/presenter/widgets/dashboard_visit_card.dart';
import 'package:kym/shared/presenter/widgets/kym_bottom_nav_bar.dart';

const _centro = '00000000-0000-4000-8000-0000000000a1';
const _boaViagem = '00000000-0000-4000-8000-0000000000a2';

final _now = DateTime(2026, 11, 4, 10);

DateTime _day(int offset, [int hour = 9]) =>
    DateTime(_now.year, _now.month, _now.day + offset, hour);

Future<AppDatabase> _database() async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  await FakeDataSeeder(db).seedIfEmpty();
  await db.delete(db.maintenanceOrders).go();

  Future<void> order(
    String id,
    String equipmentId,
    String storeId, {
    DateTime? date,
    OrderType type = OrderType.preventiva,
    OrderStatus status = OrderStatus.agendada,
    String? assignedTo = FakeDataSeeder.tecnicoId,
  }) => db.maintenanceOrdersDao.upsert(
    MaintenanceOrdersCompanion.insert(
      id: id,
      equipmentId: equipmentId,
      storeId: storeId,
      type: type,
      status: Value(status),
      scheduledFor: Value(date),
      assignedTo: Value(assignedTo),
    ),
  );

  await order(
    'atrasada',
    '00000000-0000-4000-8000-0000000000e2',
    _centro,
    date: _day(-1),
    type: OrderType.corretiva,
  );
  await order(
    'hoje',
    '00000000-0000-4000-8000-0000000000e1',
    _centro,
    date: _day(0, 14),
  );
  await order(
    'concluida-hoje',
    '00000000-0000-4000-8000-0000000000e3',
    _centro,
    date: _day(0),
    status: OrderStatus.concluida,
  );
  await order(
    'amanha',
    '00000000-0000-4000-8000-0000000000e5',
    _boaViagem,
    date: _day(1),
  );
  await order(
    'outro-tecnico',
    '00000000-0000-4000-8000-0000000000e7',
    _boaViagem,
    date: _day(2),
    assignedTo: 'outro-tecnico',
  );
  return db;
}

Future<AppDatabase> _openDashboard(
  WidgetTester tester, {
  String email = 'tecnico@kym.test',
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final db = (await tester.runAsync(_database))!;
  await tester.pumpWidget(
    ModularApp(
      module: AppModule(
        authDataSourceFactory: () => FakeAuthDataSource(latency: Duration.zero),
        databaseFactory: () => db,
        agendaClock: AgendaClock(() => _now),
      ),
      child: const KymApp(),
    ),
  );
  await tester.pumpAndSettle();

  await tester.enterText(find.byType(TextFormField).at(0), email);
  await tester.enterText(find.byType(TextFormField).at(1), 'kym12345');
  await tester.ensureVisible(find.byType(FilledButton));
  await tester.tap(find.byType(FilledButton));
  await tester.pumpAndSettle();
  return db;
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 10));
}

String? _selectedTab(WidgetTester tester) {
  final bar = tester.widget<KymBottomNavBar>(find.byType(KymBottomNavBar));
  final index = bar.selectedIndex;
  return index == null ? null : bar.items[index].label;
}

void main() {
  testWidgets('técnico abre no Painel com os números só das ordens dele', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _openDashboard(tester);

    expect(find.byType(DashboardPage), findsOneWidget);
    expect(_selectedTab(tester), 'Painel');
    expect(find.text('Técnico · 2 visitas hoje'), findsOneWidget);
    expect(
      find.bySemanticsLabel('2 pendentes. Abrir na agenda'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel('1 atrasada. Abrir na agenda'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel('1 concluída no mês. Abrir na agenda'),
      findsOneWidget,
    );
    expect(find.byType(DashboardVisitCard), findsNWidgets(2));
    expect(find.text('Gerador'), findsNothing);

    handle.dispose();
    await _unmount(tester);
  });

  testWidgets('gestor conta as ordens de todos os técnicos', (tester) async {
    final handle = tester.ensureSemantics();
    await _openDashboard(tester, email: 'gestor@kym.test');

    expect(
      find.bySemanticsLabel('3 pendentes. Abrir na agenda'),
      findsOneWidget,
    );
    expect(find.byType(DashboardVisitCard), findsNWidgets(3));

    handle.dispose();
    await _unmount(tester);
  });

  testWidgets('tocar em Atrasadas abre a aba Agenda já filtrada', (
    tester,
  ) async {
    await _openDashboard(tester);

    await tester.tap(find.text('ATRASADAS'));
    await tester.pumpAndSettle();

    expect(find.byType(AgendaPage), findsOneWidget);
    expect(_selectedTab(tester), 'Agenda');
    expect(find.text('Em atraso'), findsOneWidget);
    expect(find.text('Amanhã'), findsNothing);

    await _unmount(tester);
  });

  testWidgets('concluir uma ordem atualiza o Painel sem recarregar', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final db = await _openDashboard(tester);

    await tester.runAsync(
      () => (db.update(db.maintenanceOrders)..where((o) => o.id.equals('hoje')))
          .write(
            const MaintenanceOrdersCompanion(
              status: Value(OrderStatus.concluida),
            ),
          ),
    );
    await tester.pumpAndSettle();

    expect(
      find.bySemanticsLabel('1 pendente. Abrir na agenda'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel('2 concluídas no mês. Abrir na agenda'),
      findsOneWidget,
    );

    handle.dispose();
    await _unmount(tester);
  });
}
