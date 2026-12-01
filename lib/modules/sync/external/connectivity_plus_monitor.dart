import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

import '../domain/services/connectivity_monitor.dart';

/// Monitor de rede com o `connectivity_plus`: online se houver qualquer
/// conexão (Wi-Fi, dados, cabo, VPN...).
///
/// Se o plugin falhar, supõe online: quem confirma a internet é a própria
/// sincronização, que cai para offline no primeiro erro de rede.
class ConnectivityPlusMonitor implements ConnectivityMonitor {
  ConnectivityPlusMonitor([Connectivity? connectivity])
      : _connectivity = connectivity ?? Connectivity();

  final Connectivity _connectivity;

  static bool isOnline(List<ConnectivityResult> results) =>
      results.any((r) => r != ConnectivityResult.none);

  @override
  Stream<bool> watchOnline() {
    StreamSubscription<List<ConnectivityResult>>? changes;
    bool? last;
    late final StreamController<bool> controller;

    void emit(bool online) {
      if (online == last || controller.isClosed) return;
      last = online;
      controller.add(online);
    }

    controller = StreamController<bool>(
      onListen: () {
        // Assina antes de consultar, para não perder uma mudança no meio.
        changes = _connectivity.onConnectivityChanged.listen(
          (results) => emit(isOnline(results)),
          onError: (Object _) => emit(last ?? true),
        );
        _connectivity.checkConnectivity().then(
          // Se uma mudança chegou antes da consulta, ela é mais nova.
          (results) {
            if (last == null) emit(isOnline(results));
          },
          onError: (Object _) {
            if (last == null) emit(true);
          },
        );
      },
      onCancel: () => changes?.cancel(),
    );
    return controller.stream;
  }
}
