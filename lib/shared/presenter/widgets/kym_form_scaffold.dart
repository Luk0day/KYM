import 'package:flutter/material.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_text_styles.dart';
import 'kym_back_link.dart';
import 'kym_confirm_dialog.dart';

/// Moldura das telas de cadastro: voltar, título, conteúdo rolável e a ação
/// principal fixa no rodapé, ao alcance do polegar.
///
/// Com [hasUnsavedChanges] verdadeiro, sair (pelo voltar da tela ou do
/// sistema) pede confirmação antes de descartar.
class KymFormScaffold extends StatelessWidget {
  const KymFormScaffold({
    super.key,
    required this.backLabel,
    required this.onBack,
    required this.title,
    required this.body,
    this.subtitle,
    this.footer,
    this.hasUnsavedChanges = false,
  });

  final String backLabel;

  /// Sai da tela (já confirmado, se havia alterações).
  final VoidCallback onBack;
  final String title;
  final String? subtitle;
  final Widget body;
  final Widget? footer;
  final bool hasUnsavedChanges;

  static const String discardTitle = 'Descartar alterações?';
  static const String discardMessage =
      'As alterações feitas neste formulário não foram salvas.';
  static const String discardLabel = 'Descartar';

  Future<void> _leave(BuildContext context) async {
    if (hasUnsavedChanges) {
      final discard = await showKymConfirmDialog(
        context,
        title: discardTitle,
        message: discardMessage,
        confirmLabel: discardLabel,
        cancelLabel: 'Continuar editando',
        destructive: true,
      );
      if (!discard) return;
    }
    onBack();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !hasUnsavedChanges,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave(context);
      },
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 20, 0),
                child: KymBackLink(
                  label: backLabel,
                  onPressed: () => _leave(context),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(title, style: AppTextStyles.screenTitle),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 4),
                      Text(subtitle!, style: AppTextStyles.metadata),
                    ],
                  ],
                ),
              ),
              const Divider(height: 1, color: AppColors.border),
              Expanded(child: body),
              if (footer != null)
                DecoratedBox(
                  decoration: const BoxDecoration(
                    color: AppColors.bg,
                    border: Border(top: BorderSide(color: AppColors.border)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                    child: footer,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
