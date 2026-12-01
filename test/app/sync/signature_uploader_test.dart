import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/database/app_database.dart';
import 'package:kym/app/sync/incremental_puller.dart';
import 'package:kym/app/sync/photo_uploader.dart';
import 'package:kym/app/sync/retry_policy.dart';
import 'package:kym/app/sync/signature_uploader.dart';
import 'package:kym/app/sync/sync_exception.dart';
import 'package:kym/app/sync/sync_service.dart';
import 'package:kym/modules/orders/infra/repositories/signature_repository_impl.dart';
import 'package:kym/modules/sync/infra/services/sync_gateway_impl.dart';

import '../../modules/orders/signature_test.dart'
    show MemorySignatureImageStore;
import 'fake_remote_sync_datasource.dart';
import 'photo_uploader_test.dart'
    show FakeLocalFileStore, FakeRemoteFileStorage;

void main() {
  late AppDatabase db;
  late FakeRemoteSyncDataSource remote;
  late FakeRemoteFileStorage storage;
  late FakeLocalFileStore disk;
  late MemorySignatureImageStore images;
  late SignatureRepositoryImpl signatures;
  late SyncService service;
  var now = DateTime(2026, 12, 1, 14, 48);
  const policy = RetryPolicy();
  final png = Uint8List.fromList([137, 80, 78, 71]);

  SignatureUploader uploader() =>
      SignatureUploader(db: db, remote: storage, files: disk, clock: () => now);

  setUp(() async {
    now = DateTime(2026, 12, 1, 14, 48);
    db = AppDatabase.forTesting(NativeDatabase.memory());
    remote = FakeRemoteSyncDataSource();
    storage = FakeRemoteFileStorage();
    disk = FakeLocalFileStore();
    images = MemorySignatureImageStore();
    signatures = SignatureRepositoryImpl(db, images);
    service = SyncService(
      outbox: db.outboxDao,
      remote: remote,
      uploader: PhotoUploader(db: db, remote: storage, files: disk),
      signatureUploader: uploader(),
      clock: () => now,
    );

    await db.storesDao.upsert(
      StoresCompanion.insert(id: 's1', name: 'Loja', qrToken: 'qr-s1'),
    );
    await db.equipmentsDao.upsert(
      EquipmentsCompanion.insert(
        id: 'e1',
        storeId: 's1',
        name: 'Split',
        qrToken: 'qr-e1',
      ),
    );
    await db.maintenanceOrdersDao.upsert(
      MaintenanceOrdersCompanion.insert(
        id: 'o1',
        equipmentId: 'e1',
        storeId: 's1',
        type: OrderType.preventiva,
        status: const Value(OrderStatus.emAndamento),
        syncedAt: Value(now),
      ),
    );
  });

  tearDown(() async {
    await service.dispose();
    await remote.sessionController.close();
    await db.close();
  });

  Future<void> sign({String user = 'u1'}) async {
    await signatures.save(
      'o1',
      signerName: 'Carlos Menezes',
      png: png,
      signedAt: now,
      actorId: user,
    );
    disk.files.addAll(images.files);
  }

  Future<SignatureEntry> row() async => (await db.signaturesDao.findByOrder('o1'))!;

  test('a linha vai pela fila e o PNG sobe depois dela', () async {
    await sign();

    final result = await service.sync();

    expect(result.sent, 1);
    expect(result.uploaded, 1);
    expect(
      remote.rows['signatures']!.values.single['signer_name'],
      'Carlos Menezes',
    );
    expect(storage.objects['signatures/o1.png'], png);
    expect(storage.contentTypes['signatures/o1.png'], 'image/png');
    expect((await row()).uploadStatus, PhotoUploadStatus.uploaded);
    expect(result.succeeded, isTrue);
  });

  test('sem a linha no servidor o PNG espera', () async {
    await sign();

    final result = await uploader().run(userId: 'u1');

    expect(result.uploaded, 0);
    expect(storage.uploads, isEmpty);
  });

  test('assinatura de outro usuário não sobe com este', () async {
    await sign(user: 'u2');
    await db.outboxDao.markDoneAndSynced(
      (await db.outboxDao.listUnsent()).single,
      now,
    );

    final result = await uploader().run(userId: 'u1');

    expect(result.uploaded, 0);
    expect(storage.uploads, isEmpty);
  });

  test('sem rede interrompe sem gastar tentativa', () async {
    await sign();
    storage.onUpload = (_) => const SyncNetworkException('sem rede');

    final result = await service.sync();

    expect(result.uploadInterruptedBy, isA<SyncNetworkException>());
    expect(result.reachedServer, isTrue);
    final signature = await row();
    expect(signature.uploadStatus, PhotoUploadStatus.pending);
    expect(signature.uploadAttempts, 0);
  });

  test('recusa do servidor gasta tentativa e agenda a próxima', () async {
    await sign();
    storage.onUpload = (_) => const SyncServerException('erro', code: '500');

    final result = await service.sync();

    expect(result.uploadFailed, 1);
    final signature = await row();
    expect(signature.uploadStatus, PhotoUploadStatus.failed);
    expect(signature.uploadAttempts, 1);
    expect(result.nextRetryAt, policy.nextAttemptAt(1, now));

    storage.onUpload = null;
    final early = await uploader().run(userId: 'u1');
    expect(early.uploaded, 0);

    now = policy.nextAttemptAt(1, now)!;
    final later = await uploader().run(userId: 'u1');
    expect(later.uploaded, 1);
  });

  test('arquivo acima do limite vira recusa final', () async {
    await sign();
    storage.onUpload = (_) => const SyncServerException('grande', code: '413');

    await service.sync();

    expect((await row()).uploadStatus, PhotoUploadStatus.rejected);
  });

  test('PNG que sumiu do aparelho vira estado final', () async {
    await sign();
    disk.files.clear();

    final result = await service.sync();

    expect(result.uploadFailed, 0);
    expect((await row()).uploadStatus, PhotoUploadStatus.missing);
  });

  test('PNG que não abre conta como falha comum', () async {
    await sign();
    await service.sync();
    disk.failReads = true;
    await db.signaturesDao.markUploadStatus(
      (await row()).id,
      PhotoUploadStatus.pending,
    );

    final result = await uploader().run(userId: 'u1');

    expect(result.failed, 1);
    expect((await row()).uploadAttempts, 1);
  });

  test('o indicador conta a assinatura e o Tentar de novo a devolve', () async {
    final gateway = SyncGatewayImpl(
      db.outboxDao,
      service,
      db.syncConflictsDao,
      db.photosDao,
      signatures: db.signaturesDao,
    );
    await sign();
    expect(await gateway.watchPendingCount().first, 1);

    storage.onUpload = (_) => const SyncServerException('erro', code: '500');
    await service.sync();
    expect(await gateway.watchPendingCount().first, 1);
    expect(await gateway.watchFailedCount().first, 1);

    await gateway.retryFailed();
    final signature = await row();
    expect(signature.uploadStatus, PhotoUploadStatus.pending);
    expect(signature.uploadAttempts, 0);
    expect(await gateway.watchFailedCount().first, 0);
  });

  test('app fechado no meio do envio volta a pendente', () async {
    await sign();
    await service.sync();
    await db.signaturesDao.markUploadStatus(
      (await row()).id,
      PhotoUploadStatus.uploading,
    );

    expect(await db.signaturesDao.resetUploading(), 1);
    expect((await row()).uploadStatus, PhotoUploadStatus.pending);
  });

  test('tempo esgotado gasta tentativa e o PNG chega a falha', () async {
    await sign();
    storage.onUpload = (_) => const SyncTimeoutException('lento');

    final result = await service.sync();

    final signature = await row();
    expect(signature.uploadStatus, PhotoUploadStatus.failed);
    expect(signature.uploadAttempts, 1);
    expect(result.uploadFailed, 1);
    expect(result.nextRetryAt, now.add(policy.delayFor(1)));
  });

  test('outra assinatura no servidor: a local sai e a do servidor vence',
      () async {
    final pulling = SyncService(
      outbox: db.outboxDao,
      remote: remote,
      puller: IncrementalPuller(db: db, remote: remote, clock: () => now),
      uploader: PhotoUploader(db: db, remote: storage, files: disk),
      signatureUploader: uploader(),
      clock: () => now,
    );
    addTearDown(pulling.dispose);
    await sign();
    final id = (await row()).id;
    remote.onPush = (op) => op.table == 'signatures'
        ? throw const SyncConflictException(
            'a ordem já tem outra assinatura no servidor',
          )
        : null;
    // O que o responsável assinou em outro aparelho.
    for (final (table, data) in [
      ('stores', {'id': 's1', 'name': 'Loja', 'qr_token': 'qr-s1'}),
      (
        'equipment',
        {'id': 'e1', 'store_id': 's1', 'name': 'Split', 'qr_token': 'qr-e1'},
      ),
      (
        'maintenance_orders',
        {
          'id': 'o1',
          'equipment_id': 'e1',
          'store_id': 's1',
          'type': 'preventiva',
          'status': 'em_andamento',
        },
      ),
      (
        'signatures',
        {
          'id': id,
          'order_id': 'o1',
          'signer_name': 'Maria Souza',
          'storage_path': 'signatures/o1.png',
          'signed_at': '2026-11-30T10:00:00.000Z',
        },
      ),
    ]) {
      remote.serverUpsert(table, {
        ...data,
        'active': true,
        'created_at': '2026-11-01T00:00:00.000Z',
        'updated_at': '2026-11-30T10:00:00.000Z',
      });
    }

    final result = await pulling.sync();

    expect(result.conflicts, 1);
    final signature = await row();
    expect(signature.signerName, 'Maria Souza', reason: 'a do servidor vence');
    expect(signature.uploadStatus, PhotoUploadStatus.uploaded);
    expect(signature.localPath, isNull);
    expect(storage.uploads, isEmpty, reason: 'o PNG local não sobe por cima');
  });
}
