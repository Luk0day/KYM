import '../../domain/entities/sync_activity.dart';
import '../../domain/entities/sync_conflict_notice.dart';
import '../../domain/entities/unsent_operations.dart';
import '../../domain/services/sync_gateway.dart';

/// Modo fake: não há sincronização, então não há o que enviar nem esperar.
class UnavailableSyncGateway implements SyncGateway {
  const UnavailableSyncGateway();

  @override
  Stream<int> watchPendingCount() => Stream.value(0);

  @override
  Future<UnsentOperations> countUnsent() async => const UnsentOperations();

  @override
  Stream<int> watchFailedCount() => Stream.value(0);

  @override
  Stream<SyncActivity> watchActivity() => Stream.value(const SyncActivity());

  @override
  Stream<List<SyncConflictNotice>> watchConflicts() => Stream.value(const []);

  @override
  Future<void> syncNow({bool full = false}) async {}

  @override
  Future<void> retryFailed() async {}

  @override
  Future<void> dismissConflicts() async {}
}
