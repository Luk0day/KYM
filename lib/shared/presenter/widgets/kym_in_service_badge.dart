import 'package:flutter/material.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_text_styles.dart';
import '../../../app/theme/app_theme.dart';

/// Selo "Em atendimento desde 14:02" (B33), para os detalhes da loja e o
/// painel (B45). O texto diz tudo; a cor só reforça.
class KymInServiceBadge extends StatelessWidget {
  const KymInServiceBadge({super.key, required this.since});

  /// Horário já formatado (ex.: "14:02" ou "27/11 às 14:02").
  final String since;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.doneBg,
        borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ExcludeSemantics(
            child: Icon(
              Icons.timer_outlined,
              size: 18,
              color: AppColors.doneFg,
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              'Em atendimento desde $since',
              style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
