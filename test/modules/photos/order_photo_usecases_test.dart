import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/database/app_database.dart';
import 'package:kym/modules/photos/domain/entities/order_photo.dart';
import 'package:kym/modules/photos/domain/repositories/order_photo_repository.dart';
import 'package:kym/modules/photos/domain/services/photo_capture_service.dart';
import 'package:kym/modules/photos/domain/usecases/order_photo_usecases.dart';
import 'package:kym/modules/photos/infra/repositories/order_photo_repository_impl.dart';
import 'package:mocktail/mocktail.dart';

import 'photo_fakes.dart';

class _MockRepository extends Mock implements OrderPhotoRepository {}

Matcher _failure(OrderPhotoFailureType type) =>
    throwsA(isA<OrderPhotoFailure>().having((f) => f.type, 'type', type));

void main() {
  late AppDatabase db;
  late Directory dir;
  late FakePhotoCaptureService capture;
  late OrderPhotoRepositoryImpl repository;
  late AddOrderPhoto add;
  late RemoveOrderPhoto remove;
  late RecoverLostOrderPhoto recover;
  var nextId = 0;
  final now = DateTime(2026, 11, 28, 14, 2);

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    dir = await Directory.systemTemp.createTemp('kym_photos_');
    capture = FakePhotoCaptureService(dir);
    repository = OrderPhotoRepositoryImpl(db);
    nextId = 0;
    add = AddOrderPhoto(
      capture,
      repository,
      idGenerator: () => 'p${++nextId}',
      clock: () => now,
    );
    remove = RemoveOrderPhoto(capture, repository);
    recover = RecoverLostOrderPhoto(capture, repository, clock: () => now);

    await db.storesDao.upsert(
      StoresCompanion.insert(id: 's1', name: 'Loja', qrToken: 'qr-s1'),
    );
    await db.equipmentsDao.upsert(
      EquipmentsCompanion.insert(
        id: 'e1',
        storeId: 's1',
        name: 'Freezer',
        qrToken: 'qr-e1',
      ),
    );
    for (final id in ['o1', 'o2']) {
      await db.maintenanceOrdersDao.upsert(
        MaintenanceOrdersCompanion.insert(
          id: id,
          equipmentId: 'e1',
          storeId: 's1',
          type: OrderType.preventiva,
        ),
      );
    }
  });

  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  Future<OrderPhoto?> addTo(
    String orderId, {
    ServicePhotoKind kind = ServicePhotoKind.depois,
  }) => add(orderId: orderId, kind: kind, userId: 'tec');

  group('AddOrderPhoto', () {
    test('guarda a foto pendente com o caminho do Storage', () async {
      final photo = (await addTo('o1', kind: ServicePhotoKind.antes))!;

      expect(photo.id, 'p1');
      expect(photo.storagePath, 'orders/o1/p1.jpg');
      expect(photo.kind, ServicePhotoKind.antes);
      expect(photo.uploaded, isFalse);
      expect(File(photo.localPath!).existsSync(), isTrue);

      final row = (await db.photosDao.findById('p1'))!;
      expect(row.uploadStatus, PhotoUploadStatus.pending);
      expect(row.storagePath, 'orders/o1/p1.jpg');
      expect(row.kind, PhotoKind.antes);
      expect(row.createdBy, 'tec');
      expect(row.localPath, photo.localPath);
      expect(row.takenAt, now);
    });

    test('enfileira o registro da foto para o servidor', () async {
      await addTo('o1', kind: ServicePhotoKind.antes);

      final [entry] = await db.outboxDao.listPending();
      expect(entry.entity, OutboxEntity.photo);
      expect(entry.operation, OutboxOperation.insert);
      expect(entry.entityId, 'p1');
      expect(entry.userId, 'tec');
      // As colunas e os valores que a RLS de photos (B05) confere.
      expect(jsonDecode(entry.payload), {
        'id': 'p1',
        'order_id': 'o1',
        'storage_path': 'orders/o1/p1.jpg',
        'kind': 'antes',
        'taken_at': now.toUtc().toIso8601String(),
        'created_by': 'tec',
      });
    });

    test('foto que não entra no banco também não entra na fila', () async {
      // Ordem fora do aparelho: a chave estrangeira recusa a foto.
      await expectLater(addTo('nada'), throwsA(anything));

      expect(await db.outboxDao.listUnsent(), isEmpty);
    });

    test('câmera cancelada não grava nada', () async {
      capture.cancelNext = true;

      expect(await addTo('o1'), isNull);
      expect(await db.photosDao.listByOrder('o1'), isEmpty);
      expect(await db.outboxDao.listUnsent(), isEmpty);
    });

    test('limite de $maxPhotosPerOrder fotos por ordem', () async {
      for (var i = 0; i < maxPhotosPerOrder; i++) {
        await addTo('o1');
      }

      await expectLater(addTo('o1'), _failure(OrderPhotoFailureType.limitReached));
      expect(capture.requests, hasLength(maxPhotosPerOrder));
      expect(await addTo('o2'), isNotNull, reason: 'o limite é por ordem');
    });

    test('falha da câmera é repassada', () async {
      capture.nextError = const PhotoCaptureFailure(
        PhotoCaptureFailureType.permissionDenied,
      );

      await expectLater(addTo('o1'), throwsA(isA<PhotoCaptureFailure>()));
    });

    test('falha ao gravar no banco apaga o arquivo', () async {
      final mock = _MockRepository();
      registerFallbackValue(
        OrderPhoto(
          id: 'x',
          orderId: 'x',
          storagePath: 'x',
          kind: ServicePhotoKind.depois,
          takenAt: now,
          uploaded: false,
        ),
      );
      when(() => mock.countByOrder(any())).thenAnswer((_) async => 0);
      when(
        () => mock.add(any(), createdBy: any(named: 'createdBy')),
      ).thenThrow(StateError('disco'));
      final failing = AddOrderPhoto(capture, mock, idGenerator: () => 'px');

      await expectLater(
        failing(orderId: 'o1', kind: ServicePhotoKind.depois, userId: 'tec'),
        throwsStateError,
      );
      expect(capture.deleted, ['${dir.path}/px.jpg']);
      expect(File('${dir.path}/px.jpg').existsSync(), isFalse);
    });
  });

  group('RemoveOrderPhoto', () {
    test('apaga o arquivo, a linha e o item da fila', () async {
      final photo = (await addTo('o1'))!;
      await addTo('o1');

      await remove(photo.id);

      expect(await db.photosDao.findById(photo.id), isNull);
      expect(File(photo.localPath!).existsSync(), isFalse);
      final [other] = await db.outboxDao.listUnsent();
      expect(other.entityId, 'p2');
    });

    test('envio recusado: a foto sai da fila junto', () async {
      final photo = (await addTo('o1'))!;
      final [entry] = await db.outboxDao.listPending();
      await db.outboxDao.markFailed(entry.id, 'recusado');

      await remove(photo.id);

      expect(await db.outboxDao.listUnsent(), isEmpty);
    });

    test('registro já no servidor, arquivo ainda não: não é excluída', () async {
      final photo = (await addTo('o1'))!;
      final [entry] = await db.outboxDao.listPending();
      await db.outboxDao.markDoneAndSynced(entry, now);

      await expectLater(
        remove(photo.id),
        _failure(OrderPhotoFailureType.alreadyUploaded),
      );
      expect(await db.photosDao.findById(photo.id), isNotNull);
      expect(File(photo.localPath!).existsSync(), isTrue);
    });

    test('durante o envio não é excluída', () async {
      final photo = (await addTo('o1'))!;
      final [entry] = await db.outboxDao.listPending();
      await db.outboxDao.markProcessing(entry.id);

      await expectLater(
        remove(photo.id),
        _failure(OrderPhotoFailureType.sending),
      );
      expect(await db.photosDao.findById(photo.id), isNotNull);
      expect(await db.outboxDao.findById(entry.id), isNotNull);
      expect(File(photo.localPath!).existsSync(), isTrue);
    });

    test('envio que termina depois de a tela ler a foto', () async {
      final photo = (await addTo('o1'))!;
      await (db.update(db.photos)..where((p) => p.id.equals(photo.id))).write(
        PhotosCompanion(syncedAt: Value(now)),
      );

      expect(await repository.remove(photo.id), isFalse);
      expect(await db.photosDao.findById(photo.id), isNotNull);
    });

    test('foto já enviada não é excluída', () async {
      final photo = (await addTo('o1'))!;
      await db.photosDao.markUploadStatus(photo.id, PhotoUploadStatus.uploaded);

      await expectLater(
        remove(photo.id),
        _failure(OrderPhotoFailureType.alreadyUploaded),
      );
      expect(await db.photosDao.findById(photo.id), isNotNull);
    });

    test('foto inexistente', () async {
      await expectLater(remove('nada'), _failure(OrderPhotoFailureType.notFound));
    });
  });

  group('RecoverLostOrderPhoto', () {
    Future<CapturedPhoto> lostFor(String orderId, String photoId) async {
      final file = File('${dir.path}/$photoId.jpg');
      await file.writeAsBytes(const [1, 2, 3]);
      return CapturedPhoto(
        request: PhotoCaptureRequest(
          photoId: photoId,
          orderId: orderId,
          kind: ServicePhotoKind.antes,
        ),
        localPath: file.path,
      );
    }

    test('foto perdida desta ordem é associada', () async {
      capture.lost = await lostFor('o1', 'lost-1');

      final photo = await recover(orderId: 'o1', userId: 'tec');

      expect(photo!.id, 'lost-1');
      expect((await db.photosDao.findById('lost-1'))!.kind, PhotoKind.antes);
    });

    test('foto perdida de outra ordem fica de fora', () async {
      capture.lost = await lostFor('o2', 'lost-2');

      expect(await recover(orderId: 'o1', userId: 'tec'), isNull);
      expect(await db.photosDao.findById('lost-2'), isNull);
    });

    test('nada perdido', () async {
      expect(await recover(orderId: 'o1', userId: 'tec'), isNull);
    });

    test('já gravada não duplica', () async {
      final photo = (await addTo('o1'))!;
      capture.lost = CapturedPhoto(
        request: PhotoCaptureRequest(
          photoId: photo.id,
          orderId: 'o1',
          kind: ServicePhotoKind.depois,
        ),
        localPath: photo.localPath!,
      );

      expect(await recover(orderId: 'o1', userId: 'tec'), isNull);
      expect(await db.photosDao.listByOrder('o1'), hasLength(1));
    });

    test('ordem já no limite descarta o arquivo recuperado', () async {
      for (var i = 0; i < maxPhotosPerOrder; i++) {
        await addTo('o1');
      }
      final lost = await lostFor('o1', 'lost-3');
      capture.lost = lost;

      expect(await recover(orderId: 'o1', userId: 'tec'), isNull);
      expect(File(lost.localPath).existsSync(), isFalse);
    });
  });

  test('WatchOrderPhotos acompanha as fotos da ordem, na ordem tirada', () async {
    final emitted = <List<String>>[];
    final sub = WatchOrderPhotos(repository)('o1').listen(
      (photos) => emitted.add([for (final p in photos) p.id]),
    );
    await pumpEventQueue();

    await addTo('o1');
    await pumpEventQueue();
    await addTo('o2');
    await pumpEventQueue();

    expect(emitted.first, isEmpty);
    expect(emitted.last, ['p1']);
    await sub.cancel();
  });

  test('falhas descrevem o tipo', () {
    expect(
      const OrderPhotoFailure(OrderPhotoFailureType.limitReached).toString(),
      'OrderPhotoFailure: limitReached',
    );
    expect(
      const PhotoCaptureFailure(PhotoCaptureFailureType.noSpace).toString(),
      'PhotoCaptureFailure: noSpace',
    );
  });
}
