import 'package:flutter/material.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_text_styles.dart';
import '../../../app/theme/app_theme.dart';
import 'kym_button.dart';

/// Pergunta antes de uma ação que não dá para desfazer sem esforço (descartar
/// alterações, desativar uma loja). Devolve `true` só se a pessoa confirmar.
Future<bool> showKymConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = 'Cancelar',
  bool destructive = false,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radius),
      ),
      title: Text(title, style: AppTextStyles.sectionTitle),
      content: SingleChildScrollView(
        child: Text(message, style: AppTextStyles.body),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      actions: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KymButton(
              label: confirmLabel,
              variant: destructive
                  ? KymButtonVariant.destructive
                  : KymButtonVariant.primary,
              onPressed: () => Navigator.of(context).pop(true),
            ),
            const SizedBox(height: 8),
            KymButton(
              label: cancelLabel,
              variant: KymButtonVariant.tertiary,
              onPressed: () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      ],
    ),
  );
  return confirmed ?? false;
}
