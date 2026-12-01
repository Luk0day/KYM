import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../scanner/domain/usecases/open_app_settings.dart';
import '../../domain/entities/order_photo.dart';
import '../../domain/services/photo_capture_service.dart';
import '../../domain/usecases/order_photo_usecases.dart';

/// Avisos da seção de fotos.
enum OrderPhotosNotice {
  permissionDenied,
  noSpace,
  cameraUnavailable,
  limitReached,
  captureFailed,
  alreadyUploaded,
  deleteFailed,
}

class OrderPhotosController extends ChangeNotifier {
  OrderPhotosController(
    this._watch,
    this._add,
    this._remove,
    this._recover,
    this._openSettings, {
    required this.userId,
  });

  final WatchOrderPhotos _watch;
  final AddOrderPhoto _add;
  final RemoveOrderPhoto _remove;
  final RecoverLostOrderPhoto _recover;
  final OpenAppSettings _openSettings;

  /// Quem tira as fotos (o técnico logado).
  final String? userId;

  String? _orderId;
  StreamSubscription<List<OrderPhoto>>? _subscription;
  List<OrderPhoto> _photos = const [];
  ServicePhotoKind _kind = ServicePhotoKind.depois;
  OrderPhotosNotice? _notice;
  bool _busy = false;
  bool _disposed = false;

  List<OrderPhoto> get photos => _photos;

  /// Tipo das próximas fotos; padrão "depois".
  ServicePhotoKind get kind => _kind;
  OrderPhotosNotice? get notice => _notice;

  /// Câmera aberta ou gravando.
  bool get busy => _busy;

  bool get canAdd => !_busy && _photos.length < maxPhotosPerOrder;

  void load(String orderId) {
    if (_orderId == orderId && _subscription != null) return;
    _orderId = orderId;
    _subscription?.cancel();
    _subscription = _watch(orderId).listen((photos) {
      _photos = photos;
      _notify();
    }, onError: (Object _) {});
    _recoverLost(orderId);
  }

  Future<void> _recoverLost(String orderId) async {
    final user = userId;
    if (user == null) return;
    try {
      await _recover(orderId: orderId, userId: user);
    } catch (_) {
      // Sem a foto recuperada, a pessoa pode tirar outra.
    }
  }

  void selectKind(ServicePhotoKind kind) {
    if (kind == _kind) return;
    _kind = kind;
    _notify();
  }

  void dismissNotice() {
    if (_notice == null) return;
    _notice = null;
    _notify();
  }

  /// Abre a câmera. Devolve se uma foto foi guardada.
  Future<bool> add() async {
    final orderId = _orderId;
    final user = userId;
    if (orderId == null || user == null || _busy) return false;
    _busy = true;
    _notice = null;
    _notify();
    try {
      final photo = await _add(orderId: orderId, kind: _kind, userId: user);
      return photo != null;
    } on OrderPhotoFailure catch (f) {
      _notice = f.type == OrderPhotoFailureType.limitReached
          ? OrderPhotosNotice.limitReached
          : OrderPhotosNotice.captureFailed;
    } on PhotoCaptureFailure catch (f) {
      _notice = switch (f.type) {
        PhotoCaptureFailureType.permissionDenied =>
          OrderPhotosNotice.permissionDenied,
        PhotoCaptureFailureType.noSpace => OrderPhotosNotice.noSpace,
        PhotoCaptureFailureType.unavailable =>
          OrderPhotosNotice.cameraUnavailable,
        PhotoCaptureFailureType.unexpected => OrderPhotosNotice.captureFailed,
      };
    } catch (_) {
      _notice = OrderPhotosNotice.captureFailed;
    } finally {
      _busy = false;
      _notify();
    }
    return false;
  }

  Future<bool> remove(OrderPhoto photo) async {
    _notice = null;
    if (!photo.canDelete) {
      _notice = OrderPhotosNotice.alreadyUploaded;
      _notify();
      return false;
    }
    try {
      await _remove(photo.id);
      _notify();
      return true;
    } on OrderPhotoFailure catch (f) {
      _notice = f.type == OrderPhotoFailureType.alreadyUploaded
          ? OrderPhotosNotice.alreadyUploaded
          : OrderPhotosNotice.deleteFailed;
    } catch (_) {
      _notice = OrderPhotosNotice.deleteFailed;
    }
    _notify();
    return false;
  }

  Future<bool> openSettings() => _openSettings();

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _subscription?.cancel();
    super.dispose();
  }
}
