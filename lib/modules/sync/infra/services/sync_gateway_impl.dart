import '../../../../app/database/daos/outbox_dao.dart';
import '../../../../app/sync/sync_service.dart';
import '../../domain/entities/sync_activity.dart';
import '../../domain/services/sync_gateway.dart';

/// Liga o indicador à outbox (B19) e ao `SyncService` (B19/B20).
class SyncGatewayImpl implements SyncGateway {
  SyncGatewayImpl(this._outbox, this._service);

  final OutboxDao _outbox;
  final SyncService _service;

  @override
  Stream<int> watchPendingCount() => _outbox.watchPendingCount();

  @override
  Stream<int> watchFailedCount() => _outbox.watchFailedCount();

  @override
  Stream<SyncActivity> watchActivity() =>
      _service.watchProgress().map(toActivity);

  @override
  Future<void> syncNow() => _service.sync();

  @override
  Future<void> retryFailed() => _outbox.resetFailed();

  static SyncActivity toActivity(SyncProgress progress) {
    final last = progress.last;
    return SyncActivity(
      running: progress.running,
      lastSuccessAt: progress.lastSuccessAt,
      lastOutcome: switch (last) {
        null => null,
        _ when last.interrupted => SyncOutcome.offline,
        _ when last.pullError != null => SyncOutcome.serverError,
        _ => SyncOutcome.reachedServer,
      },
    );
  }
}
