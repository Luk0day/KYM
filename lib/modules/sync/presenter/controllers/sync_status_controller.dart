import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

import '../../domain/entities/sync_status.dart';
import '../../domain/usecases/dismiss_sync_conflicts.dart';
import '../../domain/usecases/retry_sync.dart';
import '../../domain/usecases/sync_on_reconnect.dart';
import '../../domain/usecases/watch_sync_status.dart';

/// Estado global da sincronização (B21), único no app. Liga o gatilho de
/// reconexão ao ser criado e o desliga no `dispose`.
class SyncStatusController extends ChangeNotifier {
  SyncStatusController(
    WatchSyncStatus watch,
    this._reconnect,
    this._retry, {
    this._dismissConflicts,
  }) {
    _subscription = watch().listen(
      _update,
      onError: (Object error, StackTrace stack) => developer.log(
        'falha ao observar a sincronização',
        name: 'kym.sync',
        error: error,
        stackTrace: stack,
      ),
    );
    _reconnect?.start();
  }

  /// Sem sincronização (modo fake): o indicador fica neutro.
  SyncStatusController.unavailable()
      : _reconnect = null,
        _retry = null,
        _dismissConflicts = null,
        _status = SyncStatus.unavailable;

  final SyncOnReconnect? _reconnect;
  final RetrySync? _retry;
  final DismissSyncConflicts? _dismissConflicts;
  StreamSubscription<SyncStatus>? _subscription;

  // Modo real: até as fontes emitirem, aguarda (não diz "desligada").
  SyncStatus _status = const SyncStatus(phase: SyncPhase.waiting);
  bool _retrying = false;
  bool _disposed = false;

  SyncStatus get status => _status;

  /// "Tentar de novo" em andamento.
  bool get isRetrying => _retrying;

  bool get canRetry => _retry != null && !_retrying;

  void _update(SyncStatus status) {
    if (_disposed || status == _status) return;
    _status = status;
    notifyListeners();
  }

  /// Devolve à fila as operações recusadas e sincroniza. Retorna `false` se
  /// deu erro inesperado; falta de rede e recusas aparecem no [status].
  Future<bool> retry() async {
    final retry = _retry;
    if (retry == null || _retrying) return false;
    _retrying = true;
    notifyListeners();
    try {
      await retry();
      return true;
    } catch (error, stack) {
      developer.log(
        'falha ao tentar sincronizar de novo',
        name: 'kym.sync',
        error: error,
        stackTrace: stack,
      );
      return false;
    } finally {
      _retrying = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// "Entendi" dos avisos de conflito (B22). Retorna `false` se deu erro.
  Future<bool> dismissConflicts() async {
    final dismiss = _dismissConflicts;
    if (dismiss == null) return false;
    try {
      await dismiss();
      return true;
    } catch (error, stack) {
      developer.log(
        'falha ao dispensar os avisos de conflito',
        name: 'kym.sync',
        error: error,
        stackTrace: stack,
      );
      return false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_subscription?.cancel());
    unawaited(_reconnect?.stop());
    super.dispose();
  }
}
