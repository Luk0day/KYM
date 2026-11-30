import 'dart:async';
import 'dart:developer' as developer;

import '../services/connectivity_monitor.dart';
import '../services/sync_gateway.dart';

/// Sincroniza quando a rede volta (offline → online), depois de [delay] com
/// a rede de pé, para não disparar várias vezes quando ela oscila. Se cair de
/// novo antes, não dispara. O primeiro valor do monitor não conta como volta:
/// a sincronização ao abrir o app já é feita pelo serviço.
class SyncOnReconnect {
  SyncOnReconnect(
    this._monitor,
    this._gateway, {
    this.delay = const Duration(seconds: 2),
  });

  final ConnectivityMonitor _monitor;
  final SyncGateway _gateway;
  final Duration delay;

  StreamSubscription<bool>? _subscription;
  Timer? _pending;

  bool get isStarted => _subscription != null;

  void start() {
    if (_subscription != null) return;
    bool? previous;
    _subscription = _monitor.watchOnline().listen((online) {
      final reconnected = previous == false && online;
      previous = online;
      if (!online) {
        _cancelPending();
      } else if (reconnected) {
        _cancelPending();
        _pending = Timer(delay, () {
          _pending = null;
          // Erro inesperado (Drift, por exemplo) não pode virar exceção
          // solta na zona; o indicador segue pelo estado do serviço.
          unawaited(
            _gateway.syncNow().catchError(
              (Object error, StackTrace stack) => developer.log(
                'falha ao sincronizar na volta da rede',
                name: 'kym.sync',
                error: error,
                stackTrace: stack,
              ),
            ),
          );
        });
      }
    });
  }

  Future<void> stop() async {
    _cancelPending();
    final subscription = _subscription;
    _subscription = null;
    await subscription?.cancel();
  }

  void _cancelPending() {
    _pending?.cancel();
    _pending = null;
  }
}
