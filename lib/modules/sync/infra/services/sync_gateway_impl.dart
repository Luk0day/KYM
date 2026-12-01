import '../../../../app/database/app_database.dart';
import '../../../../app/database/daos/outbox_dao.dart';
import '../../../../app/database/daos/photos_dao.dart';
import '../../../../app/database/daos/sync_conflicts_dao.dart';
import '../../../../app/sync/sync_service.dart';
import '../../../../shared/domain/combine_latest.dart';
import '../../domain/entities/sync_activity.dart';
import '../../domain/entities/sync_conflict_notice.dart';
import '../../domain/entities/unsent_operations.dart';
import '../../domain/services/sync_gateway.dart';

/// Liga o indicador à outbox (B19), aos arquivos das fotos (B23), ao
/// `SyncService` (B19/B20) e aos avisos de conflito (B22).
class SyncGatewayImpl implements SyncGateway {
  SyncGatewayImpl(
    this._outbox,
    this._service,
    this._conflicts,
    this._photos, {
    this._clock = DateTime.now,
  });

  final OutboxDao _outbox;
  final SyncService _service;
  final SyncConflictsDao _conflicts;
  final PhotosDao _photos;
  final DateTime Function() _clock;

  /// Avisos dispensados há mais tempo que isso são apagados.
  static const dismissedRetention = Duration(days: 30);

  @override
  Stream<int> watchPendingCount() => combineLatest2(
        _outbox.watchPendingCount(),
        _photos.watchPendingUploadCount(),
        (int queue, int files) => queue + files,
      );

  @override
  Future<UnsentOperations> countUnsent() async {
    final userId = await _service.currentUserId();
    final queue = await _outbox.countUnsentByOwner(userId);
    final files = await _photos.countPendingUploadsByOwner(userId);
    return UnsentOperations(
      own: queue.own + files.own,
      others: queue.others + files.others,
      refused: queue.refused + files.refused,
    );
  }

  @override
  Stream<int> watchFailedCount() => combineLatest2(
        _outbox.watchFailedCount(),
        _photos.watchFailedUploadCount(),
        (int queue, int files) => queue + files,
      );

  @override
  Stream<SyncActivity> watchActivity() =>
      _service.watchProgress().map(toActivity);

  @override
  Future<void> syncNow({bool full = false}) => _service.sync(fullPull: full);

  @override
  Future<void> retryFailed() async {
    await _outbox.resetFailed();
    await _photos.resetFailedUploads();
  }

  @override
  Stream<List<SyncConflictNotice>> watchConflicts() => combineLatest2(
        _service.watchUserId().distinct(),
        _conflicts.watchActive(),
        (String? userId, List<SyncConflictEntry> rows) => [
          for (final row in rows)
            if (row.userId == userId) toNotice(row),
        ],
      );

  @override
  Future<void> dismissConflicts() async {
    final now = _clock();
    final userId = await _service.currentUserId();
    if (userId != null) await _conflicts.dismissAll(userId, at: now);
    await _conflicts.purgeDismissed(
      olderThan: now.subtract(dismissedRetention),
    );
  }

  static SyncConflictNotice toNotice(SyncConflictEntry row) =>
      SyncConflictNotice(
        id: row.id,
        subject: switch (row.entity) {
          OutboxEntity.maintenanceOrder => ConflictSubject.order,
          OutboxEntity.store => ConflictSubject.store,
          // Atribuição de técnicos e lojistas (B29): é uma mudança na loja.
          OutboxEntity.storeAssignment => ConflictSubject.store,
          OutboxEntity.equipment => ConflictSubject.equipment,
          OutboxEntity.photo => ConflictSubject.photo,
          OutboxEntity.visit => ConflictSubject.visit,
          // Item do checklist (B36): faz parte do registro da ordem.
          OutboxEntity.checklistItem => ConflictSubject.order,
        },
        label: row.label,
        detectedAt: row.detectedAt,
      );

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
