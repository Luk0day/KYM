import 'package:flutter/material.dart';
import 'package:signature/signature.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../shared/presenter/widgets/kym_back_link.dart';
import '../../../../shared/presenter/widgets/kym_banner.dart';
import '../../../../shared/presenter/widgets/kym_button.dart';
import '../../../../shared/presenter/widgets/kym_text_field.dart';
import '../../domain/entities/maintenance_record.dart';
import '../../domain/errors/signature_failure.dart';
import '../../domain/rules/signature_rules.dart';
import '../controllers/signature_capture_controller.dart';

const String signatureTitle = 'Assinatura';
const String signatureSubtitle = 'Passe o aparelho para o responsável da loja';
const String signerNameLabel = 'Nome do responsável';
const String signerNameHint = 'Nome de quem recebe o serviço';
const String signerNameError =
    'Digite o nome do responsável, com ao menos '
    '${SignatureRules.minNameLength} letras.';
const String signaturePadTitle = 'Assinatura digital';
const String signaturePadHint = 'Assine com o dedo nesta área';
const String signaturePadLabel = 'Quadro de assinatura';
const String signaturePadMissing =
    'Peça ao responsável para assinar no quadro.';
const String signaturePadReset =
    'O quadro foi limpo porque a tela girou. Peça para assinar de novo.';
const String signatureClearLabel = 'Limpar';
const String confirmSignatureLabel = 'Confirmar assinatura';
const String signatureSyncNote =
    'A assinatura sobe para a gestão na próxima sincronização.';
const String signatureNotFoundMessage =
    'Ordem não encontrada. Ela pode ter sido removida ou não estar mais '
    'atribuída a você.';
const String signatureLoadErrorMessage =
    'Não foi possível carregar a ordem. Tente novamente.';

String signatureFailureMessage(SignatureFailure failure) => switch (failure) {
  SignatureFailure.invalid => signerNameError,
  SignatureFailure.notAllowed =>
    'Só o técnico da ordem coleta a assinatura, e só antes de ela ser '
        'encerrada.',
  SignatureFailure.notReady =>
    'Ainda falta concluir o registro. Volte e confira o checklist e as fotos.',
  SignatureFailure.alreadySent =>
    'A assinatura desta ordem já foi enviada e não pode ser trocada.',
  SignatureFailure.sending =>
    'A assinatura está sendo enviada agora e não pode ser trocada. Se o envio '
        'falhar, tente de novo.',
  SignatureFailure.storage =>
    'Não foi possível salvar a assinatura no aparelho. Tente de novo.',
};

String signatureSentMessage(String signer) =>
    'Assinatura de $signer já enviada. Ela não pode ser trocada.';

/// O desenho não chegou ao servidor (B39): só ele é coletado de novo.
String signatureRedrawMessage(String signer) =>
    'O desenho da assinatura de $signer não chegou ao servidor. Peça para '
    '$signer assinar de novo no quadro.';

String _twoDigits(int value) => value.toString().padLeft(2, '0');

String _clock(DateTime at) {
  final local = at.toLocal();
  return '${_twoDigits(local.hour)}:${_twoDigits(local.minute)}';
}

/// Duração da execução, como no Figma ("46 min", "1 h 05 min").
String formatElapsed(Duration elapsed) {
  final minutes = elapsed.inMinutes < 0 ? 0 : elapsed.inMinutes;
  if (minutes < 60) return '$minutes min';
  return '${minutes ~/ 60} h ${_twoDigits(minutes % 60)} min';
}

/// Tela "Assinatura do Responsável" do Figma (B39). O técnico passa o
/// aparelho; o responsável confere o resumo, digita o nome e assina.
class SignatureCapturePage extends StatefulWidget {
  const SignatureCapturePage({
    super.key,
    required this.orderId,
    required this.controller,
    required this.onBack,
    required this.onSaved,
    this.clock = DateTime.now,
  });

  final String orderId;
  final SignatureCaptureController controller;
  final VoidCallback onBack;

  /// Assinatura gravada: volta ao registro.
  final VoidCallback onSaved;

  /// Relógio para o tempo de execução, injetável nos testes.
  final DateTime Function() clock;

  @override
  State<SignatureCapturePage> createState() => _SignatureCapturePageState();
}

class _SignatureCapturePageState extends State<SignatureCapturePage> {
  SignatureCaptureController get _controller => widget.controller;
  double? _padWidth;

