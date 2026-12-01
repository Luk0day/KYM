import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../shared/presenter/widgets/kym_banner.dart';
import '../../../../shared/presenter/widgets/kym_button.dart';
import '../../../../shared/presenter/widgets/kym_confirm_dialog.dart';
import '../../../../shared/presenter/widgets/kym_form_scaffold.dart';
import '../../../../shared/presenter/widgets/kym_text_field.dart';
import '../../domain/entities/store.dart';
import '../../domain/rules/store_rules.dart';
import '../controllers/store_form_controller.dart';
import '../utils/store_form_messages.dart';

/// Cadastro e edição de loja (B29), só para o gestor. Sem [storeId], cria.
class StoreFormPage extends StatefulWidget {
  const StoreFormPage({
    super.key,
    required this.controller,
    required this.onBack,
    required this.onSaved,
    this.storeId,
  });

  final String? storeId;
  final StoreFormController controller;
  final VoidCallback onBack;

  /// Chamado depois de salvar, com a loja gravada.
  final ValueChanged<Store> onSaved;

  @override
  State<StoreFormPage> createState() => _StoreFormPageState();
}

class _StoreFormPageState extends State<StoreFormPage> {
  StoreFormController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _controller.load(widget.storeId);
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    final saved = await _controller.save();
    if (saved == null || !mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text(storeSavedMessage)));
    widget.onSaved(saved);
  }

  Future<void> _toggleActive(Store store) async {
    final deactivate = store.active;
    final confirmed = await showKymConfirmDialog(
      context,
      title: deactivate ? deactivateStoreTitle : reactivateStoreTitle,
      message: deactivate ? deactivateStoreMessage : reactivateStoreMessage,
      confirmLabel: deactivate ? deactivateStoreLabel : reactivateStoreLabel,
      destructive: deactivate,
    );
    if (!confirmed) return;
    final ok = await _controller.setActive(!deactivate);
    if (!ok || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          deactivate ? storeDeactivatedMessage : storeReactivatedMessage,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final ready = _controller.status == StoreFormStatus.ready;
        return KymFormScaffold(
          backLabel: _controller.store?.name ?? 'Lojas',
          onBack: widget.onBack,
          title: _controller.isEditing ? storeFormEditTitle : storeFormNewTitle,
          hasUnsavedChanges: ready && _controller.isDirty,
          body: _body(),
          footer: ready
              ? KymButton(
                  label: storeFormSaveLabel,
                  isLoading: _controller.isSaving,
                  onPressed: _save,
                )
              : null,
        );
      },
    );
  }

  Widget _body() => switch (_controller.status) {
    StoreFormStatus.loading => const Center(
      child: CircularProgressIndicator(semanticsLabel: 'Carregando loja'),
    ),
    StoreFormStatus.notFound => _Message(
      text: storeFormNotFound,
      action: KymButton(label: 'Voltar', onPressed: widget.onBack),
    ),
    StoreFormStatus.error => _Message(
      text: storeFormLoadError,
      isError: true,
      action: KymButton(
        label: 'Tentar novamente',
        onPressed: _controller.retry,
      ),
    ),
    StoreFormStatus.ready => _form(),
  };

  Widget _form() {
    final errors = _controller.errors;
    final store = _controller.store;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_controller.saveError != null) ...[
            KymBanner(message: _controller.saveError!),
            const SizedBox(height: 16),
          ],
          KymTextField(
            label: 'Nome *',
            controller: _controller.name,
            textInputAction: TextInputAction.next,
            textCapitalization: TextCapitalization.words,
            errorText: errors[StoreField.name],
          ),
          const SizedBox(height: 16),
          KymTextField(
            label: 'Código',
            controller: _controller.code,
            hintText: 'Ex.: LJ-004',
            autocorrect: false,
            textInputAction: TextInputAction.next,
            textCapitalization: TextCapitalization.characters,
            errorText: errors[StoreField.code],
          ),
          const SizedBox(height: 16),
          KymTextField(
            label: 'Endereço',
            controller: _controller.address,
            keyboardType: TextInputType.streetAddress,
            textInputAction: TextInputAction.next,
            textCapitalization: TextCapitalization.words,
          ),
          const SizedBox(height: 16),
          KymTextField(
            label: 'Cidade',
            controller: _controller.city,
            textInputAction: TextInputAction.next,
            textCapitalization: TextCapitalization.words,
          ),
          const SizedBox(height: 24),
          Semantics(
            header: true,
            child: const Text(
              'Localização no mapa',
              style: AppTextStyles.cardTitle,
            ),
          ),
          const SizedBox(height: 4),
          Text(storeCoordinatesHint, style: AppTextStyles.metadata),
          const SizedBox(height: 12),
          KymTextField(
            label: 'Latitude',
            controller: _controller.latitude,
            hintText: 'Ex.: -8,0631',
            keyboardType: const TextInputType.numberWithOptions(
              signed: true,
              decimal: true,
            ),
            textInputAction: TextInputAction.next,
            errorText: errors[StoreField.latitude],
          ),
          const SizedBox(height: 16),
          KymTextField(
            label: 'Longitude',
            controller: _controller.longitude,
            hintText: 'Ex.: -34,8711',
            keyboardType: const TextInputType.numberWithOptions(
              signed: true,
              decimal: true,
            ),
            textInputAction: TextInputAction.done,
            errorText: errors[StoreField.longitude],
            onFieldSubmitted: (_) => _save(),
          ),
          if (store != null) ...[
            const SizedBox(height: 32),
            const Divider(height: 1, color: AppColors.border),
            const SizedBox(height: 20),
            Semantics(
              header: true,
              child: const Text('Situação', style: AppTextStyles.cardTitle),
            ),
            const SizedBox(height: 4),
            Text(
              store.active
                  ? 'Ativa: aparece para os técnicos e lojistas atribuídos.'
                  : 'Inativa: não aparece para técnicos e lojistas.',
              style: AppTextStyles.body,
            ),
            const SizedBox(height: 12),
            KymButton(
              label: store.active ? deactivateStoreLabel : reactivateStoreLabel,
              variant: store.active
                  ? KymButtonVariant.destructive
                  : KymButtonVariant.secondary,
              isLoading: _controller.isChangingActive,
              onPressed: () => _toggleActive(store),
            ),
          ],
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.text,
    required this.action,
    this.isError = false,
  });

  final String text;
  final Widget action;
  final bool isError;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      if (isError)
        KymBanner(message: text)
      else
        Text(
          text,
          textAlign: TextAlign.center,
          style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
        ),
      const SizedBox(height: 16),
      action,
    ],
  );
}
