import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../shared/presenter/widgets/kym_banner.dart';
import '../../domain/entities/qr_resolution.dart';
import '../controllers/scanner_controller.dart';
import '../utils/qr_rejection_message.dart';
import '../widgets/scanner_camera_builder.dart';
import '../widgets/scanner_camera_view.dart';

class ScannerPage extends StatefulWidget {
  const ScannerPage({
    super.key,
    required this.onBack,
    required this.onRedirect,
    required this.showStoreLegend,
    this.controller,
    this.cameraBuilder,
  });

  final VoidCallback onBack;

  /// Chamado uma vez quando o QR lido leva a uma tela.
  final ValueChanged<QrDestination> onRedirect;

  /// A legenda do QR da loja é só do técnico (check-in e check-out).
  final bool showStoreLegend;

  /// Sem controller, usa o que o módulo registrou para a rota.
  final ScannerController? controller;

  final ScannerCameraBuilder? cameraBuilder;

  @override
  State<ScannerPage> createState() => _ScannerPageState();
}

class _ScannerPageState extends State<ScannerPage> {
  late final ScannerController _controller;
  bool _redirected = false;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? context.read<ScannerController>();
    _controller.addListener(_redirectWhenResolved);
  }

  @override
  void dispose() {
    _controller.removeListener(_redirectWhenResolved);
    super.dispose();
  }

  void _redirectWhenResolved() {
    final destination = _controller.destination;
    if (_redirected || destination == null) return;
    _redirected = true;
    widget.onRedirect(destination);
  }

  Widget _buildCamera(BuildContext context, bool active) {
    final builder = widget.cameraBuilder;
    if (builder != null) {
      return builder(
        context,
        active: active,
        onDetect: _controller.onDetect,
        onOpenSettings: _controller.openSettings,
      );
    }
    return ScannerCameraView(
      active: active,
      onDetect: _controller.onDetect,
      onOpenSettings: _controller.openSettings,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.darkBg,
      appBar: AppBar(
        backgroundColor: AppColors.darkBg,
        foregroundColor: AppColors.darkText,
        centerTitle: true,
        leading: IconButton(
          tooltip: 'Voltar',
          icon: const Icon(Icons.arrow_back_ios_new),
          onPressed: widget.onBack,
        ),
        title: Text(
          'Leitor de QR Code',
          style: AppTextStyles.sectionTitle.copyWith(color: AppColors.darkText),
        ),
      ),
      body: ListenableBuilder(
        listenable: _controller,
        builder: (context, _) => Column(
          children: [
            Expanded(child: _buildCamera(context, _controller.isCameraActive)),
            _InfoPanel(
              controller: _controller,
              showStoreLegend: widget.showStoreLegend,
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoPanel extends StatelessWidget {
  const _InfoPanel({required this.controller, required this.showStoreLegend});

  final ScannerController controller;
  final bool showStoreLegend;

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.5;
    final rejection = controller.rejection;

    return Container(
      width: double.infinity,
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: const BoxDecoration(
        color: AppColors.darkPanel,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTheme.radius),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: _LegendContent(
            showStoreLegend: showStoreLegend,
            rejectionMessage: rejection == null
                ? null
                : qrRejectionMessage(rejection),
            failed: controller.lastReadFailed,
            settingsFailed: controller.settingsFailed,
            processing: controller.status != ScannerStatus.scanning,
          ),
        ),
      ),
    );
  }
}

class _LegendContent extends StatelessWidget {
  const _LegendContent({
    required this.showStoreLegend,
    required this.rejectionMessage,
    required this.failed,
    required this.settingsFailed,
    required this.processing,
  });

  final bool showStoreLegend;
  final String? rejectionMessage;
  final bool failed;
  final bool settingsFailed;
  final bool processing;

  @override
  Widget build(BuildContext context) {
    final target = showStoreLegend
        ? 'da loja ou do equipamento'
        : 'do equipamento';

    final rejection = rejectionMessage;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (rejection != null) ...[
          KymBanner(message: rejection),
          const SizedBox(height: 16),
        ] else if (failed) ...[
          const KymBanner(
            message: 'Não foi possível tratar este código. Tente ler de novo.',
          ),
          const SizedBox(height: 16),
        ] else if (settingsFailed) ...[
          const KymBanner(
            message:
                'Não foi possível abrir as configurações. Abra-as pelo '
                'sistema e libere a câmera para o KYM.',
          ),
          const SizedBox(height: 16),
        ],
        Row(
          children: [
            Expanded(
              child: Text(
                'Aponte a câmera para o QR Code $target',
                style: AppTextStyles.cardTitle.copyWith(
                  color: AppColors.darkText,
                ),
              ),
            ),
            if (processing)
              const Padding(
                padding: EdgeInsets.only(left: 12),
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.scanFrame,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        if (showStoreLegend) ...[
          const _LegendItem(
            icon: Icons.storefront_outlined,
            text: 'QR da loja → check-in / check-out',
          ),
          const SizedBox(height: 12),
        ],
        const _LegendItem(
          icon: Icons.precision_manufacturing_outlined,
          text: 'QR do equipamento → abre os detalhes',
        ),
      ],
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        ExcludeSemantics(child: Icon(icon, color: AppColors.scanFrame)),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: AppTextStyles.body.copyWith(color: AppColors.darkText),
          ),
        ),
      ],
    );
  }
}
