import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../shared/presenter/widgets/kym_banner.dart';
import '../../../../shared/presenter/widgets/kym_button.dart';
import '../../../../shared/presenter/widgets/kym_text_field.dart';
import '../../../agenda/presenter/utils/agenda_dates.dart';
import '../../../equipment/domain/entities/equipment.dart';
import '../../../equipment/presenter/utils/equipment_messages.dart';
import '../../../stores/domain/entities/store.dart';
import '../../../technicians/domain/entities/technician.dart';
import '../../domain/entities/maintenance_order.dart';
import '../controllers/schedule_preventive_controller.dart';
import '../utils/schedule_messages.dart';

/// Folha do gestor para agendar uma preventiva (B44), no mesmo padrão da
/// folha de chamado corretivo do Figma. Devolve a ordem criada ou null.
Future<MaintenanceOrder?> showSchedulePreventiveSheet(
  BuildContext context, {
  required SchedulePreventiveController Function() createController,
}) => showModalBottomSheet<MaintenanceOrder>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: AppColors.surface,
  barrierColor: Colors.black.withValues(alpha: 0.4),
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
  ),
  builder: (_) => SchedulePreventiveSheet(createController: createController),
);

class SchedulePreventiveSheet extends StatefulWidget {
  const SchedulePreventiveSheet({super.key, required this.createController});

  final SchedulePreventiveController Function() createController;

  @override
  State<SchedulePreventiveSheet> createState() =>
      _SchedulePreventiveSheetState();
}

class _SchedulePreventiveSheetState extends State<SchedulePreventiveSheet> {
  late final SchedulePreventiveController _controller;
  late final TextEditingController _description;

  @override
  void initState() {
    super.initState();
    _controller = widget.createController()..load();
    _description = TextEditingController(text: _controller.description);
  }

  @override
  void dispose() {
    _description.dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final today = _controller.today;
    final picked = await showDatePicker(
      context: context,
      firstDate: today,
      lastDate: DateTime(today.year + 2, 12, 31),
      initialDate: _controller.date ?? today,
      helpText: 'Data da preventiva',
    );
    if (picked != null) _controller.selectDate(picked);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _controller.time,
      helpText: 'Horário da preventiva',
    );
    if (picked != null) _controller.selectTime(picked);
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final order = await _controller.submit();
    if (order != null && mounted) Navigator.of(context).pop(order);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ListenableBuilder(
        listenable: _controller,
        builder: (context, _) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _DragHandle(),
            _Header(controller: _controller),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 16, 22, 24),
                child: _body(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    switch (_controller.status) {
      case ScheduleLoadStatus.loading:
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 32),
          child: Center(
            child: CircularProgressIndicator(
              semanticsLabel: 'Carregando o agendamento',
            ),
          ),
        );
      case ScheduleLoadStatus.equipmentMissing:
      case ScheduleLoadStatus.error:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KymBanner(
              message: _controller.status == ScheduleLoadStatus.equipmentMissing
                  ? scheduleEquipmentMissingMessage
                  : scheduleLoadErrorMessage,
            ),
            const SizedBox(height: 16),
            KymButton(
              label: 'Fechar',
              variant: KymButtonVariant.secondary,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        );
      case ScheduleLoadStatus.ready:
        return _form();
    }
  }

  Widget _form() {
    final failure = _controller.failure;
    final error = failure != null
        ? scheduleFailureMessage(failure)
        : (_controller.saveFailed ? scheduleSaveErrorMessage : null);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_controller.choosesEquipment) ...[
          _StoreField(controller: _controller),
          const SizedBox(height: 16),
          _EquipmentField(controller: _controller),
          const SizedBox(height: 16),
        ],
        _TechnicianField(controller: _controller),
        const SizedBox(height: 16),
        _DateTimeFields(
          controller: _controller,
          onPickDate: _pickDate,
          onPickTime: _pickTime,
        ),
        const SizedBox(height: 16),
        KymTextField(
          label: 'Descrição (opcional)',
          hintText: 'Ex.: limpeza dos filtros e teste de drenagem',
          controller: _description,
          minLines: 2,
          maxLines: 4,
          keyboardType: TextInputType.multiline,
          onChanged: _controller.changeDescription,
        ),
        if (error != null) ...[
          const SizedBox(height: 16),
          KymBanner(message: error),
        ],
        const SizedBox(height: 20),
        KymButton(
          label: _controller.isDuplicate
              ? 'Duplicar preventiva'
              : 'Agendar preventiva',
          leading: const Icon(Icons.event_available_outlined, size: 20),
          isLoading: _controller.saving,
          onPressed: _submit,
        ),
      ],
    );
  }
}

