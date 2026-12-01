import '../entities/order_photo.dart';
import '../repositories/order_photo_repository.dart';
import '../services/photo_capture_service.dart';

/// Até 6 fotos por ordem: o bastante como evidência e leve para enviar com
/// sinal ruim.
const int maxPhotosPerOrder = 6;

enum OrderPhotoFailureType {
  /// Já tem [maxPhotosPerOrder] fotos.
  limitReached,

  /// Já no servidor: excluir aqui deixaria o aparelho e ele diferentes.
  alreadyUploaded,

  /// O envio começou: só dá para saber se ela pode ser excluída no fim dele.
  sending,
  notFound,
}

class OrderPhotoFailure implements Exception {
  const OrderPhotoFailure(this.type);

  final OrderPhotoFailureType type;

  @override
  String toString() => 'OrderPhotoFailure: ${type.name}';
}

class WatchOrderPhotos {
  WatchOrderPhotos(this._repository);

  final OrderPhotoRepository _repository;

  Stream<List<OrderPhoto>> call(String orderId) =>
      _repository.watchByOrder(orderId);
}

/// Tira a foto e a associa à ordem, pendente de envio. Devolve `null` se a
/// câmera foi cancelada. Lança [OrderPhotoFailure] ou [PhotoCaptureFailure].
class AddOrderPhoto {
  AddOrderPhoto(
    this._capture,
    this._repository, {
    required this._idGenerator,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final PhotoCaptureService _capture;
  final OrderPhotoRepository _repository;
  final String Function() _idGenerator;
  final DateTime Function() _clock;

  Future<OrderPhoto?> call({
    required String orderId,
    required ServicePhotoKind kind,
    required String userId,
  }) async {
    if (await _repository.countByOrder(orderId) >= maxPhotosPerOrder) {
      throw const OrderPhotoFailure(OrderPhotoFailureType.limitReached);
    }
    final captured = await _capture.capture(
      PhotoCaptureRequest(
        photoId: _idGenerator(),
        orderId: orderId,
        kind: kind,
      ),
    );
    if (captured == null) return null;
    return _save(_capture, _repository, captured, userId, _clock());
  }
}

/// Recupera a foto tirada para [orderId] antes de o sistema encerrar o app
/// (Android com pouca memória). Foto de outra ordem fica para quando ela abrir.
class RecoverLostOrderPhoto {
  RecoverLostOrderPhoto(
    this._capture,
    this._repository, {
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final PhotoCaptureService _capture;
  final OrderPhotoRepository _repository;
  final DateTime Function() _clock;

  Future<OrderPhoto?> call({
    required String orderId,
    required String userId,
  }) async {
    final lost = await _capture.recoverLost();
    if (lost == null) return null;
    if (lost.request.orderId != orderId) return null;
    if (await _repository.findById(lost.request.photoId) != null) return null;
    if (await _repository.countByOrder(orderId) >= maxPhotosPerOrder) {
      await _capture.delete(lost.localPath);
      return null;
    }
    return _save(_capture, _repository, lost, userId, _clock());
  }
}

Future<OrderPhoto> _save(
  PhotoCaptureService capture,
  OrderPhotoRepository repository,
  CapturedPhoto captured,
  String userId,
  DateTime now,
) async {
  final request = captured.request;
  final photo = OrderPhoto(
    id: request.photoId,
    orderId: request.orderId,
    localPath: captured.localPath,
    storagePath: OrderPhoto.storagePathFor(request.orderId, request.photoId),
    kind: request.kind,
    takenAt: now,
    uploaded: false,
  );
  try {
    await repository.add(photo, createdBy: userId);
  } catch (_) {
    // Sem a linha no banco, o arquivo ficaria órfão no aparelho.
    await capture.delete(captured.localPath);
    rethrow;
  }
  return photo;
}

/// Exclui a foto (arquivo, linha e item da fila), só se o servidor ainda não a
/// conhece.
class RemoveOrderPhoto {
  RemoveOrderPhoto(this._capture, this._repository);

  final PhotoCaptureService _capture;
  final OrderPhotoRepository _repository;

  Future<void> call(String photoId) async {
    final photo = await _repository.findById(photoId);
    if (photo == null) {
      throw const OrderPhotoFailure(OrderPhotoFailureType.notFound);
    }
    if (!photo.canDelete) {
      throw const OrderPhotoFailure(OrderPhotoFailureType.alreadyUploaded);
    }
    if (!await _repository.remove(photoId)) {
      throw const OrderPhotoFailure(OrderPhotoFailureType.sending);
    }
    final path = photo.localPath;
    if (path != null) await _capture.delete(path);
  }
}
