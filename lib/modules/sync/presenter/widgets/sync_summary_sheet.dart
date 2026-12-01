import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../shared/presenter/widgets/kym_banner.dart';
import '../../../../shared/presenter/widgets/kym_button.dart';
import '../../../../shared/presenter/widgets/kym_sync_indicator.dart';
import '../../domain/entities/sync_status.dart';
import '../controllers/sync_status_controller.dart';
import '../utils/sync_status_messages.dart';

const String retryErrorMessage = 'Não foi possível sincronizar agora.';
const String dismissErrorMessage =
    'Não foi possível guardar que você viu os avisos.';

/// Abre o resumo da sincronização: situação, pendências, último envio e
/// "Tentar de novo".
Future<void> showSyncSummary(
  BuildContext context,
  SyncStatusController controller, {
  DateTime Function() clock = DateTime.now,
}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppColors.surface,
      builder: (_) => SyncSummarySheet(controller: controller, clock: clock),
    );

class SyncSummarySheet extends StatefulWidget {
  const SyncSummarySheet({
    super.key,
    required this.controller,
    this.clock = DateTime.now,
  });

  final SyncStatusController controller;
  final DateTime Function() clock;

  @override
  State<SyncSummarySheet> createState() => _SyncSummarySheetState();
}

class _SyncSummarySheetState extends State<SyncSummarySheet> {
  bool _retryFailed = false;
  bool _dismissFailed = false;

  Future<void> _dismissConflicts() async {
    setState(() => _dismissFailed = false);
    final ok = await widget.controller.dismissConflicts();
    if (mounted && !ok) setState(() => _dismissFailed = true);
  }

  Future<void> _retry() async {
    setState(() => _retryFailed = false);
    final ok = await widget.controller.retry();
    if (mounted && !ok) setState(() => _retryFailed = true);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final status = widget.controller.status;
        final isError = status.phase == SyncPhase.failed;

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  header: true,
                  child: const Text(
                    'Sincronização',
                    style: AppTextStyles.sectionTitle,
                  ),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: KymSyncIndicator(
                    label: status.label,
                    tone: status.tone,
                  ),
                ),
                const SizedBox(height: 12),
                if (isError)
                  KymBanner(message: status.description)
                else
                  Text(status.description, style: AppTextStyles.body),
                if (status.phase != SyncPhase.unavailable) ...[
                  const SizedBox(height: 16),
                  _Row(
                    label: 'Pendentes',
                    value: '${status.pendingCount}',
                  ),
                  if (status.failedCount > 0)
                    _Row(
                      label: 'Recusadas pelo servidor',
                      value: '${status.failedCount}',
                    ),
                  _Row(
                    label: 'Último envio',
                    value: lastSyncLabel(status.lastSuccessAt, widget.clock()),
                  ),
                ],
                if (status.conflicts.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  _ConflictList(
                    status: status,
                    onDismiss: _dismissConflicts,
                    dismissFailed: _dismissFailed,
                  ),
                ],
                if (_retryFailed) ...[
                  const SizedBox(height: 12),
                  const KymBanner(message: retryErrorMessage),
                ],
                if (status.offersRetry) ...[
                  const SizedBox(height: 20),
                  KymButton(
                    label: 'Tentar de novo',
                    isLoading: widget.controller.isRetrying,
                    onPressed: widget.controller.canRetry ? _retry : null,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: MergeSemantics(
        child: Wrap(
          spacing: 12,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Text(label, style: AppTextStyles.metadata),
            Text(value, style: AppTextStyles.fieldLabel),
          ],
        ),
      ),
    );
  }
}

/// Avisos de alterações descartadas por conflito (B22) e o "Entendi".
class _ConflictList extends StatelessWidget {
  const _ConflictList({
    required this.status,
    required this.onDismiss,
    required this.dismissFailed,
  });

  final SyncStatus status;
  final VoidCallback onDismiss;
  final bool dismissFailed;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: const Text(
            'Alterações descartadas',
            style: AppTextStyles.fieldLabel,
          ),
        ),
        const SizedBox(height: 8),
        for (final notice in status.conflicts)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: MergeSemantics(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Icon(
                      Icons.warning_amber_rounded,
                      size: 18,
                      color: AppColors.pendingFg,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(notice.message, style: AppTextStyles.body),
                  ),
                ],
              ),
            ),
          ),
        if (dismissFailed) ...[
          const SizedBox(height: 8),
          const KymBanner(message: dismissErrorMessage),
        ],
        const SizedBox(height: 12),
        KymButton(
          label: 'Entendi',
          variant: KymButtonVariant.secondary,
          onPressed: onDismiss,
        ),
      ],
    );
  }
}
