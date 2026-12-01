import 'package:flutter/material.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_text_styles.dart';

enum KymSyncTone { done, pending, busy, warning, offline, error, neutral }

/// Selo de sincronização, no estilo do `KymChip`. O texto usa a cor
/// principal e só o ícone carrega a cor do estado (como no `KymBanner`), para
/// manter o contraste e não depender só da cor.
class KymSyncIndicator extends StatelessWidget {
  const KymSyncIndicator({
    super.key,
    required this.label,
    required this.tone,
    this.onTap,
  });

  final String label;
  final KymSyncTone tone;

  /// Abre o resumo. Sem ele, o selo não é tocável.
  final VoidCallback? onTap;

  static const double _iconSize = 14;

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = switch (tone) {
      KymSyncTone.done => (AppColors.doneBg, AppColors.doneFg),
      KymSyncTone.pending ||
      KymSyncTone.busy ||
      KymSyncTone.warning => (AppColors.pendingBg, AppColors.pendingFg),
      KymSyncTone.error => (AppColors.overdueBg, AppColors.overdueFg),
      KymSyncTone.offline ||
      KymSyncTone.neutral => (AppColors.inactive, AppColors.textSecondary),
    };

    final icon = tone == KymSyncTone.busy
        ? SizedBox.square(
            dimension: _iconSize,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: foreground,
            ),
          )
        : Icon(_iconFor(tone), size: _iconSize, color: foreground);

    final pill = Container(
      // minHeight (e não height) para o selo crescer com a fonte do sistema.
      constraints: const BoxConstraints(minHeight: 28),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          icon,
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: AppTextStyles.caption.copyWith(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );

    final tap = onTap;
    // O nó único junta o rótulo e a ação de toque do InkWell; o texto e o
    // ícone ficam de fora para não serem lidos duas vezes.
    return Semantics(
      container: true,
      label: 'Sincronização: $label',
      hint: tap == null ? null : 'Toque para ver o resumo',
      button: tap != null,
      child: ExcludeSemantics(
        excluding: tap == null,
        child: tap == null
            ? pill
            : InkWell(
                onTap: tap,
                borderRadius: BorderRadius.circular(999),
                // Área de toque de 48 dp em volta do selo, que é mais baixo.
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: 48,
                    minWidth: 48,
                  ),
                  child: Center(
                    widthFactor: 1,
                    child: ExcludeSemantics(child: pill),
                  ),
                ),
              ),
      ),
    );
  }

  static IconData _iconFor(KymSyncTone tone) => switch (tone) {
        KymSyncTone.done => Icons.check_circle_rounded,
        KymSyncTone.pending => Icons.schedule_rounded,
        KymSyncTone.busy => Icons.sync_rounded,
        KymSyncTone.warning => Icons.warning_amber_rounded,
        KymSyncTone.offline => Icons.cloud_off_rounded,
        KymSyncTone.error => Icons.error_rounded,
        KymSyncTone.neutral => Icons.cloud_outlined,
      };
}
