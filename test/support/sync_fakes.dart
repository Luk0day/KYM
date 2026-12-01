import 'dart:async';

import 'package:kym/modules/sync/domain/services/draft_flusher.dart';
import 'package:kym/modules/sync/domain/entities/sync_activity.dart';
import 'package:kym/modules/sync/domain/entities/sync_conflict_notice.dart';
import 'package:kym/modules/sync/domain/entities/unsent_operations.dart';
import 'package:kym/modules/sync/domain/services/connectivity_monitor.dart';
import 'package:kym/modules/sync/domain/services/sync_gateway.dart';

/// O valor atual e as mudanças seguintes. Assina as mudanças já no `listen`,
/// para não perder uma que chegue logo depois.
Stream<T> _withCurrent<T>(T Function() current, Stream<T> changes) {
  StreamSubscription<T>? subscription;
  late final StreamController<T> controller;
  controller = StreamController<T>(
    onListen: () {
      controller.add(current());
      subscription = changes.listen(controller.add);
    },
    onCancel: () => subscription?.cancel(),
  );
  return controller.stream;
}

/// Monitor de rede controlado pelo teste: começa em [online] e muda com
/// [set].
class FakeConnectivityMonitor implements ConnectivityMonitor {
  FakeConnectivityMonitor({this._online = true});

  bool _online;
  final _changes = StreamController<bool>.broadcast(sync: true);

  bool get online => _online;

  void set(bool online) {
    if (online == _online) return;
    _online = online;
    _changes.add(online);
  }

  @override
  Stream<bool> watchOnline() => _withCurrent(() => _online, _changes.stream);

  Future<void> close() => _changes.close();
}

/// Fila e serviço de sincronização controlados pelo teste.
class FakeSyncGateway implements SyncGateway {
  FakeSyncGateway({
    this._pending = 0,
    this._failed = 0,
    this._activity = const SyncActivity(
      lastOutcome: SyncOutcome.reachedServer,
    ),
  });

  int _pending;
  int _failed;
  SyncActivity _activity;
  final _pendingChanges = StreamController<int>.broadcast(sync: true);
  final _failedChanges = StreamController<int>.broadcast(sync: true);
  final _activityChanges = StreamController<SyncActivity>.broadcast(sync: true);
  List<SyncConflictNotice> _conflicts = const [];
  final _conflictChanges =
      StreamController<List<SyncConflictNotice>>.broadcast(sync: true);
  int dismissCalls = 0;

  /// Lançado por [dismissConflicts], se houver.
  Object? dismissError;

  set conflicts(List<SyncConflictNotice> value) =>
      _conflictChanges.add(_conflicts = value);

  int syncCalls = 0;
  int fullSyncCalls = 0;

  /// Pendências que sobram depois de [syncNow]; nulo deixa como está.
  int? pendingAfterSync;

  /// O que [countUnsent] devolve; nulo usa as pendências como próprias.
  UnsentOperations? unsent;

  /// O que [countUnsent] devolve depois de [syncNow]; nulo deixa como está.
  UnsentOperations? unsentAfterSync;
  int retryCalls = 0;

  /// Lançado por [syncNow], se houver.
  Object? syncError;

  /// Completa o [syncNow]; sem ele, o envio termina na hora.
  Completer<void>? syncGate;

  /// Completa o [countUnsent]; sem ele, a contagem volta na hora.
  Completer<void>? countGate;
  int countCalls = 0;

  set pending(int value) => _pendingChanges.add(_pending = value);
  set failed(int value) => _failedChanges.add(_failed = value);
  set activity(SyncActivity value) => _activityChanges.add(_activity = value);

  @override
  Stream<int> watchPendingCount() =>
      _withCurrent(() => _pending, _pendingChanges.stream);

  @override
  Future<UnsentOperations> countUnsent() async {
    countCalls++;
    await countGate?.future;
    return unsent ?? UnsentOperations(own: _pending);
  }

  @override
  Stream<int> watchFailedCount() =>
      _withCurrent(() => _failed, _failedChanges.stream);

  @override
  Stream<SyncActivity> watchActivity() =>
      _withCurrent(() => _activity, _activityChanges.stream);

  @override
  Future<void> syncNow({bool full = false}) async {
    if (full) fullSyncCalls++;
    syncCalls++;
    await syncGate?.future;
    if (pendingAfterSync case final left?) pending = left;
    if (unsentAfterSync case final left?) unsent = left;
    final error = syncError;
    if (error != null) throw error;
  }

  @override
  Future<void> retryFailed() async {
    retryCalls++;
  }

  @override
  Stream<List<SyncConflictNotice>> watchConflicts() =>
      _withCurrent(() => _conflicts, _conflictChanges.stream);

  @override
  Future<void> dismissConflicts() async {
    dismissCalls++;
    final error = dismissError;
    if (error != null) throw error;
    conflicts = const [];
  }

  Future<void> close() async {
    await _pendingChanges.close();
    await _failedChanges.close();
    await _activityChanges.close();
    await _conflictChanges.close();
  }
}

/// Rascunhos levados à fila antes de contar o que falta enviar (B16).
class FakeDraftFlusher implements DraftFlusher {
  int calls = 0;

  @override
  Future<void> flush() async => calls++;
}
