import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../stores/domain/entities/store.dart';
import '../../domain/usecases/watch_qr_stores.dart';

enum QrStoresStatus { loading, ready, error }

class QrStoresController extends ChangeNotifier {
  QrStoresController(this._watchStores, this._filterStores);

  final WatchQrStores _watchStores;
  final FilterQrStores _filterStores;

  QrStoresStatus _status = QrStoresStatus.loading;
  List<Store> _all = const [];
  String _query = '';
  bool _disposed = false;
  StreamSubscription<List<Store>>? _subscription;

  QrStoresStatus get status => _status;

  /// Total de lojas, sem a busca.
  int get total => _all.length;

  String get query => _query;

  List<Store> get stores => _filterStores(_all, _query);

  /// Chamar de novo não faz nada.
  void load() {
    if (_subscription != null) return;
    _subscribe();
  }

  void retry() {
    _status = QrStoresStatus.loading;
    notifyListeners();
    _subscribe();
  }

  void setQuery(String query) {
    if (query == _query) return;
    _query = query;
    notifyListeners();
  }

  void _subscribe() {
    _subscription?.cancel();
    _subscription = _watchStores().listen(
      (stores) {
        _all = stores;
        _status = QrStoresStatus.ready;
        notifyListeners();
      },
      onError: (Object _) {
        _status = QrStoresStatus.error;
        notifyListeners();
      },
    );
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _subscription?.cancel();
    super.dispose();
  }
}
