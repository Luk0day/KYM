import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../app/theme/app_theme.dart';
import '../../domain/entities/dashboard_summary.dart';
import '../../domain/entities/weekly_done.dart';
import '../utils/dashboard_texts.dart';
import 'dashboard_counter_cards.dart';

class DashboardSituationChart extends StatelessWidget {
  const DashboardSituationChart({super.key, required this.summary});

  static const double _size = 120;

  final DashboardSummary summary;

  @override
  Widget build(BuildContext context) {
    final slices = [
      (DashboardCounter.pendentes, AppColors.pendingFg, summary.pending),
      (DashboardCounter.atrasadas, AppColors.overdueFg, summary.overdue),
      (DashboardCounter.concluidas, AppColors.doneFg, summary.doneThisMonth),
    ];

    if (slices.every((s) => s.$3 == 0)) {
      return const _ChartCard(
        child: _EmptyChart(text: 'Nenhuma ordem para mostrar.'),
      );
    }

    final chart = Semantics(
      image: true,
      label: 'Gráfico de rosca por situação',
      child: ExcludeSemantics(
        child: SizedBox.square(
          dimension: _size,
          child: PieChart(
            PieChartData(
              sectionsSpace: 2,
              centerSpaceRadius: 34,
              startDegreeOffset: -90,
              pieTouchData: PieTouchData(enabled: false),
              sections: [
                for (final (_, color, value) in slices)
                  if (value > 0)
                    PieChartSectionData(
                      value: value.toDouble(),
                      color: color,
                      radius: 22,
                      showTitle: false,
                    ),
              ],
            ),
          ),
        ),
      ),
    );

    final legend = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (counter, color, value) in slices)
          _LegendItem(
            color: color,
            label: counter == DashboardCounter.concluidas
                ? 'Concluídas no mês'
                : DashboardTexts.counterLabel(counter),
            value: value,
          ),
      ],
    );

    final stacked =
        MediaQuery.textScalerOf(context).scale(1) >
        DashboardCounterCards.stackedTextScale;

    return _ChartCard(
      child: stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(child: chart),
                const SizedBox(height: 16),
                legend,
              ],
            )
          : Row(
              children: [
                chart,
                const SizedBox(width: 20),
                Expanded(child: legend),
              ],
            ),
    );
  }
}

class DashboardWeeklyChart extends StatelessWidget {
  const DashboardWeeklyChart({super.key, required this.weeks});

  /// Abaixo desta largura por semana, o eixo mostra uma data sim, outra não.
  static const double _minLabelWidth = 40;

  final List<WeeklyDone> weeks;

  @override
  Widget build(BuildContext context) {
    final preventive = weeks.fold<int>(0, (sum, w) => sum + w.preventive);
    final corrective = weeks.fold<int>(0, (sum, w) => sum + w.corrective);

    if (preventive + corrective == 0) {
      return _ChartCard(
        child: _EmptyChart(
          text: 'Nenhuma ordem concluída nas últimas ${weeks.length} semanas.',
        ),
      );
    }

    final highest = weeks.map((w) => w.total).reduce(math.max);
    final interval = math.max(1, (highest / 4).ceil()).toDouble();
    final maxY = (highest / interval).ceil() * interval;

    return _ChartCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            image: true,
            label: DashboardTexts.weeklySemantics(weeks),
            child: ExcludeSemantics(
              child: SizedBox(
                height: 180,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final everyOther =
                        constraints.maxWidth / weeks.length < _minLabelWidth;
                    return MediaQuery.withClampedTextScaling(
                      maxScaleFactor: 1.3,
                      child: BarChart(
                        _data(
                          maxY: maxY,
                          interval: interval,
                          everyOther: everyOther,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 20,
            runSpacing: 4,
            children: [
              _LegendItem(
                color: AppColors.pendingFg,
                label: 'Preventivas',
                value: preventive,
              ),
              _LegendItem(
                color: AppColors.overdueFg,
                label: 'Corretivas',
                value: corrective,
              ),
            ],
          ),
        ],
      ),
    );
  }

  BarChartData _data({
    required double maxY,
    required double interval,
    required bool everyOther,
  }) {
    const axisStyle = AppTextStyles.caption;
    return BarChartData(
      maxY: maxY,
      alignment: BarChartAlignment.spaceAround,
      barTouchData: BarTouchData(enabled: false),
      borderData: FlBorderData(show: false),
      gridData: FlGridData(
        drawVerticalLine: false,
        horizontalInterval: interval,
        getDrawingHorizontalLine: (_) =>
            const FlLine(color: AppColors.border, strokeWidth: 1),
      ),
      titlesData: FlTitlesData(
        topTitles: const AxisTitles(),
        rightTitles: const AxisTitles(),
        leftTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 28,
            interval: interval,
            getTitlesWidget: (value, meta) => SideTitleWidget(
              meta: meta,
              child: Text(value.toInt().toString(), style: axisStyle),
            ),
          ),
        ),
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 24,
            getTitlesWidget: (value, meta) {
              final index = value.toInt();
              final hidden = everyOther && (weeks.length - 1 - index).isOdd;
              return SideTitleWidget(
                meta: meta,
                child: Text(
                  hidden
                      ? ''
                      : DashboardTexts.weekLabel(weeks[index].weekStart),
                  style: axisStyle,
                ),
              );
            },
          ),
        ),
      ),
      barGroups: [
        for (final (i, week) in weeks.indexed)
          BarChartGroupData(
            x: i,
            barRods: [
              BarChartRodData(
                toY: week.total.toDouble(),
                width: 14,
                color: Colors.transparent,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(4),
                ),
                rodStackItems: [
                  BarChartRodStackItem(
                    0,
                    week.preventive.toDouble(),
                    AppColors.pendingFg,
                  ),
                  BarChartRodStackItem(
                    week.preventive.toDouble(),
                    week.total.toDouble(),
                    AppColors.overdueFg,
                  ),
                ],
              ),
            ],
          ),
      ],
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        border: Border.all(color: AppColors.border),
      ),
      child: child,
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({
    required this.color,
    required this.label,
    required this.value,
  });

  final Color color;
  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(child: Text(label, style: AppTextStyles.body)),
            const SizedBox(width: 8),
            Text('$value', style: AppTextStyles.cardTitle),
          ],
        ),
      ),
    );
  }
}

class _EmptyChart extends StatelessWidget {
  const _EmptyChart({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Icon(
          Icons.bar_chart_rounded,
          size: 28,
          color: AppColors.textSecondary,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
          ),
        ),
      ],
    );
  }
}
