import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../app/theme/app_theme.dart';
import '../../domain/entities/dashboard_summary.dart';
import '../utils/dashboard_texts.dart';

class DashboardCounterCards extends StatelessWidget {
  const DashboardCounterCards({
    super.key,
    required this.summary,
    required this.onSelected,
  });

  /// Acima desta escala de fonte os cartões ficam um embaixo do outro, para
  /// o rótulo e o número caberem sem cortar.
  static const double stackedTextScale = 1.3;

  static const double _gap = 10;

  final DashboardSummary summary;
  final ValueChanged<DashboardCounter> onSelected;

  @override
  Widget build(BuildContext context) {
    final stacked =
        MediaQuery.textScalerOf(context).scale(1) > stackedTextScale;

    final cards = [
      for (final counter in DashboardCounter.values)
        _CounterCard(
          counter: counter,
          count: summary.count(counter),
          stacked: stacked,
          onTap: () => onSelected(counter),
        ),
    ];

    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, card) in cards.indexed) ...[
            if (i > 0) const SizedBox(height: _gap),
            card,
          ],
        ],
      );
    }

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, card) in cards.indexed) ...[
            if (i > 0) const SizedBox(width: _gap),
            Expanded(child: card),
          ],
        ],
      ),
    );
  }
}

class _CounterCard extends StatelessWidget {
  const _CounterCard({
    required this.counter,
    required this.count,
    required this.stacked,
    required this.onTap,
  });

  final DashboardCounter counter;
  final int count;
  final bool stacked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = switch (counter) {
      DashboardCounter.pendentes => (AppColors.pendingBg, AppColors.pendingFg),
      DashboardCounter.atrasadas => (AppColors.overdueBg, AppColors.overdueFg),
      DashboardCounter.concluidas => (AppColors.doneBg, AppColors.doneFg),
    };

    final label = Text(
      DashboardTexts.counterLabel(counter).toUpperCase(),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppTextStyles.label.copyWith(color: foreground),
    );
    final number = Text('$count', style: AppTextStyles.highlightNumber);

    return Semantics(
      button: true,
      label: DashboardTexts.counterSemantics(counter, count),
      excludeSemantics: true,
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTheme.radius),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 82),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 11, 12, 10),
              child: stacked
                  ? Row(
                      children: [
                        Expanded(child: label),
                        const SizedBox(width: 12),
                        number,
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [label, const SizedBox(height: 4), number],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
