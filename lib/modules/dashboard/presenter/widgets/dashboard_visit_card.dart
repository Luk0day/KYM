import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../shared/presenter/widgets/kym_chip.dart';
import '../../../agenda/presenter/widgets/agenda_cards.dart';
import '../../../orders/domain/entities/agenda_item.dart';
import '../../../orders/domain/entities/maintenance_order.dart';
import '../../../orders/domain/entities/order_situation.dart';
import '../utils/dashboard_texts.dart';
import 'dashboard_counter_cards.dart';

class DashboardVisitCard extends StatelessWidget {
  const DashboardVisitCard({
    super.key,
    required this.item,
    required this.today,
  });

  final AgendaItem item;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final corrective = item.order.type == OrderType.corretiva;
    final date = item.order.agendaDate;
    final when = date == null ? null : DashboardTexts.visitWhen(date, today);
    final (typeLabel, typeTone) = corrective
        ? ('Corretiva', KymChipTone.overdue)
        : ('Preventiva', KymChipTone.pending);

    final stacked =
        MediaQuery.textScalerOf(context).scale(1) >
        DashboardCounterCards.stackedTextScale;
    final tile = AgendaInitialsTile(
      text: item.equipmentName,
      warm: corrective,
      size: 48,
    );
    final chip = MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: KymChip(label: typeLabel, tone: typeTone),
    );
    final texts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          item.equipmentName,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyles.cardTitle,
        ),
        const SizedBox(height: 2),
        Text(
          when == null ? item.storeName : '${item.storeName} · $when',
          style: AppTextStyles.metadata,
        ),
      ],
    );

    return MergeSemantics(
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppTheme.radius),
          border: Border.all(color: AppColors.border),
        ),
        child: stacked
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [tile, const SizedBox(width: 12), chip]),
                  const SizedBox(height: 12),
                  texts,
                ],
              )
            : Row(
                children: [
                  tile,
                  const SizedBox(width: 12),
                  Expanded(child: texts),
                  const SizedBox(width: 8),
                  chip,
                ],
              ),
      ),
    );
  }
}
