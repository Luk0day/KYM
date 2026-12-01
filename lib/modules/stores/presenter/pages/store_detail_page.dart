import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../shared/presenter/widgets/kym_back_link.dart';
import '../../../../shared/presenter/widgets/kym_banner.dart';
import '../../../../shared/presenter/widgets/kym_button.dart';
import '../../../../shared/presenter/widgets/kym_chip.dart';
import '../../../../shared/presenter/widgets/kym_in_service_badge.dart';
import '../../../equipment/domain/entities/equipment.dart';
import '../../../equipment/presenter/controllers/equipment_list_controller.dart';
import '../../../equipment/presenter/widgets/equipment_list.dart';
import '../../../visits/domain/services/visit_clock.dart';
import '../../../visits/presenter/controllers/current_visit_controller.dart';
import '../../../visits/presenter/utils/visit_time.dart';
import '../../domain/entities/store.dart';
import '../controllers/store_detail_controller.dart';
import '../widgets/store_map.dart';
import '../widgets/store_map_fallback.dart';

const String storeNotFoundMessage =
    'Loja não encontrada. Ela pode ter sido removida ou não estar mais atribuída a você.';
const String storeLoadErrorMessage =
    'Não foi possível carregar a loja. Tente novamente.';
const String checkInLabel = 'Fazer check-in (ler QR da loja)';
const String checkOutLabel = 'Fazer check-out';

/// Aviso ao gestor de que a loja não sobe (B29).
String storeCodeRejectedBanner(String? code) =>
    'Esta loja não foi enviada: o código${code == null ? '' : ' $code'} já '
    'é de outra loja no servidor. Toque em Editar loja e troque o código.';

/// Tela 5 (Figma): voltar, nome e endereço, mapa, equipamentos (B27) e o
/// botão de check-in ou check-out fixo no rodapé (B33).
class StoreDetailPage extends StatefulWidget {
  const StoreDetailPage({
    super.key,
    required this.storeId,
    required this.controller,
    required this.equipmentController,
    required this.onBack,
    required this.onEquipmentSelected,
    this.canCheckIn = false,
    this.visitController,
    this.onCheckOut,
    this.onCheckIn,
    this.visitClock = const VisitClock(),
    this.onEdit,
    this.onManageAssignments,
    this.onAddEquipment,
  });

  final String storeId;
  final StoreDetailController controller;
  final EquipmentListController equipmentController;
  final VoidCallback onBack;
  final ValueChanged<Equipment> onEquipmentSelected;

  /// Só o técnico vê o botão de check-in (B15).
  final bool canCheckIn;

  /// Abre o leitor para o check-in.
  final VoidCallback? onCheckIn;

  /// Visita aberta do técnico: troca o botão por check-out e mostra o selo.
  final CurrentVisitController? visitController;

  final VoidCallback? onCheckOut;

  /// Diz se o selo mostra só a hora (hoje) ou também a data.
  final VisitClock visitClock;

  /// Ações do gestor (B29). Nulas escondem os botões.
  final VoidCallback? onEdit;
  final VoidCallback? onManageAssignments;
  final VoidCallback? onAddEquipment;

  bool get _canManage => onEdit != null || onManageAssignments != null;

  @override
  State<StoreDetailPage> createState() => _StoreDetailPageState();
}

class _StoreDetailPageState extends State<StoreDetailPage> {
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
          builder: (context, _) {
            final store = widget.controller.store;
            final ready =
                widget.controller.status == StoreDetailStatus.ready &&
                store != null;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 20, 0),
                  child: KymBackLink(label: 'Lojas', onPressed: widget.onBack),
                ),
                if (ready) _Header(store: store),
                if (ready &&
                    widget.onEdit != null &&
                    widget.controller.codeRejected)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                    child: KymBanner(
                      message: storeCodeRejectedBanner(store.code),
                    ),
                  ),
                Expanded(child: _body(store)),
                if (ready && widget._canManage)
                  _ManagerActions(
                    onEdit: widget.onEdit,
                    onManageAssignments: widget.onManageAssignments,
                  ),
                if (ready && widget.canCheckIn)
                  _VisitFooter(
                    storeId: store.id,
                    visitController: widget.visitController,
                    onCheckIn: widget.onCheckIn,
                    onCheckOut: widget.onCheckOut,
                    clock: widget.visitClock,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _body(Store? store) => switch (widget.controller.status) {
    StoreDetailStatus.loading => const Center(
      child: CircularProgressIndicator(semanticsLabel: 'Carregando loja'),
    ),
    StoreDetailStatus.notFound => _Message(
      text: storeNotFoundMessage,
      action: KymButton(label: 'Voltar', onPressed: widget.onBack),
    ),
    StoreDetailStatus.error => _Message(
      text: storeLoadErrorMessage,
      isError: true,
      action: KymButton(
        label: 'Tentar novamente',
        onPressed: widget.controller.retry,
      ),
    ),
    StoreDetailStatus.ready => _Content(
      store: store!,
      equipmentController: widget.equipmentController,
      onEquipmentSelected: widget.onEquipmentSelected,
      onAddEquipment: widget.onAddEquipment,
    ),
  };
}

