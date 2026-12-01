import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../sync/domain/entities/unsent_operations.dart';

enum SignOutChoice { cancel, syncAndSignOut, signOutAnyway }

String _operations(int count) =>
    count == 1 ? '1 operação' : '$count operações';

/// Texto do diálogo sobre as operações do próprio usuário: quantas seriam
/// perdidas. [unsent] nulo é "não deu para contar".
String pendingWarning(UnsentOperations? unsent) {
  final own = unsent?.own;
  final what = own == null
      ? 'Há operações que ainda não foram enviadas'
      : own == 1
          ? 'Há 1 operação que ainda não foi enviada'
          : 'Há $own operações que ainda não foram enviadas';
  return '$what ao servidor. Ao sair, os dados deste aparelho são apagados '
      'e elas serão perdidas.';
}

/// Parágrafo sobre as operações de outro usuário deste aparelho: sincronizar
/// não as envia, só ele pode, entrando de novo.
String othersWarning(int others) {
  final what = others == 1
      ? 'Há 1 operação de outro usuário deste aparelho'
      : 'Há $others operações de outro usuário deste aparelho';
  return '$what. Só ele pode enviá-las, entrando de novo, e elas serão '
      'perdidas ao sair.';
}

/// Depois de "Sincronizar e sair" sem conseguir zerar as próprias operações.
String stillPendingMessage(UnsentOperations? unsent) => unsent == null
    ? 'Ainda há operações pendentes. Confira a conexão e tente de novo.'
    : 'Ainda falta enviar ${_operations(unsent.own)}. Confira a conexão e '
        'tente de novo.';

/// Pergunta o que fazer quando há operações não enviadas (B16). Sincronizar
/// só é oferecido se resolver algo: há operações próprias, ou não se sabe.
Future<SignOutChoice?> showSignOutDialog(
  BuildContext context, {
  required UnsentOperations? unsent,
}) {
  final showOwn = unsent == null || unsent.own > 0;
  final others = unsent?.others ?? 0;
  return showDialog<SignOutChoice>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: AppColors.surface,
      title: const Text(
        'Sair com pendências?',
        style: AppTextStyles.sectionTitle,
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showOwn)
              Text(pendingWarning(unsent), style: AppTextStyles.body),
            if (showOwn && others > 0) const SizedBox(height: 12),
            if (others > 0)
              Text(othersWarning(others), style: AppTextStyles.body),
          ],
        ),
      ),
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
        if (showOwn)
          FilledButton(
            onPressed: () =>
                Navigator.of(context).pop(SignOutChoice.syncAndSignOut),
            child: const Text('Sincronizar e sair'),
          ),
      ],
    ),
  );
}
