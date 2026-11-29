import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/database/app_database.dart';
import 'package:kym/app/sync/infra/file_stores.dart';
import 'package:kym/app/sync/photo_uploader.dart';
import 'package:kym/app/sync/retry_policy.dart';
import 'package:kym/app/sync/sync_exception.dart';
import 'package:kym/app/sync/sync_service.dart';
import 'package:kym/modules/sync/infra/services/sync_gateway_impl.dart';

import 'fake_remote_sync_datasource.dart';

/// Bucket de mentira: guarda os arquivos por caminho e deixa o teste
/// programar falhas.
class FakeRemoteFileStorage implements RemoteFileStorage {
  final Map<String, Uint8List> objects = {};
  final List<String> uploads = [];
  final Map<String, String> contentTypes = {};
  Object? Function(String path)? onUpload;

  @override
  Future<void> upload(
    String path,
    Uint8List bytes, {
    required String contentType,
  }) async {
    uploads.add(path);
    final error = onUpload?.call(path);
    if (error != null) throw error;
    objects[path] = bytes;
    contentTypes[path] = contentType;
  }
}

/// Disco de mentira.
class FakeLocalFileStore implements LocalFileStore {
  final Map<String, Uint8List> files = {};
  final List<String> deleted = [];
  bool failReads = false;
  bool failDeletes = false;

  @override
  Future<Uint8List?> read(String path) async {
    if (failReads) throw const FileSystemLikeException();
    return files[path];
  }

  @override
  Future<void> delete(String path) async {
    if (failDeletes) throw const FileSystemLikeException();
    files.remove(path);
    deleted.add(path);
  }
}

class FileSystemLikeException implements Exception {
  const FileSystemLikeException();
}

