import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../../../../app/storage/key_value_store.dart';
import '../../../../app/storage/storage_keys.dart';
import '../../domain/entities/order_photo.dart';
import '../../domain/services/photo_capture_service.dart';

/// Câmera do sistema pelo `image_picker`. A foto sai reduzida (lado maior de
/// até 1600 px, qualidade 70: cerca de 200 a 400 KB) e é copiada para
/// `<documentos do app>/photos/<photoId>.jpg`. Ela não vai para a galeria.
class ImagePickerPhotoCaptureService implements PhotoCaptureService {
  ImagePickerPhotoCaptureService(
    this._pending, {
    Future<XFile?> Function()? pick,
    Future<LostDataResponse> Function()? retrieveLost,
    Future<Directory> Function()? documentsDirectory,
    bool? supportsLostData,
  }) : _pick = pick ?? _pickFromCamera,
       _retrieveLost = retrieveLost ?? ImagePicker().retrieveLostData,
       _documents = documentsDirectory ?? getApplicationDocumentsDirectory,
       _supportsLostData =
           supportsLostData ?? defaultTargetPlatform == TargetPlatform.android;

  static const double maxWidth = 1600;
  static const int imageQuality = 70;

  /// ENOSPC no Linux/Android e ERROR_DISK_FULL no Windows.
  static const _noSpaceCodes = {28, 112};

  final KeyValueStore _pending;
  final Future<XFile?> Function() _pick;
  final Future<LostDataResponse> Function() _retrieveLost;
  final Future<Directory> Function() _documents;
  final bool _supportsLostData;

  static Future<XFile?> _pickFromCamera() => ImagePicker().pickImage(
    source: ImageSource.camera,
    maxWidth: maxWidth,
    maxHeight: maxWidth,
    imageQuality: imageQuality,
    requestFullMetadata: false,
  );

  @override
  Future<CapturedPhoto?> capture(PhotoCaptureRequest request) async {
    await _pending.write(StorageKeys.pendingPhotoCapture, _encode(request));
    try {
      final XFile? file;
      try {
        file = await _pick();
      } on PlatformException catch (e) {
        throw PhotoCaptureFailure(_typeOf(e));
      }
      if (file == null) return null;
      return CapturedPhoto(
        request: request,
        localPath: await _keep(file, request),
      );
    } finally {
      await _pending.delete(StorageKeys.pendingPhotoCapture);
    }
  }

  @override
  Future<CapturedPhoto?> recoverLost() async {
    if (!_supportsLostData) return null;
    // Quase sempre vem vazio: só então se olha a foto pendente guardada.
    final LostDataResponse response;
    try {
      response = await _retrieveLost();
    } catch (_) {
      return null;
    }
    final file = response.file;
    if (response.isEmpty || file == null) return null;
    final raw = await _pending.read(StorageKeys.pendingPhotoCapture);
    final request = raw == null ? null : _decode(raw);
    if (request == null) return null;
    try {
      return CapturedPhoto(
        request: request,
        localPath: await _keep(file, request),
      );
    } finally {
      await _pending.delete(StorageKeys.pendingPhotoCapture);
    }
  }

  @override
  Future<void> delete(String localPath) async {
    try {
      await File(localPath).delete();
    } on PathNotFoundException {
      // já não existe
    }
  }

  Future<String> _keep(XFile file, PhotoCaptureRequest request) async {
    try {
      final base = await _documents();
      final dir = Directory('${base.path}${Platform.pathSeparator}photos');
      await dir.create(recursive: true);
      final target =
          '${dir.path}${Platform.pathSeparator}${request.photoId}.jpg';
      await file.saveTo(target);
      // A cópia temporária do image_picker não é mais necessária.
      try {
        await File(file.path).delete();
      } catch (_) {}
      return target;
    } on FileSystemException catch (e) {
      throw PhotoCaptureFailure(
        _noSpaceCodes.contains(e.osError?.errorCode)
            ? PhotoCaptureFailureType.noSpace
            : PhotoCaptureFailureType.unexpected,
      );
    }
  }

  static PhotoCaptureFailureType _typeOf(PlatformException e) =>
      switch (e.code) {
        'camera_access_denied' => PhotoCaptureFailureType.permissionDenied,
        'no_available_camera' => PhotoCaptureFailureType.unavailable,
        _ => PhotoCaptureFailureType.unexpected,
      };

  static String _encode(PhotoCaptureRequest r) => jsonEncode({
    'photoId': r.photoId,
    'orderId': r.orderId,
    'kind': r.kind.name,
  });

  static PhotoCaptureRequest? _decode(String raw) {
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return PhotoCaptureRequest(
        photoId: map['photoId'] as String,
        orderId: map['orderId'] as String,
        kind: ServicePhotoKind.values.byName(map['kind'] as String),
      );
    } catch (_) {
      return null;
    }
  }
}