  @override
  void initState() {
    super.initState();
    _controller.load(widget.orderId);
  }

  Future<void> _confirm() async {
    FocusScope.of(context).unfocus();
    final ok = await _controller.confirm();
    if (ok && mounted) widget.onSaved();
  }

  void _onPadWidth(double width) {
    final previous = _padWidth;
    _padWidth = width;
    if (previous != null && previous != width) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _controller.onPadResized();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => ListenableBuilder(
            listenable: _controller,
            builder: (context, _) {
              final record = _controller.record;
              final ready =
                  _controller.status == SignatureCaptureStatus.ready &&
                  record != null;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 20, 0),
                    child: KymBackLink(
                      label: 'Registro',
                      onPressed: widget.onBack,
                    ),
                  ),
                  Expanded(child: _body(record)),
                  if (ready &&
                      !_controller.alreadySent &&
                      _controller.readOnlyReason == null)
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
    );
  }

  Widget _body(MaintenanceRecord? record) => switch (_controller.status) {
    SignatureCaptureStatus.loading => const Center(
      child: CircularProgressIndicator(semanticsLabel: 'Carregando a ordem'),
    ),
    SignatureCaptureStatus.notFound => _Message(
      text: signatureNotFoundMessage,
      action: KymButton(label: 'Voltar', onPressed: widget.onBack),
    ),
    SignatureCaptureStatus.error => _Message(
      text: signatureLoadErrorMessage,
      isError: true,
      action: KymButton(
        label: 'Tentar novamente',
        onPressed: _controller.retry,
      ),
    ),
    SignatureCaptureStatus.ready => _content(record!),
  };

  Widget _content(MaintenanceRecord record) {
    final signature = _controller.signature;
    final failure = _controller.failure;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: const Text(signatureTitle, style: AppTextStyles.screenTitle),
          ),
          const SizedBox(height: 4),
          Text(
            signatureSubtitle,
            style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 12),
          const Divider(height: 1, color: AppColors.border),
          const SizedBox(height: 16),
          _SummaryCard(record: record, now: widget.clock()),
          const SizedBox(height: 24),
          if (_controller.alreadySent && signature != null)
            KymBanner(
              message: signatureSentMessage(signature.signerName),
              type: KymBannerType.success,
            )
          else if (_controller.readOnlyReason != null)
            // Gestor, ordem de outro técnico ou encerrada: não adianta mostrar
            // o formulário para a pessoa só descobrir ao confirmar.
            KymBanner(
              message: signatureFailureMessage(SignatureFailure.notAllowed),
            )
          else ...[
            if (_controller.needsRedraw && signature != null) ...[
              KymBanner(message: signatureRedrawMessage(signature.signerName)),
              const SizedBox(height: 16),
            ],
            _SignerField(controller: _controller),
            const SizedBox(height: 24),
            _PadSection(controller: _controller, onWidth: _onPadWidth),
            if (failure != null) ...[
              const SizedBox(height: 16),
              KymBanner(message: signatureFailureMessage(failure)),
            ],
          ],
        ],
      ),
    );
  }

  Widget _footer() => DecoratedBox(
    decoration: const BoxDecoration(color: AppColors.bg),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KymButton(
            label: confirmSignatureLabel,
            leading: const Icon(Icons.draw_outlined, size: 20),
            isLoading: _controller.saving,
            onPressed: _confirm,
          ),
          const SizedBox(height: 8),
          const Flexible(
            child: SingleChildScrollView(
              child: Text(
                signatureSyncNote,
                textAlign: TextAlign.center,
                style: AppTextStyles.caption,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Cartão "Resumo da manutenção" do Figma: equipamento, loja, checklist,
/// fotos e o tempo de execução.
class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.record, required this.now});

  final MaintenanceRecord record;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final total = record.checklist.length;
    final photos = record.photoCount;
    final started = record.order.startedAt;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: record.equipmentName,
                  style: AppTextStyles.cardTitle,
                ),
                TextSpan(
                  text: ' · ${record.storeName}',
                  style: AppTextStyles.metadata,
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _InfoPill(
                icon: Icons.check_circle_outline,
                label: total == 0
                    ? 'Sem checklist'
                    : '${record.doneCount} de $total itens',
              ),
              _InfoPill(
                icon: Icons.photo_camera_outlined,
                label: photos == 1 ? '1 foto' : '$photos fotos',
              ),
            ],
          ),
          if (started != null) ...[
            const SizedBox(height: 12),
            const Divider(height: 1, color: AppColors.border),
            const SizedBox(height: 12),
            Row(
              children: [
                const ExcludeSemantics(
                  child: Icon(
                    Icons.schedule,
                    size: 16,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Início ${_clock(started)}',
                    style: AppTextStyles.metadata.copyWith(
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _InfoPill(
                  label: formatElapsed(now.difference(started)),
                  semanticsLabel:
                      'Em execução há ${formatElapsed(now.difference(started))}',
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _InfoPill extends StatelessWidget {
  const _InfoPill({required this.label, this.icon, this.semanticsLabel});

  final String label;
  final IconData? icon;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) => Semantics(
    label: semanticsLabel,
    excludeSemantics: semanticsLabel != null,
    child: Container(
      constraints: const BoxConstraints(minHeight: 26),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.equipmentTileBg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            ExcludeSemantics(
              child: Icon(icon, size: 14, color: AppColors.textPrimary),
            ),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              style: AppTextStyles.caption.copyWith(
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _SignerField extends StatelessWidget {
  const _SignerField({required this.controller});

  final SignatureCaptureController controller;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        header: true,
        child: const Text(signerNameLabel, style: AppTextStyles.sectionTitle),
      ),
      const SizedBox(height: 8),
      KymTextField(
        label: signerNameLabel,
        hideLabel: true,
        hintText: signerNameHint,
        controller: controller.name,
        // Ao refazer só o desenho, o nome é o que já está no servidor.
        enabled: !controller.saving && !controller.needsRedraw,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        autofillHints: const [AutofillHints.name],
        errorText: controller.nameError ? signerNameError : null,
        suffixIcon: controller.nameValid
            ? const ExcludeSemantics(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: CircleAvatar(
                    radius: 14,
                    backgroundColor: AppColors.doneBg,
                    child: Icon(
                      Icons.check_circle_outline,
                      size: 18,
                      color: AppColors.doneFg,
                    ),
                  ),
                ),
              )
            : null,
      ),
    ],
  );
}

class _PadSection extends StatelessWidget {
  const _PadSection({required this.controller, required this.onWidth});

  final SignatureCaptureController controller;
  final ValueChanged<double> onWidth;

  @override
  Widget build(BuildContext context) {
    final missing = controller.drawingMissing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: const Text(
                  signaturePadTitle,
                  style: AppTextStyles.sectionTitle,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: controller.hasDrawing && !controller.saving
                  ? controller.clearPad
                  : null,
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text(signatureClearLabel),
            ),
          ],
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, box) {
            onWidth(box.maxWidth);
            return Semantics(
              label: signaturePadLabel,
              value: controller.hasDrawing ? 'Assinado' : 'Vazio',
              child: Container(
                height: 180,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(AppTheme.radius),
                  border: Border.all(
                    color: missing ? AppColors.accent : AppColors.border,
                  ),
                ),
                child: Stack(
                  children: [
                    const Positioned(
                      left: 24,
                      right: 24,
                      bottom: 44,
                      child: Divider(height: 1, color: AppColors.border),
                    ),
                    Positioned.fill(
                      child: Signature(
                        controller: controller.pad,
                        backgroundColor: Colors.transparent,
                        placeholder: const _PadPlaceholder(),
                      ),
                    ),
                    Positioned(
                      right: 12,
                      bottom: 12,
                      child: IgnorePointer(
                        child: ExcludeSemantics(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.pendingBg,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'Toque seguro',
                              style: AppTextStyles.caption.copyWith(
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        if (controller.padReset || missing) ...[
          const SizedBox(height: 8),
          Semantics(
            liveRegion: true,
            child: Text(
              controller.padReset ? signaturePadReset : signaturePadMissing,
              style: AppTextStyles.metadata.copyWith(
                color: missing ? AppColors.accent : AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _PadPlaceholder extends StatelessWidget {
  const _PadPlaceholder();

  @override
  Widget build(BuildContext context) => const IgnorePointer(
    child: ExcludeSemantics(
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.draw_outlined, size: 28, color: AppColors.inactive),
            SizedBox(height: 6),
            Text(signaturePadHint, style: AppTextStyles.metadata),
          ],
        ),
      ),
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
