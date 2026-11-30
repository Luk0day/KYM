import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../shared/presenter/widgets/kym_back_link.dart';
import '../../../../shared/presenter/widgets/kym_banner.dart';
import '../../../../shared/presenter/widgets/kym_button.dart';
import '../../../../shared/presenter/widgets/kym_chip.dart';
import '../../../../shared/presenter/widgets/kym_qr_card.dart';
import '../../domain/entities/qr_label.dart';
import '../../domain/entities/store_qr_sheet.dart';
import '../controllers/store_qr_codes_controller.dart';

const String storeQrNotFoundMessage =
    'Loja não encontrada. Ela pode ter sido removida.';
const String storeQrLoadErrorMessage =
    'Não foi possível carregar os QR Codes. Tente novamente.';

/// QR da loja e, abaixo, os QR de todos os equipamentos dela.
class StoreQrCodesPage extends StatefulWidget {
  const StoreQrCodesPage({
    super.key,
    required this.storeId,
    required this.controller,
    required this.onBack,
  });

  final String storeId;
  final StoreQrCodesController controller;
  final VoidCallback onBack;

  @override
  State<StoreQrCodesPage> createState() => _StoreQrCodesPageState();
}

class _StoreQrCodesPageState extends State<StoreQrCodesPage> {
  @override
  void initState() {
    super.initState();
    widget.controller.load(widget.storeId);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 20, 0),
                child: KymBackLink(
                  label: 'QR Codes',
                  onPressed: widget.onBack,
                ),
              ),
              Expanded(child: _body()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body() {
    final controller = widget.controller;
    switch (controller.status) {
      case StoreQrCodesStatus.loading:
        return const Center(
          child: CircularProgressIndicator(
            semanticsLabel: 'Carregando QR Codes',
          ),
        );
      case StoreQrCodesStatus.notFound:
        return _Message(
          text: storeQrNotFoundMessage,
          action: KymButton(label: 'Voltar', onPressed: widget.onBack),
        );
      case StoreQrCodesStatus.error:
        return _Message(
          text: storeQrLoadErrorMessage,
          action: KymButton(
            label: 'Tentar novamente',
            onPressed: controller.retry,
          ),
        );
      case StoreQrCodesStatus.ready:
        return _Sheet(sheet: controller.sheet!);
    }
  }
}

class _Sheet extends StatelessWidget {
  const _Sheet({required this.sheet});

  final StoreQrSheet sheet;

  void _enlarge(BuildContext context, QrLabel label) {
    showDialog<void>(
      context: context,
      builder: (context) => _EnlargedQr(label: label),
    );
  }

  Widget _card(BuildContext context, QrLabel label, {double size = 140}) =>
      KymQrCard(
        type: label.type,
        name: label.name,
        code: label.code,
        content: label.content,
        qrSize: size,
        onTap: () => _enlarge(context, label),
      );

  @override
  Widget build(BuildContext context) {
    final equipment = sheet.equipment;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        Semantics(
          header: true,
          child: Text(sheet.store.name, style: AppTextStyles.screenTitle),
        ),
        if (!sheet.storeActive) ...[
          const SizedBox(height: 8),
          const Align(
            alignment: Alignment.centerLeft,
            child: KymChip(label: 'Inativa', tone: KymChipTone.neutral),
          ),
        ],
        const SizedBox(height: 4),
        const Text(
          'Toque num QR Code para ampliar.',
          style: AppTextStyles.metadata,
        ),
        const SizedBox(height: 16),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: _card(context, sheet.store, size: 180),
          ),
        ),
        const SizedBox(height: 24),
        Semantics(
          header: true,
          child: Text(
            equipment.isEmpty
                ? 'Equipamentos'
                : 'Equipamentos (${equipment.length})',
            style: AppTextStyles.sectionTitle,
          ),
        ),
        const SizedBox(height: 12),
        if (equipment.isEmpty)
          const Text(
            'Esta loja ainda não tem equipamentos cadastrados.',
            style: AppTextStyles.metadata,
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              // Duas colunas no celular em retrato; mais em telas largas.
              final columns = (constraints.maxWidth / 180).floor().clamp(1, 4);
              const gap = 12.0;
              final width =
                  (constraints.maxWidth - gap * (columns - 1)) / columns;
              final qrSize = (width - 28).clamp(80.0, 160.0);
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final label in equipment)
                    SizedBox(
                      width: width,
                      child: _card(context, label, size: qrSize),
                    ),
                ],
              );
            },
          ),
      ],
    );
  }
}

class _EnlargedQr extends StatelessWidget {
  const _EnlargedQr({required this.label});

  final QrLabel label;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final qrSize = (size.shortestSide * 0.75).clamp(160.0, 420.0);
    final code = label.code;

    return Dialog(
      backgroundColor: AppColors.surface,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            KymQrImage(
              content: label.content,
              size: qrSize,
              semanticsLabel: KymQrCard.semanticsLabelFor(
                label.type,
                label.name,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              label.name,
              style: AppTextStyles.sectionTitle,
              textAlign: TextAlign.center,
            ),
            if (code != null && code.isNotEmpty)
              Text(
                code,
                style: AppTextStyles.metadata,
                textAlign: TextAlign.center,
              ),
            const SizedBox(height: 16),
            KymButton(
              label: 'Fechar',
              variant: KymButtonVariant.secondary,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, required this.action});

  final String text;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [KymBanner(message: text), const SizedBox(height: 16), action],
      ),
    );
  }
}
