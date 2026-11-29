import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';

enum SignOutChoice { cancel, syncAndSignOut, signOutAnyway }

String _operations(int count) =>
    count == 1 ? '1 operação' : '$count operações';

/// Texto do diálogo: quantas operações seriam perdidas.
String pendingWarning(int? pending) {
  final what = pending == null
      ? 'Há operações que ainda não foram enviadas'
      : pending == 1
          ? 'Há 1 operação que ainda não foi enviada'
          : 'Há $pending operações que ainda não foram enviadas';
  return '$what ao servidor. Ao sair, os dados deste aparelho são apagados '
      'e elas serão perdidas.';
}

/// Depois de "Sincronizar e sair" sem conseguir zerar a fila.
String stillPendingMessage(int? pending) => pending == null
    ? 'Ainda há operações pendentes. Confira a conexão e tente de novo.'
    : 'Ainda falta enviar ${_operations(pending)}. Confira a conexão e tente '
        'de novo.';

/// Pergunta o que fazer quando há operações não enviadas (B16).
Future<SignOutChoice?> showSignOutDialog(
  BuildContext context, {
  required int? pending,
}) =>
    showDialog<SignOutChoice>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text(
          'Sair com pendências?',
          style: AppTextStyles.sectionTitle,
        ),
        content: Text(pendingWarning(pending), style: AppTextStyles.body),
        actionsOverflowDirection: VerticalDirection.up,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(SignOutChoice.cancel),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.of(context).pop(SignOutChoice.signOutAnyway),
            style: TextButton.styleFrom(foregroundColor: AppColors.textPrimary),
            child: const Text('Sair mesmo assim'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(context).pop(SignOutChoice.syncAndSignOut),
            child: const Text('Sincronizar e sair'),
          ),
        ],
      ),
    );
