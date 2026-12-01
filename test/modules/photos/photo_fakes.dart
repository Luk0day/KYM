import 'dart:io';

import 'package:kym/modules/photos/domain/services/photo_capture_service.dart';

/// Câmera falsa: grava um arquivo pequeno de verdade em [dir].
class FakePhotoCaptureService implements PhotoCaptureService {
  FakePhotoCaptureService(this.dir);

  final Directory dir;

  /// O que a próxima captura faz: `null` grava uma foto; senão lança.
  Object? nextError;
  bool cancelNext = false;
  CapturedPhoto? lost;
  final deleted = <String>[];
  final requests = <PhotoCaptureRequest>[];

  @override
  Future<CapturedPhoto?> capture(PhotoCaptureRequest request) async {
    requests.add(request);
    final error = nextError;
    if (error != null) {
      nextError = null;
      throw error;
    }
    if (cancelNext) {
      cancelNext = false;
      return null;
    }
    final file = File('${dir.path}/${request.photoId}.jpg');
    await file.writeAsBytes(const [0xFF, 0xD8, 0xFF, 0xD9]);
    return CapturedPhoto(request: request, localPath: file.path);
  }

  @override
  Future<CapturedPhoto?> recoverLost() async {
    final photo = lost;
    lost = null;
    return photo;
  }

  @override
  Future<void> delete(String localPath) async {
    deleted.add(localPath);
    final file = File(localPath);
    if (await file.exists()) await file.delete();
  }
}