void main() {
  late AppDatabase db;
  late FakeRemoteSyncDataSource remote;
  late FakeRemoteFileStorage storage;
  late FakeLocalFileStore disk;
  late SyncService service;
  var now = DateTime(2026, 11, 29, 14);
  const policy = RetryPolicy();

  /// Registro de ordem de eventos: linha enviada pela fila e arquivo enviado.
  late List<String> events;

  SyncService build() => SyncService(
        outbox: db.outboxDao,
        remote: remote,
        uploader: PhotoUploader(
          db: db,
          remote: storage,
          files: disk,
          clock: () => now,
        ),
        clock: () => now,
      );

  setUp(() async {
    now = DateTime(2026, 11, 29, 14);
    db = AppDatabase.forTesting(NativeDatabase.memory());
    remote = FakeRemoteSyncDataSource();
    storage = FakeRemoteFileStorage();
    disk = FakeLocalFileStore();
    events = [];
    remote.onPush = (op) => events.add('row ${op.table}/${op.id}');
    final previous = storage.onUpload;
    storage.onUpload = (path) {
      events.add('file $path');
      return previous?.call(path);
    };
    service = build();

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
  });

  tearDown(() async {
    await service.dispose();
    await remote.sessionController.close();
    await db.close();
  });

  /// Ordem já no servidor (sincronizada) ou nova, criada offline.
  Future<void> order({
    String id = 'o1',
    bool offline = false,
    OrderStatus status = OrderStatus.emAndamento,
  }) async {
    await db.maintenanceOrdersDao.upsert(
      MaintenanceOrdersCompanion.insert(
        id: id,
        equipmentId: 'e1',
        storeId: 's1',
        type: OrderType.corretiva,
        status: Value(status),
        syncedAt: Value(offline ? null : now),
      ),
    );
    if (offline) {
      await db.outboxDao.enqueue(
        userId: 'u1',
        operation: OutboxOperation.insert,
        entity: OutboxEntity.maintenanceOrder,
        entityId: id,
        payload: {
          'id': id,
          'equipmentId': 'e1',
          'storeId': 's1',
          'type': 'corretiva',
          'status': status.dbValue,
        },
      );
    }
  }

  /// Foto tirada offline: arquivo no disco, linha no Drift e na outbox.
  Future<void> photo(
    String id, {
    String orderId = 'o1',
    String createdBy = 'u1',
    bool withFile = true,
    String ext = 'jpg',
  }) async {
    final localPath = '/fotos/$id.$ext';
    if (withFile) disk.files[localPath] = Uint8List.fromList([1, 2, 3]);
    await db.photosDao.upsert(
      PhotosCompanion.insert(
        id: id,
        orderId: orderId,
        storagePath: 'orders/$orderId/$id.$ext',
        localPath: Value(localPath),
        createdBy: Value(createdBy),
      ),
    );
    await db.outboxDao.enqueue(
      userId: createdBy,
      operation: OutboxOperation.insert,
      entity: OutboxEntity.photo,
      entityId: id,
      payload: {
        'id': id,
        'orderId': orderId,
        'storagePath': 'orders/$orderId/$id.$ext',
        'kind': 'depois',
        'createdBy': createdBy,
      },
    );
  }

  Future<Photo> find(String id) async => (await db.photosDao.findById(id))!;

  test('ordem nova → linha da foto → arquivo, nessa ordem', () async {
    await order(offline: true);
    await photo('p1');

    final result = await service.sync();

    expect(events, [
      'row maintenance_orders/o1',
      'row photos/p1',
      'file orders/o1/p1.jpg',
    ]);
    expect(result.uploaded, 1);
    expect(storage.objects.keys, ['orders/o1/p1.jpg']);
    expect(storage.contentTypes['orders/o1/p1.jpg'], 'image/jpeg');
    final p = await find('p1');
    expect(p.uploadStatus, PhotoUploadStatus.uploaded);
    expect(p.syncedAt, now);
    expect(p.localPath, '/fotos/p1.jpg', reason: 'a ordem não terminou');
  });

  test('três fotos sobem e ficam ligadas à ordem', () async {
    await order();
    for (final id in ['p1', 'p2', 'p3']) {
      await photo(id);
    }

    final result = await service.sync();

    expect(result.sent, 3);
    expect(result.uploaded, 3);
    expect(remote.rows['photos']!.keys, unorderedEquals(['p1', 'p2', 'p3']));
    expect(storage.objects, hasLength(3));
  });

  test('linha recusada: o arquivo não sobe', () async {
    await order();
    await photo('p1');
    remote.onPush = (_) => throw const SyncServerException('rls');

    final result = await service.sync();

    expect(result.failed, 1);
    expect(storage.uploads, isEmpty);
    expect((await find('p1')).uploadStatus, PhotoUploadStatus.pending);
  });

  test('erro do servidor no arquivo: falha, espera e tenta de novo', () async {
    await order();
    await photo('p1');
    storage.onUpload = (_) => const SyncServerException('413', code: '413');

    final first = await service.sync();

    expect(first.uploadFailed, 1);
    var p = await find('p1');
    expect(p.uploadStatus, PhotoUploadStatus.failed);
    expect(p.uploadAttempts, 1);
    expect(p.uploadError, contains('413'));
    expect(first.nextRetryAt, now.add(policy.delayFor(1)));

    // Antes da hora: não tenta.
    storage.onUpload = null;
    await service.sync();
    expect(storage.uploads, hasLength(1));

    now = now.add(policy.delayFor(1));
    final retry = await service.sync();

    expect(retry.uploaded, 1);
    p = await find('p1');
    expect(p.uploadStatus, PhotoUploadStatus.uploaded);
    expect(p.uploadError, isNull);
  });

  test('sem rede no arquivo: para sem gastar tentativa', () async {
    await order();
    await photo('p1');
    await photo('p2');
    storage.onUpload = (_) => const SyncNetworkException('offline');

    final result = await service.sync();

    expect(result.interrupted, isTrue);
    expect(storage.uploads, ['orders/o1/p1.jpg']);
    final p = await find('p1');
    expect(p.uploadStatus, PhotoUploadStatus.pending);
    expect(p.uploadAttempts, 0);
  });

  test('arquivo local ausente vira falha sem travar os outros', () async {
    await order();
    await photo('p1', withFile: false);
    await photo('p2');

    final result = await service.sync();

    expect(result.uploadFailed, 1);
    expect(result.uploaded, 1);
    final p1 = await find('p1');
    expect(p1.uploadStatus, PhotoUploadStatus.failed);
    expect(p1.uploadError, contains('arquivo local não encontrado'));
    expect(p1.uploadAttempts, policy.maxAttempts, reason: 'não adianta repetir');
    expect((await find('p2')).uploadStatus, PhotoUploadStatus.uploaded);
  });

  test('arquivo ilegível conta como ausente', () async {
    await order();
    await photo('p1');
    disk.failReads = true;

    final result = await service.sync();

    expect(result.uploadFailed, 1);
    expect(storage.uploads, isEmpty);
  });

  test('app fechado no meio do envio: reenvia sem duplicar', () async {
    await order();
    await photo('p1');
    await service.sync();
    // Simula o arquivo já no bucket e a foto presa em `uploading`.
    await db.photosDao.markUploadStatus('p1', PhotoUploadStatus.uploading);

    final reopened = build();
    final result = await reopened.sync();
    await reopened.dispose();

    expect(result.uploaded, 1);
    expect(storage.uploads, ['orders/o1/p1.jpg', 'orders/o1/p1.jpg']);
    expect(storage.objects, hasLength(1));
  });

  test('foto de outro usuário espera o dono', () async {
    await order();
    await photo('p1', createdBy: 'u2');
    // A linha é do u2 e também fica na fila; aqui ela já foi enviada.
    await db.outboxDao.markDoneAndSynced(
      (await db.outboxDao.listPending()).single,
      now,
    );

    final result = await service.sync();

    expect(result.uploaded, 0);
    expect(storage.uploads, isEmpty);
  });

  test('ordem concluída e sincronizada: o arquivo local é apagado', () async {
    await order(status: OrderStatus.concluida);
    await order(id: 'o2');
    await photo('p1');
    await photo('p2', orderId: 'o2', ext: 'png');

    await service.sync();

    expect(disk.deleted, ['/fotos/p1.jpg']);
    expect((await find('p1')).localPath, isNull);
    expect((await find('p2')).localPath, '/fotos/p2.png');
    expect(storage.contentTypes['orders/o2/p2.png'], 'image/png');
  });

  test('falha ao apagar o arquivo local mantém o caminho', () async {
    await order(status: OrderStatus.cancelada);
    await photo('p1');
    disk.failDeletes = true;

    await service.sync();

    expect((await find('p1')).localPath, '/fotos/p1.jpg');
  });

  group('indicador (B21)', () {
    test('cada foto conta uma vez nas pendências, e as falhas somam',
        () async {
      final gateway = SyncGatewayImpl(
        db.outboxDao,
        service,
        db.syncConflictsDao,
        db.photosDao,
      );
      await order();
      await photo('p1');
      expect(await gateway.watchPendingCount().first, 1, reason: 'a linha');

      storage.onUpload = (_) => const SyncServerException('x');
      await service.sync();
      expect(await gateway.watchPendingCount().first, 1, reason: 'o arquivo');
      expect(await gateway.watchFailedCount().first, 1);

      await gateway.retryFailed();
      final p = await find('p1');
      expect(p.uploadStatus, PhotoUploadStatus.pending);
      expect(p.uploadAttempts, 0);
      expect(await gateway.watchFailedCount().first, 0);
    });
  });

  test('tipo do arquivo pela extensão', () {
    expect(PhotoUploader.contentTypeFor('a/b.JPG'), 'image/jpeg');
    expect(PhotoUploader.contentTypeFor('a/b.png'), 'image/png');
    expect(PhotoUploader.contentTypeFor('a/b.webp'), 'image/webp');
    expect(PhotoUploader.contentTypeFor('a/b'), 'image/jpeg');
  });
}
