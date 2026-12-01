import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/database/app_database.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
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
    await db.maintenanceOrdersDao.upsert(
      MaintenanceOrdersCompanion.insert(
        id: 'o1',
        equipmentId: 'e1',
        storeId: 's1',
        type: OrderType.corretiva,
        syncedAt: Value(DateTime(2026, 11, 29)),
      ),
    );
  });

  tearDown(() => db.close());

  Future<int> enqueue(String id, String? userId) => db.outboxDao.enqueue(
        operation: OutboxOperation.update,
        entity: OutboxEntity.store,
        entityId: id,
        userId: userId,
        payload: {'id': id},
      );

  Future<void> photo(
    String id, {
    String? createdBy,
    String? localPath = '/fotos/x.jpg',
    PhotoUploadStatus status = PhotoUploadStatus.pending,
    bool synced = true,
  }) =>
      db.photosDao.upsert(
        PhotosCompanion.insert(
          id: id,
          orderId: 'o1',
          storagePath: 'orders/o1/$id.jpg',
          localPath: Value(localPath),
          createdBy: Value(createdBy),
          uploadStatus: Value(status),
          syncedAt: Value(synced ? DateTime(2026, 11, 29) : null),
        ),
      );

  group('outbox por dono', () {
    test('divide entre o usuário atual e os outros', () async {
      await enqueue('a', 'u1');
      await enqueue('b', 'u1');
      await enqueue('c', 'u2');

      final count = await db.outboxDao.countUnsentByOwner('u1');

      expect(count, (own: 2, others: 1, refused: 0));
    });

    test('item sem dono conta como do usuário atual', () async {
      await enqueue('a', null);
      await enqueue('b', 'u2');

      expect(
        await db.outboxDao.countUnsentByOwner('u1'),
        (own: 1, others: 1, refused: 0),
      );
    });

    test('sem sessão, tudo é próprio', () async {
      await enqueue('a', 'u1');
      await enqueue('b', 'u2');
      await enqueue('c', null);

      expect(
        await db.outboxDao.countUnsentByOwner(null),
        (own: 3, others: 0, refused: 0),
      );
    });

    test(
      'segue as mesmas regras do indicador: concluídos ficam de fora',
      () async {
        final done = await enqueue('a', 'u1');
        final failed = await enqueue('b', 'u2');
        await enqueue('c', 'u1');
        await db.outboxDao.markDone(done);
        await db.outboxDao.markFailed(failed, 'erro');

        final count = await db.outboxDao.countUnsentByOwner('u1');

        expect(count, (own: 1, others: 1, refused: 0));
        expect(
          count.own + count.others,
          await db.outboxDao.watchPendingCount().first,
        );
      },
    );

    test('recusados pelo servidor contam à parte, só os próprios', () async {
      final mine = await enqueue('a', 'u1');
      await enqueue('b', 'u1');
      final theirs = await enqueue('c', 'u2');
      await db.outboxDao.markFailed(mine, '[42501] RLS');
      await db.outboxDao.markFailed(theirs, '[42501] RLS');

      expect(
        await db.outboxDao.countUnsentByOwner('u1'),
        (own: 2, others: 1, refused: 1),
      );
    });
  });

  group('arquivos das fotos por dono', () {
    test(
      'divide entre o usuário atual e os outros; sem dono é próprio',
      () async {
        await photo('p1', createdBy: 'u1');
        await photo('p2', createdBy: 'u2');
        await photo('p3', createdBy: null);

        final count = await db.photosDao.countPendingUploadsByOwner('u1');

        // A sem dono não sobe pelo envio dos arquivos: conta como recusada.
        expect(count, (own: 2, others: 1, refused: 1));
        expect(
          count.own + count.others,
          await db.photosDao.watchPendingUploadCount().first,
        );
      },
    );

    test('sem sessão, tudo é próprio', () async {
      await photo('p1', createdBy: 'u2');

      expect(await db.photosDao.countPendingUploadsByOwner(null), (
        own: 1,
        others: 0,
        refused: 0,
      ));
    });

    test('arquivo próprio recusado conta à parte', () async {
      await photo('p1', createdBy: 'u1', status: PhotoUploadStatus.failed);
      await photo('p2', createdBy: 'u1');

      expect(await db.photosDao.countPendingUploadsByOwner('u1'), (
        own: 2,
        others: 0,
        refused: 1,
      ));
    });

    test(
      'ignora enviadas, sem arquivo, perdidas e linha fora do servidor',
      () async {
        await photo('p1', createdBy: 'u2', status: PhotoUploadStatus.uploaded);
        await photo('p2', createdBy: 'u2', localPath: null);
        await photo('p3', createdBy: 'u2', status: PhotoUploadStatus.missing);
        await photo('p4', createdBy: 'u2', synced: false);
        await photo('p5', createdBy: 'u2', status: PhotoUploadStatus.failed);

        expect(await db.photosDao.countPendingUploadsByOwner('u1'), (
          own: 0,
          others: 1,
          refused: 0,
        ));
      },
    );

    test('foto com operação esperando na outbox conta só lá', () async {
      await photo('p1', createdBy: 'u2');
      await db.outboxDao.enqueue(
        operation: OutboxOperation.update,
        entity: OutboxEntity.photo,
        entityId: 'p1',
        userId: 'u2',
        payload: {'id': 'p1'},
      );

      expect(await db.photosDao.countPendingUploadsByOwner('u1'), (
        own: 0,
        others: 0,
        refused: 0,
      ));
      expect(
        await db.outboxDao.countUnsentByOwner('u1'),
        (own: 0, others: 1, refused: 0),
      );
    });
  });
  group('PNGs das assinaturas por dono', () {
    Future<void> signature(
      String orderId, {
      String? createdBy,
      PhotoUploadStatus status = PhotoUploadStatus.pending,
    }) async {
      await db.maintenanceOrdersDao.upsert(
        MaintenanceOrdersCompanion.insert(
          id: orderId,
          equipmentId: 'e1',
          storeId: 's1',
          type: OrderType.preventiva,
        ),
      );
      await db.signaturesDao.upsert(
        SignaturesCompanion.insert(
          id: 'sig-$orderId',
          orderId: orderId,
          signerName: 'Carlos',
          storagePath: 'signatures/$orderId.png',
          localPath: Value('signatures/$orderId-1.png'),
          signedAt: DateTime(2026, 12, 1),
          createdBy: Value(createdBy),
          uploadStatus: Value(status),
          syncedAt: Value(DateTime(2026, 12, 1)),
        ),
      );
    }

    test('dividem como as fotos; sem dono e recusado contam à parte',
        () async {
      await signature('oa', createdBy: 'u1');
      await signature('ob', createdBy: 'u1', status: PhotoUploadStatus.failed);
      await signature('oc', createdBy: 'u2');
      await signature('od');

      expect(await db.signaturesDao.countPendingUploadsByOwner('u1'), (
        own: 3,
        others: 1,
        refused: 2,
      ));
    });
  });
}
