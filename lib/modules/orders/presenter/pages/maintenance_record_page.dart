import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../shared/presenter/widgets/kym_back_link.dart';
import '../../../../shared/presenter/widgets/kym_banner.dart';
import '../../../../shared/presenter/widgets/kym_button.dart';
import '../../../../shared/presenter/widgets/kym_text_field.dart';
import '../../../equipment/presenter/utils/equipment_messages.dart';
import '../../../photos/presenter/controllers/order_photos_controller.dart';
import '../../../photos/presenter/widgets/order_photos_section.dart';
import '../../domain/entities/maintenance_record.dart';
import '../../domain/errors/signature_failure.dart';
import '../../domain/rules/maintenance_record_rules.dart';
import '../controllers/maintenance_record_controller.dart';

const String concludeLabel = 'Concluir e coletar assinatura';
const String checklistPreparingMessage = 'Preparando o checklist…';
const String checklistStartFailedMessage =
    'Não foi possível preparar o checklist.';
const String checklistFromServerMessage =
    'Esta ordem foi iniciada em outro aparelho. O checklist aparece aqui '
    'depois da sincronização.';
const String checklistReadOnlyMessage =
    'O checklist aparece quando o técnico inicia a ordem.';
const String recordNotFoundMessage =
    'Ordem não encontrada. Ela pode ter sido removida ou não estar mais '
    'atribuída a você.';
const String recordLoadErrorMessage =
    'Não foi possível carregar a ordem. Tente novamente.';
const String recordSaveErrorMessage =
    'Não foi possível salvar a última alteração no aparelho. Tente de novo.';
String signatureCollectedMessage(String signer) =>
    'Assinatura de $signer coletada.';
String signatureRedrawHint(String signer) =>
    'O desenho da assinatura de $signer não chegou ao servidor. Toque em '
    '"$concludeLabel" para coletá-lo de novo.';
const String signatureUnavailableMessage =
    'Tudo pronto. A coleta de assinatura ainda não está disponível no app.';

String readOnlyMessage(ReadOnlyReason reason) => switch (reason) {
  ReadOnlyReason.notAssignee =>
    'Somente leitura: esta ordem está atribuída a outro técnico.',
  ReadOnlyReason.notTechnician =>
    'Somente leitura: o registro é feito pelo técnico da ordem.',
  ReadOnlyReason.closed => 'Somente leitura: esta ordem já foi encerrada.',
  ReadOnlyReason.signed =>
    'Somente leitura: o responsável já assinou este registro. Para corrigir '
        'algo antes do envio, descarte a assinatura e colete de novo.',
};

const String discardSignatureLabel = 'Descartar assinatura';

String discardSignatureFailureMessage(SignatureFailure failure) =>
    switch (failure) {
      SignatureFailure.alreadySent =>
        'A assinatura já foi enviada e não pode mais ser descartada.',
      SignatureFailure.sending =>
        'A assinatura está sendo enviada agora. Se o envio falhar, tente de '
            'novo.',
      _ => 'Não foi possível descartar a assinatura. Tente de novo.',
    };

String completionRequirementMessage(CompletionRequirement r) => switch (r) {
  CompletionRequirement.checklistOrNotes =>
    'Marque todos os itens do checklist ou explique nas observações o que '
        'não se aplica.',
  CompletionRequirement.photo => 'Adicione ao menos uma foto do serviço.',
};

/// Tela 9 (esboço c): o técnico marca o checklist, escreve observações e
/// anexa fotos, de pé e com uma mão. O botão de concluir fica fixo no rodapé.
class MaintenanceRecordPage extends StatefulWidget {
  const MaintenanceRecordPage({
    super.key,
    required this.orderId,
    required this.controller,
    required this.onBack,
    this.backLabel = 'Voltar',
    this.onConclude,
    this.photosController,
    this.clock = DateTime.now,
  });

  /// Nome da tela de origem no link de voltar ("‹ Agenda").
  final String backLabel;

  final String orderId;
  final MaintenanceRecordController controller;
  final VoidCallback onBack;

  /// Segue para a assinatura (B39). Nulo deixa o botão desabilitado.
  final VoidCallback? onConclude;

  /// Câmera e grade de fotos (B38). Sem ele, a seção só mostra quantas há.
  final OrderPhotosController? photosController;

  /// Relógio para "Hoje" e "Amanhã" no cabeçalho, injetável nos testes.
  final DateTime Function() clock;

  @override
  State<MaintenanceRecordPage> createState() => _MaintenanceRecordPageState();
}