class _DragHandle extends StatelessWidget {
  const _DragHandle();

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      margin: const EdgeInsets.only(top: 12, bottom: 12),
      width: 40,
      height: 4,
      decoration: BoxDecoration(
        color: AppColors.inactive,
        borderRadius: BorderRadius.circular(999),
      ),
    ),
  );
}

class _Header extends StatelessWidget {
  const _Header({required this.controller});

  final SchedulePreventiveController controller;

  String get _subtitle {
    final equipment = controller.equipment;
    if (controller.choosesEquipment) return 'Escolha a loja e o equipamento';
    if (equipment == null) return '';
    final serial = equipment.serialNumber?.trim();
    return [
      equipment.name,
      if (serial != null && serial.isNotEmpty) serial,
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final subtitle = _subtitle;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 22),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: AppColors.border)),
        ),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        controller.isDuplicate
                            ? 'Duplicar preventiva'
                            : 'Agendar preventiva',
                        style: AppTextStyles.sectionTitle,
                      ),
                    ),
                    if (subtitle.isNotEmpty)
                      Text(subtitle, style: AppTextStyles.metadata),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Fechar',
                onPressed: () => Navigator.of(context).pop(),
                style: IconButton.styleFrom(
                  backgroundColor: AppColors.bg,
                  side: const BorderSide(color: AppColors.border),
                ),
                icon: const Icon(
                  Icons.close,
                  size: 18,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StoreField extends StatelessWidget {
  const _StoreField({required this.controller});

  final SchedulePreventiveController controller;

  @override
  Widget build(BuildContext context) {
    return _Labeled(
      label: 'Loja',
      child: DropdownButtonFormField<String>(
        initialValue: controller.store?.id,
        isExpanded: true,
        hint: const Text('Escolha a loja'),
        items: [
          for (final Store store in controller.storeOptions)
            DropdownMenuItem(
              value: store.id,
              child: Text(store.name, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (id) => controller.selectStore(
          controller.storeOptions.where((s) => s.id == id).firstOrNull,
        ),
      ),
    );
  }
}

class _EquipmentField extends StatelessWidget {
  const _EquipmentField({required this.controller});

  final SchedulePreventiveController controller;

  @override
  Widget build(BuildContext context) {
    final hasStore = controller.store != null;
    final options = controller.equipmentOptions;
    return _Labeled(
      label: 'Equipamento',
      child: DropdownButtonFormField<String>(
        key: ValueKey(controller.store?.id),
        initialValue: controller.equipment?.id,
        isExpanded: true,
        hint: Text(
          !hasStore
              ? 'Escolha a loja primeiro'
              : (options.isEmpty
                    ? 'Nenhum equipamento nesta loja'
                    : 'Escolha o equipamento'),
        ),
        items: [
          for (final Equipment equipment in options)
            DropdownMenuItem(
              value: equipment.id,
              child: Text(
                [
                  equipment.name,
                  if ((equipment.serialNumber ?? '').trim().isNotEmpty)
                    equipment.serialNumber!.trim(),
                ].join(' · '),
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: options.isEmpty
            ? null
            : (id) => controller.selectEquipment(
                options.where((e) => e.id == id).firstOrNull,
              ),
      ),
    );
  }
}

class _TechnicianField extends StatelessWidget {
  const _TechnicianField({required this.controller});

  final SchedulePreventiveController controller;

  @override
  Widget build(BuildContext context) {
    final store = controller.store;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            const Text('Técnico', style: AppTextStyles.fieldLabel),
            if (store != null)
              Text('Atribuídos à ${store.name}', style: AppTextStyles.caption),
          ],
        ),
        const SizedBox(height: 8),
        _content(),
      ],
    );
  }

  Widget _content() {
    switch (controller.techniciansStatus) {
      case TechniciansStatus.idle:
        return Text(
          'Escolha a loja para ver os técnicos.',
          style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
        );
      case TechniciansStatus.loading:
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Center(
            child: CircularProgressIndicator(
              semanticsLabel: 'Carregando os técnicos',
            ),
          ),
        );
      case TechniciansStatus.offline:
        return _TechniciansNotice(
          icon: Icons.wifi_off_rounded,
          title: techniciansOfflineTitle,
          message: techniciansOfflineMessage,
          onRetry: controller.loadTechnicians,
        );
      case TechniciansStatus.error:
        return _TechniciansNotice(
          icon: Icons.error_outline_rounded,
          message: techniciansErrorMessage,
          onRetry: controller.loadTechnicians,
        );
      case TechniciansStatus.ready:
        if (controller.technicians.isEmpty) {
          return Text(
            techniciansEmptyMessage,
            style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
          );
        }
        return Semantics(
          label: 'Técnico',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final technician in controller.technicians) ...[
                _TechnicianOption(
                  technician: technician,
                  selected: technician.id == controller.technicianId,
                  onTap: () => controller.selectTechnician(technician.id),
                ),
                const SizedBox(height: 8),
              ],
            ],
          ),
        );
    }
  }
}

