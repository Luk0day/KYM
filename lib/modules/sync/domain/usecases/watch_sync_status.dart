import 'dart:async';

import '../../../../shared/domain/combine_latest.dart';
import '../entities/sync_activity.dart';
import '../entities/sync_status.dart';
import '../services/connectivity_monitor.dart';
import '../services/sync_gateway.dart';
import 'resolve_sync_status.dart';

/// Situação do indicador, recalculada a cada mudança de rede, fila ou
/// serviço. Não repete a mesma situação seguida.
class WatchSyncStatus {
  WatchSyncStatus(
    this._monitor,
    this._gateway, [
    this._resolve = const ResolveSyncStatus(),
  ]);

  final ConnectivityMonitor _monitor;
  final SyncGateway _gateway;
  final ResolveSyncStatus _resolve;

  Stream<SyncStatus> call() {
    SyncStatus? previous;
    return combineLatest4<bool, int, int, SyncActivity, SyncStatus>(
      _monitor.watchOnline(),
      _gateway.watchPendingCount(),
      _gateway.watchFailedCount(),
      _gateway.watchActivity(),
      (online, pending, failed, activity) => _resolve(
        online: online,
        pendingCount: pending,
        failedCount: failed,
        activity: activity,
      ),
    ).where((status) {
      final changed = status != previous;
      previous = status;
      return changed;
    });
  }
}