/// Rodapé do técnico (B33): check-in pelo leitor ou, com visita aberta nesta
/// loja, o selo "Em atendimento" e o check-out.
class _VisitFooter extends StatelessWidget {
  const _VisitFooter({
    required this.storeId,
    required this.visitController,
    required this.onCheckIn,
    required this.onCheckOut,
    required this.clock,
  });

  final String storeId;
  final CurrentVisitController? visitController;
  final VoidCallback? onCheckIn;
  final VoidCallback? onCheckOut;
  final VisitClock clock;

  Widget _build(BuildContext context) {
    final open = visitController?.openAt(storeId);
    if (open == null) {
      return KymButton(
        label: checkInLabel,
        leading: const Icon(Icons.qr_code_scanner, size: 20),
        onPressed: onCheckIn,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: KymInServiceBadge(
            since: visitTime(open.checkedInAt, clock.now()),
          ),
        ),
        const SizedBox(height: 10),
        KymButton(
          label: checkOutLabel,
          leading: const Icon(Icons.logout_rounded, size: 20),
          onPressed: onCheckOut,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = visitController;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      child: controller == null
          ? _build(context)
          : ListenableBuilder(
              listenable: controller,
              builder: (context, _) => _build(context),
            ),
    );
  }
}

String? storeAddressLine(Store store) {
  final parts = [store.address, store.city]
      .whereType<String>()
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();
  return parts.isEmpty ? null : parts.join(' · ');
}

class _Header extends StatelessWidget {
  const _Header({required this.store});

  final Store store;

  @override
  Widget build(BuildContext context) {
    final address = storeAddressLine(store);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(store.name, style: AppTextStyles.screenTitle),
          ),
          if (address != null && store.hasCoordinates) ...[
            const SizedBox(height: 4),
            Text(address, style: AppTextStyles.metadata),
          ],
          if (store.code != null)
            Text('Código ${store.code}', style: AppTextStyles.metadata),
          if (!store.active) ...[
            const SizedBox(height: 8),
            const KymChip(label: 'Inativa', tone: KymChipTone.neutral),
          ],
          const SizedBox(height: 12),
          const Divider(height: 1, color: AppColors.border),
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
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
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
    ),
  );
}

class _Content extends StatelessWidget {
  const _Content({
    required this.store,
    required this.equipmentController,
    required this.onEquipmentSelected,
    this.onAddEquipment,
  });

  final Store store;
  final EquipmentListController equipmentController;
  final ValueChanged<Equipment> onEquipmentSelected;
  final VoidCallback? onAddEquipment;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
      children: [
        if (store.hasCoordinates)
          StoreMap(
            latitude: store.latitude!,
            longitude: store.longitude!,
            storeName: store.name,
            address: storeAddressLine(store),
          )
        else
          StoreMapFallback(address: storeAddressLine(store)),
        const SizedBox(height: 24),
        EquipmentList(
          storeId: store.id,
          controller: equipmentController,
          onEquipmentSelected: onEquipmentSelected,
        ),
        if (onAddEquipment != null) ...[
          const SizedBox(height: 16),
          KymButton(
            label: 'Novo equipamento',
            variant: KymButtonVariant.secondary,
            leading: const Icon(Icons.add_rounded, size: 20),
            onPressed: onAddEquipment,
          ),
        ],
      ],
    );
  }
}

/// Rodapé do gestor (B29): editar a loja e escolher quem a atende.
class _ManagerActions extends StatelessWidget {
  const _ManagerActions({this.onEdit, this.onManageAssignments});

  final VoidCallback? onEdit;
  final VoidCallback? onManageAssignments;

  @override
  Widget build(BuildContext context) {
    final buttons = [
      if (onEdit != null)
        KymButton(
          label: 'Editar loja',
          variant: KymButtonVariant.soft,
          leading: const Icon(Icons.edit_outlined, size: 20),
          onPressed: onEdit,
        ),
      if (onManageAssignments != null)
        KymButton(
          label: 'Técnicos e lojistas',
          variant: KymButtonVariant.secondary,
          leading: const Icon(Icons.group_outlined, size: 20),
          onPressed: onManageAssignments,
        ),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < buttons.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            buttons[i],
          ],
        ],
      ),
    );
  }
}
