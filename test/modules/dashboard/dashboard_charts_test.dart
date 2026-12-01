import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/theme/app_theme.dart';
import 'package:kym/modules/dashboard/domain/entities/dashboard_summary.dart';
import 'package:kym/modules/dashboard/domain/entities/weekly_done.dart';
import 'package:kym/modules/dashboard/presenter/widgets/dashboard_charts.dart';

List<WeeklyDone> _weeks({Map<int, (int, int)> done = const {}}) => [
  for (var i = 0; i < 8; i++)
    WeeklyDone(
      weekStart: DateTime(2026, 9, 28 + 7 * i),
      preventive: done[i]?.$1 ?? 0,
      corrective: done[i]?.$2 ?? 0,
    ),
];

const _summary = DashboardSummary(
  pending: 8,
  overdue: 2,
  doneThisMonth: 14,
  visitsToday: 3,
  upcoming: [],
);

Future<void> _pump(WidgetTester tester, Widget child, {double width = 390}) {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  return tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: child,
        ),
      ),
    ),
  );
}

void main() {
  group('por situação', () {
    testWidgets('mostra a rosca e a legenda em texto com os números', (
      tester,
    ) async {
      await _pump(tester, const DashboardSituationChart(summary: _summary));
      await tester.pumpAndSettle();

      expect(find.byType(PieChart), findsOneWidget);
      expect(find.text('Pendentes'), findsOneWidget);
      expect(find.text('8'), findsOneWidget);
      expect(find.text('Atrasadas'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('Concluídas no mês'), findsOneWidget);
      expect(find.text('14'), findsOneWidget);
    });

    testWidgets('fatia zerada fica fora da rosca, mas continua na legenda', (
      tester,
    ) async {
      await _pump(
        tester,
        const DashboardSituationChart(
          summary: DashboardSummary(
            pending: 3,
            overdue: 0,
            doneThisMonth: 1,
            visitsToday: 0,
            upcoming: [],
          ),
        ),
      );
      await tester.pumpAndSettle();

      final chart = tester.widget<PieChart>(find.byType(PieChart));
      expect(chart.data.sections, hasLength(2));
      expect(find.text('Atrasadas'), findsOneWidget);
    });

    testWidgets('sem ordens mostra o estado vazio', (tester) async {
      await _pump(
        tester,
        const DashboardSituationChart(summary: DashboardSummary.empty),
      );

      expect(find.text('Nenhuma ordem para mostrar.'), findsOneWidget);
      expect(find.byType(PieChart), findsNothing);
    });

    testWidgets('o leitor de tela anuncia o gráfico e lê a legenda', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, const DashboardSituationChart(summary: _summary));
      await tester.pumpAndSettle();

      expect(
        find.bySemanticsLabel('Gráfico de rosca por situação'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp('^Pendentes\\s+8\$')),
        findsOneWidget,
      );

      handle.dispose();
    });
  });

  group('por semana', () {
    final weeks = _weeks(done: {0: (1, 0), 6: (2, 1), 7: (1, 1)});

    testWidgets('empilha preventivas e corretivas em cada semana', (
      tester,
    ) async {
      await _pump(tester, DashboardWeeklyChart(weeks: weeks));
      await tester.pumpAndSettle();

      final chart = tester.widget<BarChart>(find.byType(BarChart));
      final groups = chart.data.barGroups;
      expect(groups, hasLength(8));
      final week = groups[6].barRods.single;
      expect(week.toY, 3);
      expect(week.rodStackItems.map((s) => (s.fromY, s.toY)), [(0, 2), (2, 3)]);
    });

    testWidgets('legenda soma as 8 semanas', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, DashboardWeeklyChart(weeks: weeks));
      await tester.pumpAndSettle();

      expect(
        find.bySemanticsLabel(RegExp(r'^Preventivas\s+4$')),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp(r'^Corretivas\s+2$')),
        findsOneWidget,
      );

      handle.dispose();
    });

    testWidgets('em tela larga mostra todas as datas no eixo', (tester) async {
      await _pump(tester, DashboardWeeklyChart(weeks: weeks), width: 800);
      await tester.pumpAndSettle();

      expect(find.text('28/09'), findsOneWidget);
      expect(find.text('09/11'), findsOneWidget);
      expect(find.text('16/11'), findsOneWidget);
    });

    testWidgets('em tela estreita mostra uma data sim, outra não', (
      tester,
    ) async {
      await _pump(tester, DashboardWeeklyChart(weeks: weeks), width: 320);
      await tester.pumpAndSettle();

      expect(find.text('16/11'), findsOneWidget);
      expect(find.text('09/11'), findsNothing);
      expect(find.text('02/11'), findsOneWidget);
    });

    testWidgets('o leitor de tela lê as semanas com ordens', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, DashboardWeeklyChart(weeks: weeks));
      await tester.pumpAndSettle();

      expect(
        find.bySemanticsLabel(
          RegExp('semana de 09/11: 2 preventivas e 1 corretiva'),
        ),
        findsOneWidget,
      );

      handle.dispose();
    });

    testWidgets('sem concluídas mostra o estado vazio', (tester) async {
      await _pump(tester, DashboardWeeklyChart(weeks: _weeks()));

      expect(
        find.text('Nenhuma ordem concluída nas últimas 8 semanas.'),
        findsOneWidget,
      );
      expect(find.byType(BarChart), findsNothing);
    });
  });
}
