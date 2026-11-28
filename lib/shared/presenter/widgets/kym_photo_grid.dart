import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_text_styles.dart';
import '../../../app/theme/app_theme.dart';

/// Uma miniatura da grade.
class KymPhotoTile {
  const KymPhotoTile({required this.path, required this.label});

  /// Arquivo no aparelho; nulo mostra um marcador.
  final String? path;

  /// Texto curto da foto ("Depois"), lido pelo leitor de tela.
  final String label;
}

/// Grade de fotos com o botão de adicionar, para o registro (B36) e o chamado
/// (B34). Tocar abre a foto; segurar oferece excluir.
class KymPhotoGrid extends StatelessWidget {
  const KymPhotoGrid({
    super.key,
    required this.photos,
    this.onAdd,
    this.onOpen,
    this.onDelete,
    this.addBusy = false,
  });

  final List<KymPhotoTile> photos;

  /// Nulo esconde o botão de adicionar.
  final VoidCallback? onAdd;
  final ValueChanged<int>? onOpen;

  /// Nulo desativa a exclusão.
  final ValueChanged<int>? onDelete;

  /// Câmera aberta: o botão de adicionar mostra que está ocupado.
  final bool addBusy;

  static const double _gap = 8;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final columns = (box.maxWidth / 110).floor().clamp(3, 6);
        final side = (box.maxWidth - _gap * (columns - 1)) / columns;
        final add = onAdd;
        return Wrap(
          spacing: _gap,
          runSpacing: _gap,
          children: [
            for (var i = 0; i < photos.length; i++)
              SizedBox.square(
                dimension: side,
                child: _Thumb(
                  tile: photos[i],
                  index: i,
                  total: photos.length,
                  onOpen: onOpen == null ? null : () => onOpen!(i),
                  onDelete: onDelete == null ? null : () => onDelete!(i),
                ),
              ),
            if (add != null || addBusy)
              SizedBox.square(
                dimension: side,
                child: _AddTile(onAdd: addBusy ? null : add, busy: addBusy),
              ),
          ],
        );
      },
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({
    required this.tile,
    required this.index,
    required this.total,
    required this.onOpen,
    required this.onDelete,
  });

  final KymPhotoTile tile;
  final int index;
  final int total;
  final VoidCallback? onOpen;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final path = tile.path;
    final delete = onDelete;
    return Semantics(
      container: true,
      button: true,
      label: 'Foto ${index + 1} de $total, ${tile.label}',
      hint: 'Toque para ampliar',
      excludeSemantics: true,
      onTap: onOpen,
      // Segurar não é descobrível pelo leitor de tela: vira uma ação.
      customSemanticsActions: delete == null
          ? null
          : {const CustomSemanticsAction(label: 'Excluir foto'): delete},
      child: Material(
        color: AppColors.inactive,
        clipBehavior: Clip.antiAlias,
        borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
        child: InkWell(
          onTap: onOpen,
          onLongPress: delete,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (path == null)
                const Icon(Icons.image_outlined, color: AppColors.textSecondary)
              else
                Image.file(
                  File(path),
                  fit: BoxFit.cover,
                  cacheWidth: 320,
                  errorBuilder: (_, _, _) => const Icon(
                    Icons.broken_image_outlined,
                    color: AppColors.textSecondary,
                  ),
                ),
              Positioned(
                left: 6,
                bottom: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(tile.label, style: AppTextStyles.caption),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddTile extends StatelessWidget {
  const _AddTile({required this.onAdd, required this.busy});

  final VoidCallback? onAdd;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      label: busy ? 'Abrindo a câmera' : 'Adicionar foto',
      excludeSemantics: true,
      onTap: onAdd,
      child: Material(
        color: AppColors.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
          side: const BorderSide(color: AppColors.primary, width: 1.5),
        ),
        child: InkWell(
          onTap: onAdd,
          child: Center(
            child: busy
                ? const SizedBox.square(
                    dimension: 24,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  )
                : const Icon(
                    Icons.add_a_photo_outlined,
                    color: AppColors.primary,
                    size: 28,
                  ),
          ),
        ),
      ),
    );
  }
}
