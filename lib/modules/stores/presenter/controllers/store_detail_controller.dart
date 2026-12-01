import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../domain/entities/store.dart';
import '../../domain/usecases/watch_store_code_rejected.dart';
import '../../domain/usecases/watch_store_detail.dart';

enum StoreDetailStatus { loading, ready, notFound, error }

class StoreDetailController extends ChangeNotifier {
  StoreDetailController(this._watchStoreDetail, {this._watchCodeRejected});

  final WatchStoreDetail _watchStoreDetail;

  /// Recusa do servidor por código repetido (B29). Nulo: não observa.
  final WatchStoreCodeRejected? _watchCodeRejected;

  StoreDetailStatus _status = StoreDetailStatus.loading;
  Store? _store;
  String? _id;
  StreamSubscription<Store?>? _subscription;
  StreamSubscription<bool>? _rejectionSubscription;
  bool _codeRejected = false;
  bool _disposed = false;

  StoreDetailStatus get status => _status;
  Store? get store => _store;

  /// O servidor recusou a loja por código repetido: ela não sobe até o
  /// gestor trocar o código.
  bool get codeRejected => _codeRejected;

  /// Começa a observar a loja. Mesmo id de novo não faz nada.
  void load(String id) {
    if (_subscription != null && _id == id) return;
    _id = id;
    _subscribe();
  }

  void retry() {
    if (_id == null) return;
    _status = StoreDetailStatus.loading;
    _notify();
    _subscribe();
  }

  void _subscribe() {
    _rejectionSubscription?.cancel();
    _rejectionSubscription = _watchCodeRejected?.call(_id!).listen(
      (rejected) {
        if (rejected == _codeRejected) return;
        _codeRejected = rejected;
        _notify();
      },
      // Só o aviso depende disto: um erro aqui não derruba a tela.
      onError: (Object _) {},
    );
    _subscription?.cancel();
    _subscription = _watchStoreDetail(_id!).listen(
      (store) {
        _store = store;
        _status = store == null
            ? StoreDetailStatus.notFound
            : StoreDetailStatus.ready;
        _notify();
      },
      onError: (Object _) {
        _status = StoreDetailStatus.error;
        _notify();
      },
    );
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _subscription?.cancel();
    _rejectionSubscription?.cancel();
    super.dispose();
  }
}
