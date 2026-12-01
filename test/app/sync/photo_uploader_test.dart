import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/database/app_database.dart';
import 'package:kym/app/sync/incremental_puller.dart';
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
  FakeRemoteFileStorage({this.events});

  final Map<String, Uint8List> objects = {};
  final List<String> uploads = [];
  final Map<String, String> contentTypes = {};
  Object? Function(String path)? onUpload;

  /// Registro compartilhado com a fila, para conferir a ordem dos envios.
  /// Fica aqui, e não no [onUpload], para continuar valendo quando o teste
  /// programa uma falha.
  final List<String>? events;

  @override
  Future<void> upload(
    String path,
    Uint8List bytes, {
    required String contentType,
  }) async {
    uploads.add(path);
    events?.add('file $path');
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

  SyncService build({IncrementalPuller? puller}) => SyncService(
        outbox: db.outboxDao,
        remote: remote,
        puller: puller,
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
    events = [];
    remote = FakeRemoteSyncDataSource();
    storage = FakeRemoteFileStorage(events: events);
    disk = FakeLocalFileStore();
    remote.onPush = (op) => events.add('row ${op.table}/${op.id}');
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

  Future<List<String>> orphans() async =>
      [for (final f in await db.photosDao.listOrphanFiles()) f.path];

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
    storage.onUpload = (_) => const SyncServerException('rls', code: '403');

    final first = await service.sync();

    expect(first.uploadFailed, 1);
    var p = await find('p1');
    expect(p.uploadStatus, PhotoUploadStatus.failed);
    expect(p.uploadAttempts, 1);
    expect(p.uploadError, contains('403'));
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

    expect(result.uploadInterruptedBy, isNotNull);
    expect(
      result.interrupted,
      isFalse,
      reason: 'a fila e a baixada terminaram: a rodada não é offline',
    );
    expect(result.succeeded, isFalse);
    expect(storage.uploads, ['orders/o1/p1.jpg']);
    final p = await find('p1');
    expect(p.uploadStatus, PhotoUploadStatus.pending);
    expect(p.uploadAttempts, 0);
  });

  test('arquivo local ausente vira `missing` sem travar os outros', () async {
    await order();
    await photo('p1', withFile: false);
    await photo('p2');

    final result = await service.sync();

    expect(result.uploadFailed, 0, reason: 'não há o que reenviar');
    expect(result.succeeded, isTrue);
    expect(result.uploaded, 1);
    final p1 = await find('p1');
    expect(p1.uploadStatus, PhotoUploadStatus.missing);
    expect(p1.uploadError, contains('arquivo local não encontrado'));
    expect((await find('p2')).uploadStatus, PhotoUploadStatus.uploaded);
  });

  test('arquivo ausente não prende o indicador em falha', () async {
    final gateway = SyncGatewayImpl(
      db.outboxDao,
      service,
      db.syncConflictsDao,
      db.photosDao,
    );
    await order();
    await photo('p1', withFile: false);

    await service.sync();
    expect(await gateway.watchFailedCount().first, 0);
    expect(await gateway.watchPendingCount().first, 0);

    // "Tentar de novo" não traz de volta: não há o que reenviar.
    await gateway.retryFailed();
    final again = await service.sync();
    expect(again.succeeded, isTrue);
    expect((await find('p1')).uploadStatus, PhotoUploadStatus.missing);
  });

  test('tempo esgotado: gasta tentativa e passa ao próximo arquivo', () async {
    await order();
    await photo('p1');
    await photo('p2');
    storage.onUpload = (path) => path.endsWith('p1.jpg')
        ? const SyncTimeoutException('lento')
        : null;

    final result = await service.sync();

    expect(result.uploadInterruptedBy, isNull);
    expect(result.uploaded, 1);
    expect(result.uploadFailed, 1);
    final p1 = await find('p1');
    expect(p1.uploadStatus, PhotoUploadStatus.failed);
    expect(p1.uploadAttempts, 1);
    expect(result.nextRetryAt, now.add(policy.delayFor(1)));
    expect((await find('p2')).uploadStatus, PhotoUploadStatus.uploaded);
  });

  test('tempo esgotado depois de um envio bem-sucedido gasta tentativa',
      () async {
    await order();
    await photo('p1');
    await photo('p2');
    storage.onUpload = (path) => path.endsWith('p2.jpg')
        ? const SyncTimeoutException('lento')
        : null;

    final result = await service.sync();

    expect(result.uploaded, 1);
    expect(result.uploadFailed, 1);
    expect((await find('p2')).uploadAttempts, 1);
  });

  test('rede parada: dois tempos esgotados seguidos interrompem sem gastar '
      'tentativa', () async {
    await order();
    for (final id in ['p1', 'p2', 'p3']) {
      await photo(id);
    }
    storage.onUpload = (_) => const SyncTimeoutException('parado');

    final result = await service.sync();

    expect(result.uploadInterruptedBy, isA<SyncTimeoutException>());
    expect(result.interrupted, isFalse);
    expect(
      storage.uploads,
      ['orders/o1/p1.jpg', 'orders/o1/p2.jpg'],
      reason: 'não espera o prazo de cada arquivo restante',
    );
    for (final id in ['p1', 'p2', 'p3']) {
      final p = await find(id);
      expect(p.uploadStatus, PhotoUploadStatus.pending, reason: id);
      expect(p.uploadAttempts, 0, reason: id);
    }
  });

  test('um tempo esgotado sem nada subir depois não gasta tentativa',
      () async {
    await order();
    await photo('p1');
    storage.onUpload = (_) => const SyncTimeoutException('lento');

    final result = await service.sync();

    expect(result.uploadInterruptedBy, isA<SyncTimeoutException>());
    final p = await find('p1');
    expect(p.uploadStatus, PhotoUploadStatus.pending);
    expect(p.uploadAttempts, 0);
  });

  test('sem rede no arquivo: a baixada roda mesmo assim', () async {
    await service.dispose();
    service = build(
      puller: IncrementalPuller(
        db: db,
        remote: remote,
        clock: () => now,
        tables: const [],
      ),
    );
    await order();
    await photo('p1');
    storage.onUpload = (_) => const SyncNetworkException('offline');

    final result = await service.sync();

    expect(result.pulled, isNotNull, reason: 'a baixada não pode esperar');
    expect(result.uploadInterruptedBy, isNotNull);
    expect((await find('p1')).uploadStatus, PhotoUploadStatus.pending);
  });

  test('recusa que repetir não resolve vira `rejected`, fora do indicador',
      () async {
    final gateway = SyncGatewayImpl(
      db.outboxDao,
      service,
      db.syncConflictsDao,
      db.photosDao,
    );
    await order();
    await photo('p1');
    storage.onUpload =
        (_) => const SyncServerException('Payload too large', code: '413');

    final result = await service.sync();

    expect(result.uploadFailed, 1);
    expect(result.nextRetryAt, isNull);
    final p = await find('p1');
    expect(p.uploadStatus, PhotoUploadStatus.rejected);
    expect(p.uploadError, contains('413'));
    expect(await gateway.watchFailedCount().first, 0);

    // "Tentar de novo" não reenvia: o Storage recusaria de novo.
    await gateway.retryFailed();
    await service.sync();
    expect(storage.uploads, hasLength(1));
  });

  test('extensão que o bucket não aceita não é enviada', () async {
    await order();
    await photo('p1', ext: 'heic');

    final result = await service.sync();

    expect(result.uploadFailed, 1);
    expect(storage.uploads, isEmpty);
    final p = await find('p1');
    expect(p.uploadStatus, PhotoUploadStatus.rejected);
    expect(p.uploadError, contains('tipo de arquivo'));
  });

  group('arquivos de fotos apagadas', () {
    test('a cascata da ordem apagada libera o arquivo', () async {
      await order();
      await photo('p1');
      await service.sync();
      expect(disk.files.keys, ['/fotos/p1.jpg']);

      // A baixada apaga a ordem que sumiu do servidor; a foto vai junto.
      await db.customStatement(
        "DELETE FROM maintenance_orders WHERE id = 'o1'",
      );
      expect(await db.photosDao.findById('p1'), isNull);

      final result = await service.sync();

      expect(disk.deleted, ['/fotos/p1.jpg']);
      expect(result.uploadFailed, 0);
      expect(await orphans(), isEmpty);
    });

    test('arquivo que nunca subiu fica no aparelho por um tempo', () async {
      await order();
      await photo('p1');
      // Apagada antes de o arquivo subir: é a única cópia da foto.
      await db.customStatement("DELETE FROM photos WHERE id = 'p1'");

      await service.sync();
      expect(disk.deleted, isEmpty);
      expect(await orphans(), ['/fotos/p1.jpg']);

      await db.update(db.orphanFiles).write(
            OrphanFilesCompanion(
              detectedAt: Value(
                now.subtract(
                  PhotoUploader.unsentOrphanRetention + const Duration(days: 1),
                ),
              ),
            ),
          );
      await service.sync();
      expect(disk.deleted, ['/fotos/p1.jpg']);
      expect(await orphans(), isEmpty);
    });

    test('falha ao apagar tenta de novo na próxima rodada', () async {
      await order();
      await photo('p1');
      await service.sync();
      await db.customStatement("DELETE FROM photos WHERE id = 'p1'");
      disk.failDeletes = true;

      await service.sync();
      expect(await orphans(), ['/fotos/p1.jpg']);

      disk.failDeletes = false;
      await service.sync();
      expect(disk.deleted, ['/fotos/p1.jpg']);
      expect(await orphans(), isEmpty);
    });

    test('caminho que voltou a ter foto não é apagado', () async {
      await order();
      await photo('p1');
      await service.sync();
      await db.customStatement("DELETE FROM photos WHERE id = 'p1'");
      // A mesma foto chega de novo, com o mesmo arquivo.
      await photo('p1');

      await service.sync();

      expect(disk.deleted, isEmpty);
      expect(await orphans(), isEmpty);
    });
  });

  test('arquivo que existe mas não abre é falha comum, que pode passar',
      () async {
    await order();
    await photo('p1');
    disk.failReads = true;

    final result = await service.sync();

    expect(result.uploadFailed, 1);
    expect(storage.uploads, isEmpty);
    var p = await find('p1');
    expect(p.uploadStatus, PhotoUploadStatus.failed);
    expect(p.uploadAttempts, 1);

    disk.failReads = false;
    now = now.add(policy.delayFor(1));
    await service.sync();
    p = await find('p1');
    expect(p.uploadStatus, PhotoUploadStatus.uploaded);
  });

  test('arquivo vazio é falha comum', () async {
    await order();
    await photo('p1');
    disk.files['/fotos/p1.jpg'] = Uint8List(0);

    await service.sync();

    final p = await find('p1');
    expect(p.uploadStatus, PhotoUploadStatus.failed);
    expect(p.uploadError, contains('vazio'));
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

    test('alteração da linha na fila não conta a foto duas vezes', () async {
      final gateway = SyncGatewayImpl(
        db.outboxDao,
        service,
        db.syncConflictsDao,
        db.photosDao,
      );
      await order();
      await photo('p1');
      storage.onUpload = (_) => const SyncNetworkException('offline');
      await service.sync();
      expect(await gateway.watchPendingCount().first, 1, reason: 'o arquivo');

      // A linha muda offline: a foto passa a contar pela fila.
      await db.outboxDao.enqueue(
        userId: 'u1',
        operation: OutboxOperation.update,
        entity: OutboxEntity.photo,
        entityId: 'p1',
        payload: {'id': 'p1', 'kind': 'antes'},
      );

      expect(await gateway.watchPendingCount().first, 1);
    });
  });

  test('tipo do arquivo pela extensão', () {
    expect(PhotoUploader.contentTypeFor('a/b.JPG'), 'image/jpeg');
    expect(PhotoUploader.contentTypeFor('a/b.jpeg'), 'image/jpeg');
    expect(PhotoUploader.contentTypeFor('a/b.png'), 'image/png');
    expect(PhotoUploader.contentTypeFor('a/b.webp'), 'image/webp');
    expect(PhotoUploader.contentTypeFor('a/b.heic'), isNull);
    expect(PhotoUploader.contentTypeFor('a/b'), isNull);
  });
}
