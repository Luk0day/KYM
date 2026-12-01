import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';

const String reminderPermissionExplanation =
    'O KYM avisa sobre as manutenções do dia seguinte e do dia, e sobre '
    'ordens atrasadas, mesmo sem internet. Para isso, o aparelho vai pedir '
    'permissão para mostrar notificações.';

/// Explica os lembretes antes do diálogo do sistema (B49). Devolve `true` em
/// "Continuar".
Future<bool> showReminderPermissionDialog(BuildContext context) async {
  final accepted = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: AppColors.surface,
      icon: const Icon(
        Icons.notifications_active_outlined,
        color: AppColors.primary,
      ),
      title: const Text(
        'Lembretes de manutenção',
        style: AppTextStyles.sectionTitle,
      ),
      content: const Text(
        reminderPermissionExplanation,
        style: AppTextStyles.body,
      ),
      actionsOverflowDirection: VerticalDirection.up,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          style: TextButton.styleFrom(foregroundColor: AppColors.textPrimary),
          child: const Text('Agora não'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Continuar'),
        ),
      ],
    ),
  );
  return accepted ?? false;
}

/// Na primeira vez que a casca aparece para técnico ou gestor: explica e pede
/// a permissão. "Agora não" não pergunta de novo; o switch do perfil pode
/// pedir depois.
Future<void> askReminderPermissionOnce(
  BuildContext context, {
  required Future<bool> Function() shouldExplain,
  required Future<bool> Function() request,
  required Future<void> Function() decline,
}) async {
  if (!await shouldExplain()) return;
  if (!context.mounted) return;
  if (await showReminderPermissionDialog(context)) {
    await request();
  } else {
    await decline();
  }
}
