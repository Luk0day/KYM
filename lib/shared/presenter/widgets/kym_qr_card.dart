import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_text_styles.dart';
import '../../../app/theme/app_theme.dart';
import '../../domain/qr_payload.dart';

/// Cartão de etiqueta: QR Code, nome, código e tipo. Usado na tela QR Codes
/// (B47) e na exportação para impressão (B48).
class KymQrCard extends StatelessWidget {
  const KymQrCard({
    super.key,
    required this.type,
    required this.name,
    required this.content,
    this.code,
    this.qrSize = 160,
    this.onTap,
  });

  final QrTargetType type;
  final String name;
  final String? code;

  /// Texto gravado no QR, vindo de `QrPayload.encode()`.
  final String content;
  final double qrSize;
  final VoidCallback? onTap;

  /// Etiquetas sujam e amassam: o nível Q recupera até 25% do código.
  static const int errorCorrectionLevel = QrErrorCorrectLevel.Q;

  static String typeLabel(QrTargetType type) => switch (type) {
    QrTargetType.store => 'Loja',
    QrTargetType.equipment => 'Equipamento',
  };

  /// "QR Code da loja Loja Centro" / "QR Code do equipamento Freezer 03".
  static String semanticsLabelFor(QrTargetType type, String name) =>
      switch (type) {
        QrTargetType.store => 'QR Code da loja $name',
        QrTargetType.equipment => 'QR Code do equipamento $name',
      };

  @override
  Widget build(BuildContext context) {
    final code = this.code;
    final card = Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          KymQrImage(
            content: content,
            size: qrSize,
            semanticsLabel: semanticsLabelFor(type, name),
          ),
          const SizedBox(height: 10),
          Text(
            typeLabel(type).toUpperCase(),
            style: AppTextStyles.caption,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 2),
          Text(
            name,
            style: AppTextStyles.cardTitle,
            textAlign: TextAlign.center,
          ),
          if (code != null && code.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              code,
              style: AppTextStyles.metadata,
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );

    final tap = onTap;
    return Material(
      color: AppColors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radius),
        side: const BorderSide(color: AppColors.border),
      ),
      child: tap == null
          ? card
          : Semantics(
              button: true,
              hint: 'Toque para ampliar',
              child: InkWell(onTap: tap, child: card),
            ),
    );
  }
}

/// Só o QR Code, preto sobre branco (contraste máximo para a câmera).
class KymQrImage extends StatelessWidget {
  const KymQrImage({
    super.key,
    required this.content,
    required this.size,
    required this.semanticsLabel,
  });

  final String content;
  final double size;
  final String semanticsLabel;

  @override
  Widget build(BuildContext context) {
    return QrImageView(
      data: content,
      size: size,
      padding: const EdgeInsets.all(8),
      backgroundColor: AppColors.surface,
      errorCorrectionLevel: KymQrCard.errorCorrectionLevel,
      semanticsLabel: semanticsLabel,
      eyeStyle: const QrEyeStyle(
        eyeShape: QrEyeShape.square,
        color: AppColors.qrInk,
      ),
      dataModuleStyle: const QrDataModuleStyle(
        dataModuleShape: QrDataModuleShape.square,
        color: AppColors.qrInk,
      ),
    );
  }
}
