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

    return MergeSemantics(
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppTheme.radius),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            AgendaInitialsTile(
              text: item.equipmentName,
              warm: corrective,
              size: 48,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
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
              ),
            ),
            const SizedBox(width: 8),
            MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: KymChip(label: typeLabel, tone: typeTone),
            ),
          ],
        ),
      ),
    );
  }
}
