import 'dart:io';

import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../shared/presenter/widgets/kym_banner.dart';
import '../../../../shared/presenter/widgets/kym_button.dart';
import '../../../../shared/presenter/widgets/kym_confirm_dialog.dart';
import '../../../../shared/presenter/widgets/kym_photo_grid.dart';
import '../../domain/entities/order_photo.dart';
import '../../domain/usecases/order_photo_usecases.dart';
import '../controllers/order_photos_controller.dart';

String photoKindLabel(ServicePhotoKind kind) => switch (kind) {
  ServicePhotoKind.antes => 'Antes',
  ServicePhotoKind.depois => 'Depois',
  ServicePhotoKind.chamado => 'Chamado',
};

String orderPhotosNoticeMessage(OrderPhotosNotice notice) => switch (notice) {
  OrderPhotosNotice.permissionDenied =>
    'O KYM precisa da câmera para fotografar o serviço. Libere o acesso nas '
        'configurações do aparelho.',
  OrderPhotosNotice.noSpace =>
    'Sem espaço no aparelho para guardar a foto. Libere espaço e tente de '
        'novo.',
  OrderPhotosNotice.cameraUnavailable =>
    'Nenhuma câmera disponível neste aparelho.',
  OrderPhotosNotice.limitReached =>
    'Limite de $maxPhotosPerOrder fotos por ordem. Para tirar outra, exclua '
        'uma que ainda não foi enviada.',
  OrderPhotosNotice.captureFailed =>
    'Não foi possível guardar a foto. Tente de novo.',
  OrderPhotosNotice.alreadyUploaded =>
    'Esta foto já foi enviada e não pode mais ser excluída.',
  OrderPhotosNotice.deleteFailed =>
    'Não foi possível excluir a foto. Tente de novo.',
};

/// Seção "Fotos" do registro de manutenção (B36): tipo da foto, grade com o
/// botão da câmera e os avisos.
class OrderPhotosSection extends StatelessWidget {
  const OrderPhotosSection({
    super.key,
    required this.controller,
    required this.enabled,
  });

  final OrderPhotosController controller;

  /// Falso no modo somente leitura: só mostra as fotos.
  final bool enabled;

  Future<void> _delete(BuildContext context, OrderPhoto photo) async {
    if (!photo.canDelete) {
      // Sem confirmação: o controller só mostra o aviso.
      await controller.remove(photo);
      return;
    }
    final confirmed = await showKymConfirmDialog(
      context,
      title: 'Excluir foto?',
      message: 'A foto será apagada do aparelho.',
      confirmLabel: 'Excluir',
      destructive: true,
    );
    if (confirmed) await controller.remove(photo);
  }

  Future<void> _open(BuildContext context, OrderPhoto photo) async {
    final delete = await showDialog<bool>(
      context: context,
      builder: (context) =>
          _PhotoViewer(photo: photo, canDelete: enabled && photo.canDelete),
    );
    if ((delete ?? false) && context.mounted) await _delete(context, photo);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final photos = controller.photos;
        final notice = controller.notice;
        final count = switch (photos.length) {
          0 => 'Nenhuma foto ainda.',
          1 => '1 foto guardada no aparelho.',
          final n => '$n fotos guardadas no aparelho.',
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(count, style: AppTextStyles.body),
            if (enabled) ...[
              const SizedBox(height: 12),
              Semantics(
                label: 'Tipo das próximas fotos',
                child: SegmentedButton<ServicePhotoKind>(
                  segments: [
                    for (final kind in const [
                      ServicePhotoKind.antes,
                      ServicePhotoKind.depois,
                    ])
                      ButtonSegment(
                        value: kind,
                        label: Text(photoKindLabel(kind)),
                      ),
                  ],
                  selected: {controller.kind},
                  onSelectionChanged: (s) => controller.selectKind(s.first),
                ),
              ),
            ],
            if (notice != null) ...[
              const SizedBox(height: 12),
              KymBanner(message: orderPhotosNoticeMessage(notice)),
              if (notice == OrderPhotosNotice.permissionDenied) ...[
                const SizedBox(height: 8),
                KymButton(
                  label: 'Abrir configurações',
                  variant: KymButtonVariant.secondary,
                  onPressed: controller.openSettings,
                ),
              ],
            ],
            const SizedBox(height: 12),
            KymPhotoGrid(
              photos: [
                for (final photo in photos)
                  KymPhotoTile(
                    path: photo.localPath,
                    label: photoKindLabel(photo.kind),
                  ),
              ],
              addBusy: controller.busy,
              onAdd: enabled && controller.canAdd ? controller.add : null,
              onOpen: (i) => _open(context, photos[i]),
              onDelete: enabled ? (i) => _delete(context, photos[i]) : null,
            ),
            if (enabled) ...[
              const SizedBox(height: 6),
              Text(
                'Até $maxPhotosPerOrder fotos. Segure uma foto para excluir '
                'antes do envio.',
                style: AppTextStyles.metadata,
              ),
            ],
          ],
        );
      },
    );
  }
}

class _PhotoViewer extends StatelessWidget {
  const _PhotoViewer({required this.photo, required this.canDelete});

  final OrderPhoto photo;
  final bool canDelete;

  @override
  Widget build(BuildContext context) {
    final path = photo.localPath;
    return Dialog(
      backgroundColor: AppColors.surface,
      insetPadding: const EdgeInsets.all(16),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (path != null)
              InteractiveViewer(
                child: Image.file(
                  File(path),
                  semanticLabel:
                      'Foto do serviço, ${photoKindLabel(photo.kind)}',
                  errorBuilder: (_, _, _) => const _Missing(),
                ),
              )
            else
              const _Missing(),
            const SizedBox(height: 12),
            Text(
              photoKindLabel(photo.kind),
              style: AppTextStyles.cardTitle,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            if (canDelete) ...[
              KymButton(
                label: 'Excluir foto',
                variant: KymButtonVariant.destructive,
                onPressed: () => Navigator.of(context).pop(true),
              ),
              const SizedBox(height: 8),
            ],
            KymButton(
              label: 'Fechar',
              variant: KymButtonVariant.secondary,
              onPressed: () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      ),
    );
  }
}

class _Missing extends StatelessWidget {
  const _Missing();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.all(32),
    child: Text(
      'Arquivo da foto indisponível no aparelho.',
      textAlign: TextAlign.center,
      style: AppTextStyles.metadata,
    ),
  );
}
