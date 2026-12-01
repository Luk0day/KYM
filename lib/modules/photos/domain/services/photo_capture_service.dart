import '../entities/order_photo.dart';

/// Pedido de foto. Fica guardado durante a captura para recuperar a foto se o
/// sistema encerrar o app enquanto a câmera está aberta (Android).
class PhotoCaptureRequest {
  const PhotoCaptureRequest({
    required this.photoId,
    required this.orderId,
    required this.kind,
  });

  final String photoId;
  final String orderId;
  final ServicePhotoKind kind;
}

/// Foto já reduzida e copiada para a pasta do app.
class CapturedPhoto {
  const CapturedPhoto({required this.request, required this.localPath});

  final PhotoCaptureRequest request;
  final String localPath;
}

enum PhotoCaptureFailureType {
  /// A câmera foi negada ao app.
  permissionDenied,

  /// Sem espaço para guardar a foto.
  noSpace,

  /// O aparelho não tem câmera disponível.
  unavailable,
  unexpected,
}

class PhotoCaptureFailure implements Exception {
  const PhotoCaptureFailure(this.type);

  final PhotoCaptureFailureType type;

  @override
  String toString() => 'PhotoCaptureFailure: ${type.name}';
}

/// Câmera e arquivos das fotos. A implementação usa `image_picker` e
/// `path_provider`; trocar o pacote não muda os casos de uso.
abstract interface class PhotoCaptureService {
  /// Abre a câmera, reduz a foto e a guarda no aparelho. Devolve `null` se a
  /// pessoa cancelar. Lança [PhotoCaptureFailure].
  Future<CapturedPhoto?> capture(PhotoCaptureRequest request);

  /// Foto tirada antes de o sistema encerrar o app, se houver.
  Future<CapturedPhoto?> recoverLost();

  /// Apaga o arquivo; não é erro se ele já não existe.
  Future<void> delete(String localPath);
}