class _MaintenanceRecordPageState extends State<MaintenanceRecordPage> {
  MaintenanceRecordController get _controller => widget.controller;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _controller.load(widget.orderId);
    widget.photosController?.load(widget.orderId);
  }

  /// Sair grava o rascunho e o leva à fila antes de voltar.
  Future<void> _leave() async {
    if (_leaving) return;
    _leaving = true;
    await _controller.flush();
    if (mounted) widget.onBack();
  }

  Future<void> _conclude() async {
    await _controller.flush();
    widget.onConclude?.call();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) => ListenableBuilder(
              listenable: _controller,
              builder: (context, _) {
                final record = _controller.record;
                final ready =
                    _controller.status == MaintenanceRecordStatus.ready &&
                    record != null;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 20, 0),
                      child: KymBackLink(
                        label: widget.backLabel,
                        onPressed: _leave,
                      ),
                    ),
                    Expanded(child: _body(record)),
                    // Assinado: o rodapé fica, com quem assinou e o caminho para
                    // concluir.
                    if (ready &&
                        (!_controller.isReadOnly ||
                            _controller.readOnlyReason ==
                                ReadOnlyReason.signed))
                      // Em paisagem ou com fonte grande, o rodapé não toma a
                      // tela: o aviso rola e o botão fica sempre visível.
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: box.maxHeight * 0.5,
                        ),
                        child: _footer(),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(MaintenanceRecord? record) => switch (_controller.status) {
    MaintenanceRecordStatus.loading => const Center(
      child: CircularProgressIndicator(semanticsLabel: 'Carregando a ordem'),
    ),
    MaintenanceRecordStatus.notFound => _Message(
      text: recordNotFoundMessage,
      action: KymButton(label: 'Voltar', onPressed: _leave),
    ),
    MaintenanceRecordStatus.error => _Message(
      text: recordLoadErrorMessage,
      isError: true,
      action: KymButton(
        label: 'Tentar novamente',
        onPressed: _controller.retry,
      ),
    ),
    MaintenanceRecordStatus.ready => _content(record!),
  };

  Widget _content(MaintenanceRecord record) {
    final readOnly = _controller.readOnlyReason;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(0, 0, 0, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Header(record: record, now: widget.clock()),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (readOnly != null) ...[
                  _Notice(text: readOnlyMessage(readOnly)),
                  if (_controller.canDiscardSignature) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: _controller.discardSignature,
                        icon: const Icon(Icons.undo_rounded, size: 20),
                        label: const Text(discardSignatureLabel),
                      ),
                    ),
                  ],
                  if (_controller.discardFailure case final failure?) ...[
                    const SizedBox(height: 8),
                    KymBanner(
                      message: discardSignatureFailureMessage(failure),
                    ),
                  ],
                  const SizedBox(height: 16),
                ],
                if (_controller.actionFailed) ...[
                  const KymBanner(message: recordSaveErrorMessage),
                  const SizedBox(height: 16),
                ],
                _ChecklistSection(
                  record: record,
                  enabled: readOnly == null,
                  onToggle: _controller.toggle,
                  startFailed: _controller.startFailed,
                  onRetryStart: _controller.retryStart,
                ),
                const SizedBox(height: 28),
                _SectionTitle(title: 'Observações'),
                const SizedBox(height: 8),
                KymTextField(
                  label: 'Observações do serviço',
                  hideLabel: true,
                  hintText:
                      'O que foi feito, peças trocadas, o que não se aplica…',
                  controller: _controller.notes,
                  enabled: readOnly == null,
                  maxLines: null,
                  minLines: 4,
                  keyboardType: TextInputType.multiline,
                  textCapitalization: TextCapitalization.sentences,
                  helperText: readOnly == null
                      ? 'Salvo no aparelho enquanto você digita.'
                      : null,
                ),
                const SizedBox(height: 28),
                _PhotosSection(
                  count: record.photoCount,
                  enabled: readOnly == null,
                  controller: widget.photosController,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _footer() {
    final missing = _controller.missingForCompletion;
    final canConclude = missing.isEmpty && widget.onConclude != null;
    final signature = _controller.signature;
    final hints = missing.isEmpty
        ? [
            if (widget.onConclude == null) signatureUnavailableMessage,
            if (widget.onConclude != null && signature != null)
              signature.needsRedraw
                  ? signatureRedrawHint(signature.signerName)
                  : signatureCollectedMessage(signature.signerName),
          ]
        : missing.map(completionRequirementMessage).toList();

    return DecoratedBox(
      decoration: const BoxDecoration(
        color: AppColors.bg,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (hints.isNotEmpty) ...[
              Flexible(
                child: SingleChildScrollView(
                  child: Semantics(
                    liveRegion: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final hint in hints)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(hint, style: AppTextStyles.metadata),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
            KymButton(
              label: concludeLabel,
              leading: const Icon(Icons.draw_outlined, size: 20),
              onPressed: canConclude ? _conclude : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.record, required this.now});

  final MaintenanceRecord record;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final order = record.order;
    final scheduled = order.scheduledFor;
    final started = order.startedAt;
    final when = started != null
        ? 'Iniciada ${formatWhen(started, now)}'
        : scheduled != null
        ? 'Agendada ${formatWhen(scheduled, now)}'
        : 'Sem data';
    final description = order.description?.trim() ?? '';

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(record.equipmentName, style: AppTextStyles.screenTitle),
          ),
          const SizedBox(height: 4),
          Text(record.storeName, style: AppTextStyles.body),
          const SizedBox(height: 2),
          Text(
            '${orderTypeLabel(order.type)} · $when',
            style: AppTextStyles.metadata,
          ),
          if (description.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(description, style: AppTextStyles.body),
          ],
          const SizedBox(height: 12),
          const Divider(height: 1, color: AppColors.border),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Row(
      children: [
        Expanded(child: Text(title, style: AppTextStyles.sectionTitle)),
        if (trailing != null) Text(trailing!, style: AppTextStyles.statusLabel),
      ],
    ),
  );
}

class _ChecklistSection extends StatelessWidget {
  const _ChecklistSection({
    required this.record,
    required this.enabled,
    required this.onToggle,
    required this.startFailed,
    required this.onRetryStart,
  });

  final MaintenanceRecord record;
  final bool enabled;
  final Future<void> Function(String itemId, bool done) onToggle;
  final bool startFailed;
  final VoidCallback onRetryStart;

  /// Por que ainda não há itens.
  String get _emptyMessage {
    if (!enabled) return checklistReadOnlyMessage;
    if (startFailed) return checklistStartFailedMessage;
    return MaintenanceRecordRules.needsStart(record.order)
        ? checklistPreparingMessage
        : checklistFromServerMessage;
  }

  @override
  Widget build(BuildContext context) {
    final items = record.checklist;
    final total = items.length;
    final done = record.doneCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionTitle(
          title: 'Checklist',
          trailing: total == 0 ? null : '$done de $total',
        ),
        if (total > 0) ...[
          const SizedBox(height: 8),
          Semantics(
            label: 'Progresso do checklist',
            value: '$done de $total itens marcados',
            excludeSemantics: true,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: done / total,
                minHeight: 6,
                color: AppColors.primary,
                backgroundColor: AppColors.inactive,
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (items.isEmpty) ...[
          Text(
            _emptyMessage,
            style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
          ),
          if (enabled && startFailed) ...[
            const SizedBox(height: 12),
            KymButton(
              label: 'Tentar de novo',
              variant: KymButtonVariant.secondary,
              onPressed: onRetryStart,
            ),
          ],
        ] else
          Material(
            color: AppColors.surface,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radius),
              side: const BorderSide(color: AppColors.border),
            ),
            child: Column(
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) const Divider(height: 1, color: AppColors.border),
                  CheckboxListTile(
                    value: items[i].done,
                    onChanged: enabled
                        ? (v) => onToggle(items[i].id, v ?? false)
                        : null,
                    activeColor: AppColors.primary,
                    controlAffinity: ListTileControlAffinity.leading,
                    // Linha inteira tocável e alta, para usar com o polegar.
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    title: Text(
                      items[i].description,
                      style: AppTextStyles.body.copyWith(
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _PhotosSection extends StatelessWidget {
  const _PhotosSection({
    required this.count,
    required this.enabled,
    required this.controller,
  });

  final int count;
  final bool enabled;
  final OrderPhotosController? controller;

  @override
  Widget build(BuildContext context) {
    final photos = controller;
    if (photos != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionTitle(title: 'Fotos'),
          const SizedBox(height: 8),
          OrderPhotosSection(controller: photos, enabled: enabled),
        ],
      );
    }
    final label = switch (count) {
      0 => 'Nenhuma foto ainda.',
      1 => '1 foto guardada no aparelho.',
      _ => '$count fotos guardadas no aparelho.',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionTitle(title: 'Fotos'),
        const SizedBox(height: 8),
        Text(label, style: AppTextStyles.body),
      ],
    );
  }
}

/// Aviso neutro (não é erro): por que a tela não aceita edição.
class _Notice extends StatelessWidget {
  const _Notice({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.pendingBg,
      borderRadius: BorderRadius.circular(AppTheme.radius),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const ExcludeSemantics(
          child: Icon(
            Icons.visibility_outlined,
            size: 20,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(child: Text(text, style: AppTextStyles.body)),
      ],
    ),
  );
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
