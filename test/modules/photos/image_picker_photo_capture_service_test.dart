import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:kym/app/storage/key_value_store.dart';
import 'package:kym/app/storage/storage_keys.dart';
import 'package:kym/modules/photos/domain/entities/order_photo.dart';
import 'package:kym/modules/photos/domain/services/photo_capture_service.dart';
import 'package:kym/modules/photos/external/services/image_picker_photo_capture_service.dart';

void main() {
  late Directory temp;
  late Directory docs;
  late InMemoryKeyValueStore pending;

  const request = PhotoCaptureRequest(
    photoId: 'p1',
    orderId: 'o1',
    kind: ServicePhotoKind.antes,
  );

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('kym_picker_');
    docs = await Directory('${temp.path}/docs').create();
    pending = InMemoryKeyValueStore();
  });

  tearDown(() => temp.delete(recursive: true));

  Future<XFile> pickedFile() async {
    final file = File('${temp.path}/picked.jpg');
    await file.writeAsBytes(const [0xFF, 0xD8, 0xFF, 0xD9]);
    return XFile(file.path);
  }

  ImagePickerPhotoCaptureService service({
    Future<XFile?> Function()? pick,
    Future<LostDataResponse> Function()? retrieveLost,
    bool supportsLostData = true,
  }) => ImagePickerPhotoCaptureService(
    pending,
    pick: pick ?? pickedFile,
    retrieveLost: retrieveLost ?? () async => LostDataResponse.empty(),
    documentsDirectory: () async => docs,
    supportsLostData: supportsLostData,
  );

  final sep = Platform.pathSeparator;

  test('copia a foto para documentos/photos/<id>.jpg e limpa o temporário', () async {
    final photo = (await service().capture(request))!;

    expect(photo.localPath, '${docs.path}${sep}photos${sep}p1.jpg');
    expect(File(photo.localPath).existsSync(), isTrue);
    expect(File('${temp.path}/picked.jpg').existsSync(), isFalse);
    expect(photo.request, request);
    expect(await pending.read(StorageKeys.pendingPhotoCapture), isNull);
  });

  test('guarda o pedido enquanto a câmera está aberta', () async {
    String? during;
    await service(
      pick: () async {
        during = await pending.read(StorageKeys.pendingPhotoCapture);
        return pickedFile();
      },
    ).capture(request);

    expect(during, contains('"photoId":"p1"'));
    expect(during, contains('"kind":"antes"'));
  });

  test('cancelar devolve null', () async {
    expect(await service(pick: () async => null).capture(request), isNull);
    expect(await pending.read(StorageKeys.pendingPhotoCapture), isNull);
  });

  test('câmera negada, sem câmera e outros erros viram PhotoCaptureFailure', () async {
    final cases = {
      'camera_access_denied': PhotoCaptureFailureType.permissionDenied,
      'no_available_camera': PhotoCaptureFailureType.unavailable,
      'qualquer': PhotoCaptureFailureType.unexpected,
    };
    for (final MapEntry(key: code, value: type) in cases.entries) {
      await expectLater(
        service(
          pick: () async => throw PlatformException(code: code),
        ).capture(request),
        throwsA(isA<PhotoCaptureFailure>().having((f) => f.type, 'type', type)),
        reason: code,
      );
    }
    expect(await pending.read(StorageKeys.pendingPhotoCapture), isNull);
  });

  test('falta de espaço vira noSpace', () async {
    final failing = ImagePickerPhotoCaptureService(
      pending,
      pick: pickedFile,
      documentsDirectory: () async => throw const FileSystemException(
        'sem espaço',
        '',
        OSError('No space left on device', 28),
      ),
    );

    await expectLater(
      failing.capture(request),
      throwsA(
        isA<PhotoCaptureFailure>().having(
          (f) => f.type,
          'type',
          PhotoCaptureFailureType.noSpace,
        ),
      ),
    );
  });

  group('recoverLost', () {
    test('recupera a foto com o pedido guardado', () async {
      await pending.write(
        StorageKeys.pendingPhotoCapture,
        '{"photoId":"p9","orderId":"o1","kind":"depois"}',
      );
      final file = await pickedFile();

      final photo = (await service(
        retrieveLost: () async => LostDataResponse(file: file),
      ).recoverLost())!;

      expect(photo.request.photoId, 'p9');
      expect(photo.request.kind, ServicePhotoKind.depois);
      expect(File(photo.localPath).existsSync(), isTrue);
      expect(await pending.read(StorageKeys.pendingPhotoCapture), isNull);
    });

    test('nada perdido, sem pedido, pedido inválido ou erro: null', () async {
      expect(await service().recoverLost(), isNull);

      final file = await pickedFile();
      expect(
        await service(
          retrieveLost: () async => LostDataResponse(file: file),
        ).recoverLost(),
        isNull,
        reason: 'sem pedido guardado',
      );

      await pending.write(StorageKeys.pendingPhotoCapture, 'não é json');
      expect(
        await service(
          retrieveLost: () async => LostDataResponse(file: file),
        ).recoverLost(),
        isNull,
      );

      expect(
        await service(retrieveLost: () async => throw Exception()).recoverLost(),
        isNull,
      );
    });

    test('fora do Android não consulta', () async {
      var called = false;
      final photo = await service(
        supportsLostData: false,
        retrieveLost: () async {
          called = true;
          return LostDataResponse.empty();
        },
      ).recoverLost();

      expect(photo, isNull);
      expect(called, isFalse);
    });
  });

  test('delete apaga e não falha se o arquivo já não existe', () async {
    final photo = (await service().capture(request))!;

    await service().delete(photo.localPath);
    await service().delete(photo.localPath);

    expect(File(photo.localPath).existsSync(), isFalse);
  });

  test('InMemoryKeyValueStore apaga', () async {
    final KeyValueStore store = InMemoryKeyValueStore();
    await store.write('a', 'b');
    await store.delete('a');
    expect(await store.read('a'), isNull);
  });
}