class _TechnicianOption extends StatelessWidget {
  const _TechnicianOption({
    required this.technician,
    required this.selected,
    required this.onTap,
  });

  final Technician technician;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppTheme.radius);
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        inMutuallyExclusiveGroup: true,
        label: technician.name,
        child: Material(
          color: selected ? AppColors.pendingBg : AppColors.bg,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(
              color: selected ? AppColors.primary : AppColors.border,
              width: selected ? 2 : 1,
            ),
          ),
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: ExcludeSemantics(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 18,
                        backgroundColor: AppColors.equipmentTileBg,
                        child: Text(
                          technicianInitials(technician.name),
                          style: AppTextStyles.fieldLabel.copyWith(
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          technician.name,
                          style: AppTextStyles.body.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        selected
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        color: selected
                            ? AppColors.primary
                            : AppColors.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TechniciansNotice extends StatelessWidget {
  const _TechniciansNotice({
    required this.icon,
    required this.message,
    required this.onRetry,
    this.title,
  });

  final IconData icon;
  final String? title;
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.overdueBg,
          borderRadius: BorderRadius.circular(AppTheme.radius),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 20, color: AppColors.overdueFg),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (title != null)
                        Text(
                          title!,
                          style: AppTextStyles.body.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      Text(message, style: AppTextStyles.body),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            KymButton(
              label: 'Tentar de novo',
              variant: KymButtonVariant.secondary,
              onPressed: onRetry,
            ),
          ],
        ),
      ),
    );
  }
}

class _DateTimeFields extends StatelessWidget {
  const _DateTimeFields({
    required this.controller,
    required this.onPickDate,
    required this.onPickTime,
  });

  final SchedulePreventiveController controller;
  final VoidCallback onPickDate;
  final VoidCallback onPickTime;

  @override
  Widget build(BuildContext context) {
    final date = controller.date;
    final time = controller.time;
    final dateField = _PickerField(
      label: 'Data',
      value: date == null
          ? null
          : '${AgendaDates.weekdayShort(date)}, ${formatDate(date)}',
      placeholder: 'Escolher data',
      icon: Icons.calendar_today_outlined,
      onTap: onPickDate,
    );
    final timeField = _PickerField(
      label: 'Horário',
      value: '${twoDigits(time.hour)}:${twoDigits(time.minute)}',
      placeholder: '',
      icon: Icons.schedule_outlined,
      onTap: onPickTime,
    );

    final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    if (large) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [dateField, const SizedBox(height: 16), timeField],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(flex: 3, child: dateField),
        const SizedBox(width: 12),
        Expanded(flex: 2, child: timeField),
      ],
    );
  }
}

class _PickerField extends StatelessWidget {
  const _PickerField({
    required this.label,
    required this.value,
    required this.placeholder,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final String? value;
  final String placeholder;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppTheme.radius);
    final shown = value ?? placeholder;
    return _Labeled(
      label: label,
      child: MergeSemantics(
        child: Semantics(
          button: true,
          label: '$label: ${value ?? 'não escolhida'}',
          hint: 'Toque para escolher',
          child: Material(
            color: AppColors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: radius,
              side: const BorderSide(color: AppColors.border),
            ),
            child: InkWell(
              borderRadius: radius,
              onTap: onTap,
              child: ExcludeSemantics(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: AppTheme.fieldHeight,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Icon(icon, size: 18, color: AppColors.textSecondary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            shown,
                            style: AppTextStyles.body.copyWith(
                              color: value == null
                                  ? AppColors.textSecondary
                                  : AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Labeled extends StatelessWidget {
  const _Labeled({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(label, style: AppTextStyles.fieldLabel),
      const SizedBox(height: 6),
      child,
    ],
  );
}
