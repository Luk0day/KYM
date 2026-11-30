import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../domain/entities/store_qr_sheet.dart';
import '../../domain/usecases/watch_store_qr_sheet.dart';

enum StoreQrCodesStatus { loading, ready, notFound, error }

class StoreQrCodesController extends ChangeNotifier {
  StoreQrCodesController(this._watchSheet);

  final WatchStoreQrSheet _watchSheet;

  StoreQrCodesStatus _status = StoreQrCodesStatus.loading;
  StoreQrSheet? _sheet;
  String? _storeId;
  bool _disposed = false;
  StreamSubscription<StoreQrSheet?>? _subscription;

  StoreQrCodesStatus get status => _status;
  StoreQrSheet? get sheet => _sheet;

  void load(String storeId) {
    if (_storeId == storeId && _subscription != null) return;
    _storeId = storeId;
    _subscribe();
  }

  void retry() {
    final id = _storeId;
    if (id == null) return;
    _status = StoreQrCodesStatus.loading;
    notifyListeners();
    _subscribe();
  }

  void _subscribe() {
    _subscription?.cancel();
    _subscription = _watchSheet(_storeId!).listen(
      (sheet) {
        _sheet = sheet;
        _status = sheet == null
            ? StoreQrCodesStatus.notFound
            : StoreQrCodesStatus.ready;
        notifyListeners();
      },
      onError: (Object _) {
        _status = StoreQrCodesStatus.error;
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
