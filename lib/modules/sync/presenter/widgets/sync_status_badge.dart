import 'package:flutter/material.dart';

import '../../../../shared/presenter/widgets/kym_sync_indicator.dart';
import '../controllers/sync_status_controller.dart';
import '../utils/sync_status_messages.dart';
import 'sync_summary_sheet.dart';

/// Indicador global de sincronização: o selo que abre o resumo ao toque.
class SyncStatusBadge extends StatelessWidget {
  const SyncStatusBadge({
    super.key,
    required this.controller,
    this.clock = DateTime.now,
  });

  final SyncStatusController controller;

  /// Para o "último envio" do resumo.
  final DateTime Function() clock;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final status = controller.status;
        return KymSyncIndicator(
          label: status.label,
          tone: status.tone,
          onTap: () => showSyncSummary(context, controller, clock: clock),
        );
      },
    );
  }
}
