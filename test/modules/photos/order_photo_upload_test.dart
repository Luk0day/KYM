import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/database/app_database.dart';
import 'package:kym/app/sync/external/io_local_file_store.dart';
import 'package:kym/app/sync/incremental_puller.dart';
import 'package:kym/app/sync/infra/file_stores.dart';
import 'package:kym/app/sync/photo_uploader.dart';
import 'package:kym/app/sync/sync_service.dart';
import 'package:kym/modules/photos/domain/entities/order_photo.dart';
import 'package:kym/modules/photos/domain/usecases/order_photo_usecases.dart';
import 'package:kym/modules/photos/infra/repositories/order_photo_repository_impl.dart';

import '../../app/sync/fake_remote_sync_datasource.dart';
import '../../app/sync/server_rows.dart';
import 'photo_fakes.dart';

/// Storage com a política `has_own_photo_record` (B05): só aceita o arquivo
/// que já tem o registro em `photos`.
class _Storage implements RemoteFileStorage {
  _Storage(this._remote);

  final FakeRemoteSyncDataSource _remote;
  final files = <String, Uint8List>{};

  @override
  Future<void> upload(
    String path,
    Uint8List bytes, {
    required String contentType,
  }) async {
    final rows = _remote.rows['photos']?.values ?? const [];
    final hasRecord = rows.any(
      (r) =>
          r['storage_path'] == path && r['created_by'] == _remote.userId,
    );
    if (!hasRecord) throw StateError('arquivo sem registro em photos');
    files[path] = bytes;
  }
}

void main() {
  late AppDatabase db;
  late Directory dir;
  late FakeRemoteSyncDataSource remote;
  late _Storage storage;
  late SyncService service;
  late AddOrderPhoto add;
  late RemoveOrderPhoto remove;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    dir = await Directory.systemTemp.createTemp('kym_upload_');
    remote = FakeRemoteSyncDataSource()
      ..serverUpsert('stores', serverStore('s1'))
      ..serverUpsert('equipment', serverEquipment('e1', 's1'))
      ..serverUpsert('maintenance_orders', serverOrder('o1', 'e1', 's1'));
    // Como o default do Postgres.
    remote.afterApply = (op) =>
        remote.rows[op.table]![op.id]!['updated_at'] = stamp(5);
    storage = _Storage(remote);
    service = SyncService(
      outbox: db.outboxDao,
      remote: remote,
      puller: IncrementalPuller(db: db, remote: remote),
      uploader: PhotoUploader(
        db: db,
        remote: storage,
        files: const IoLocalFileStore(),
      ),
    );
    final capture = FakePhotoCaptureService(dir);
    final repository = OrderPhotoRepositoryImpl(db);
    var nextId = 0;
    add = AddOrderPhoto(capture, repository, idGenerator: () => 'p${++nextId}');
    remove = RemoveOrderPhoto(capture, repository);
    await service.sync();
  });

  tearDown(() async {
    await service.dispose();
    await remote.sessionController.close();
    await db.close();
    await dir.delete(recursive: true);
  });

  Future<OrderPhoto> take() async => (await add(
    orderId: 'o1',
    kind: ServicePhotoKind.depois,
    userId: 'u1',
  ))!;

  test('a foto tirada chega ao servidor e ao Storage', () async {
    final photo = await take();

    final result = await service.sync();

    expect(result.failed, 0);
    expect(remote.rows['photos']!.keys, [photo.id]);
    expect(storage.files.keys, ['orders/o1/${photo.id}.jpg']);
    final row = (await db.photosDao.findById(photo.id))!;
    expect(row.uploadStatus, PhotoUploadStatus.uploaded);
    expect(row.localPath, photo.localPath);
  });

  test('a reconciliação completa mantém a foto enviada', () async {
    final photo = await take();
    await service.sync();

    await service.sync(fullPull: true);

    expect(
      (await db.photosDao.findById(photo.id))!.localPath,
      photo.localPath,
    );
  });

  test('a foto excluída antes do envio não chega ao servidor', () async {
    final photo = await take();
    await remove(photo.id);

    final result = await service.sync(fullPull: true);

    expect(result.sent, 0);
    expect(remote.rows['photos'], anyOf(isNull, isEmpty));
    expect(storage.files, isEmpty);
    expect(await db.photosDao.findById(photo.id), isNull);
  });
}
