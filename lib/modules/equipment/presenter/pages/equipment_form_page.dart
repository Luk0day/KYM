import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../shared/presenter/widgets/kym_banner.dart';
import '../../../../shared/presenter/widgets/kym_button.dart';
import '../../../../shared/presenter/widgets/kym_date_field.dart';
import '../../../../shared/presenter/widgets/kym_form_scaffold.dart';
import '../../../../shared/presenter/widgets/kym_select_field.dart';
import '../../../../shared/presenter/widgets/kym_text_field.dart';
import '../../domain/entities/equipment.dart';
import '../../domain/entities/equipment_category.dart';
import '../../domain/entities/equipment_status.dart';
import '../../domain/rules/equipment_rules.dart';
import '../controllers/equipment_form_controller.dart';
import '../utils/equipment_form_messages.dart';
import '../utils/equipment_messages.dart';

/// Cadastro e edição de equipamento (B29), só para o gestor. Com
/// [equipmentId] edita; senão cria na loja [storeId].
class EquipmentFormPage extends StatefulWidget {
  const EquipmentFormPage({
    super.key,
    required this.controller,
    required this.onBack,
    required this.onSaved,
    this.equipmentId,
    this.storeId,
    this.clock = DateTime.now,
  }) : assert(equipmentId != null || storeId != null);

  final String? equipmentId;
  final String? storeId;
  final EquipmentFormController controller;
  final VoidCallback onBack;
  final ValueChanged<Equipment> onSaved;

  /// Limite do seletor de data (hoje), injetável nos testes.
  final DateTime Function() clock;

  @override
  State<EquipmentFormPage> createState() => _EquipmentFormPageState();
}

class _EquipmentFormPageState extends State<EquipmentFormPage> {
  EquipmentFormController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _controller.load(equipmentId: widget.equipmentId, storeId: widget.storeId);
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    final saved = await _controller.save();
    if (saved == null || !mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text(equipmentSavedMessage)));
    widget.onSaved(saved);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final ready = _controller.status == EquipmentFormStatus.ready;
        return KymFormScaffold(
          backLabel: _controller.storeName ?? 'Voltar',
          onBack: widget.onBack,
          title: _controller.isEditing
              ? equipmentFormEditTitle
              : equipmentFormNewTitle,
          subtitle: ready ? _controller.storeName : null,
          hasUnsavedChanges: ready && _controller.isDirty,
          body: _body(),
          footer: ready
              ? KymButton(
                  label: equipmentFormSaveLabel,
                  isLoading: _controller.isSaving,
                  onPressed: _save,
                )
              : null,
        );
      },
    );
  }

  Widget _body() => switch (_controller.status) {
    EquipmentFormStatus.loading => const Center(
      child: CircularProgressIndicator(
        semanticsLabel: 'Carregando equipamento',
      ),
    ),
    EquipmentFormStatus.notFound => _Message(
      text: equipmentFormNotFound,
      action: KymButton(label: 'Voltar', onPressed: widget.onBack),
    ),
    EquipmentFormStatus.error => _Message(
      text: equipmentFormLoadError,
      isError: true,
      action: KymButton(
        label: 'Tentar novamente',
        onPressed: _controller.retry,
      ),
    ),
    EquipmentFormStatus.ready => _form(),
  };

  Widget _form() {
    final errors = _controller.errors;
    final today = widget.clock();
    final legacy = _controller.legacyCategory;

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
            hintText: 'Ex.: Freezer Horizontal',
            textInputAction: TextInputAction.next,
            textCapitalization: TextCapitalization.sentences,
            errorText: errors[EquipmentField.name],
          ),
          const SizedBox(height: 16),
          KymSelectField<EquipmentCategory>(
            label: 'Categoria',
            hintText: legacy == null ? 'Escolher categoria' : 'Atual: $legacy',
            value: _controller.category,
            onChanged: _controller.selectCategory,
            options: [
              for (final c in EquipmentCategory.values)
                KymSelectOption(c, equipmentCategoryLabel(c)),
            ],
          ),
          const SizedBox(height: 16),
          KymTextField(
            label: 'Marca',
            controller: _controller.brand,
            textInputAction: TextInputAction.next,
            textCapitalization: TextCapitalization.words,
          ),
          const SizedBox(height: 16),
          KymTextField(
            label: 'Modelo',
            controller: _controller.model,
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 16),
          KymTextField(
            label: 'Nº de série',
            controller: _controller.serialNumber,
            autocorrect: false,
            textInputAction: TextInputAction.next,
            textCapitalization: TextCapitalization.characters,
          ),
          const SizedBox(height: 16),
          KymDateField(
            label: 'Instalação',
            value: _controller.installedAt,
            onChanged: _controller.selectInstalledAt,
            firstDate: DateTime(1990),
            lastDate: DateTime(today.year, today.month, today.day),
            errorText: errors[EquipmentField.installedAt],
          ),
          const SizedBox(height: 16),
          KymSelectField<EquipmentStatus>(
            label: 'Status',
            value: _controller.equipmentStatus,
            onChanged: _controller.selectStatus,
            options: [
              for (final s in EquipmentStatus.values)
                KymSelectOption(s, equipmentStatusLabel(s)),
            ],
          ),
          const SizedBox(height: 16),
          KymTextField(
            label: 'Observações',
            controller: _controller.notes,
            maxLines: null,
            minLines: 3,
            keyboardType: TextInputType.multiline,
            textCapitalization: TextCapitalization.sentences,
          ),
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
