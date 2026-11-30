import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../shared/presenter/widgets/kym_banner.dart';
import '../../../../shared/presenter/widgets/kym_button.dart';
import '../../../../shared/presenter/widgets/kym_chip.dart';
import '../../../../shared/presenter/widgets/kym_text_field.dart';
import '../../../stores/domain/entities/store.dart';
import '../controllers/qr_stores_controller.dart';

const String qrStoresLoadErrorMessage =
    'Não foi possível carregar as lojas. Tente novamente.';

/// Tela 12 (gestor): escolhe a loja para ver os QR Codes dela.
class QrCodesPage extends StatefulWidget {
  const QrCodesPage({
    super.key,
    required this.controller,
    required this.onStoreSelected,
  });

  final QrStoresController controller;
  final ValueChanged<Store> onStoreSelected;

  @override
  State<QrCodesPage> createState() => _QrCodesPageState();
}

class _QrCodesPageState extends State<QrCodesPage> {
  final _search = TextEditingController();

  QrStoresController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _controller.load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListenableBuilder(
          listenable: _controller,
          builder: (context, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: const Text(
                        'QR Codes',
                        style: AppTextStyles.screenTitle,
                      ),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'Escolha a loja para ver as etiquetas dela e dos '
                      'equipamentos',
                      style: AppTextStyles.metadata,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: KymTextField(
                  label: 'Buscar loja',
                  hintText: 'Buscar loja',
                  hideLabel: true,
                  controller: _search,
                  textInputAction: TextInputAction.search,
                  autocorrect: false,
                  prefixIcon: const ExcludeSemantics(
                    child: Icon(
                      Icons.search_rounded,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  onChanged: _controller.setQuery,
                ),
              ),
              const SizedBox(height: 4),
              Expanded(child: _content()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _content() {
    switch (_controller.status) {
      case QrStoresStatus.loading:
        return const Center(
          child: CircularProgressIndicator(semanticsLabel: 'Carregando lojas'),
        );
      case QrStoresStatus.error:
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const KymBanner(message: qrStoresLoadErrorMessage),
              const SizedBox(height: 16),
              KymButton(
                label: 'Tentar novamente',
                onPressed: _controller.retry,
              ),
            ],
          ),
        );
      case QrStoresStatus.ready:
        final stores = _controller.stores;
        if (_controller.total == 0) {
          return const _Empty(
            title: 'Nenhuma loja cadastrada',
            message: 'Cadastre uma loja para gerar os QR Codes.',
          );
        }
        if (stores.isEmpty) {
          return const _Empty(
            title: 'Nenhuma loja encontrada',
            message: 'Tente outro nome, código ou cidade.',
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          itemCount: stores.length,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (context, index) {
            final store = stores[index];
            return _StoreRow(
              store: store,
              onTap: () => widget.onStoreSelected(store),
            );
          },
        );
    }
  }
}

class _StoreRow extends StatelessWidget {
  const _StoreRow({required this.store, required this.onTap});

  final Store store;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final details = [store.code, store.city].whereType<String>().join(' · ');

    return Semantics(
      button: true,
      child: Material(
        color: AppColors.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radius),
          side: const BorderSide(color: AppColors.border),
        ),
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  const ExcludeSemantics(
                    child: Icon(Icons.qr_code_2, color: AppColors.primary),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(store.name, style: AppTextStyles.cardTitle),
                        if (details.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(details, style: AppTextStyles.metadata),
                        ],
                        if (!store.active) ...[
                          const SizedBox(height: 6),
                          const KymChip(
                            label: 'Inativa',
                            tone: KymChipTone.neutral,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const ExcludeSemantics(
                    child: Icon(
                      Icons.chevron_right_rounded,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 48, 20, 24),
      children: [
        Text(
          title,
          textAlign: TextAlign.center,
          style: AppTextStyles.sectionTitle,
        ),
        const SizedBox(height: 6),
        Text(
          message,
          textAlign: TextAlign.center,
          style: AppTextStyles.metadata,
        ),
      ],
    );
  }
}
