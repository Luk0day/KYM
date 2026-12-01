import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/database/app_database.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<int> enqueue(String entityId) => db.outboxDao.enqueue(
        operation: OutboxOperation.insert,
        entity: OutboxEntity.photo,
        entityId: entityId,
        userId: 'u1',
        payload: {'id': entityId},
      );

  Future<OutboxEntry> entry(int id) async => (await db.outboxDao.findById(id))!;

  Future<void> failTimes(int id, int times) async {
    for (var i = 0; i < times; i++) {
      await db.outboxDao.markFailed(id, 'erro $i');
    }
  }

  test('listRetryable traz pendentes e falhos com tentativas, em ordem',
      () async {
    final pending = await enqueue('a');
    final retryable = await enqueue('b');
    final exhausted = await enqueue('c');
    final done = await enqueue('d');
    final processing = await enqueue('e');
    await failTimes(retryable, 2);
    await failTimes(exhausted, 5);
    await db.outboxDao.markDone(done);
    await db.outboxDao.markProcessing(processing);

    final items = await db.outboxDao.listRetryable(maxAttempts: 5);
    expect(items.map((e) => e.id), [pending, retryable]);

    final dead = await db.outboxDao.listExhausted(maxAttempts: 5);
    expect(dead.map((e) => e.id), [exhausted]);
  });

  test('só o envio que termina grava a hora da tentativa', () async {
    final failed = await enqueue('a');
    final done = await enqueue('b');
    final processing = await enqueue('c');
    final at = DateTime(2026, 11, 18, 9, 30);

    await db.outboxDao.markFailed(failed, 'erro', at: at);
    await db.outboxDao.markDone(done, at: at);
    await db.outboxDao.markProcessing(processing);

    expect((await entry(failed)).lastAttemptAt, at);
    expect((await entry(done)).lastAttemptAt, at);
    final inFlight = await entry(processing);
    expect(inFlight.status, OutboxStatus.processing);
    expect(inFlight.lastAttemptAt, isNull);
  });

  group('discardUnsent', () {
    Future<bool> discard(String id) =>
        db.outboxDao.discardUnsent(OutboxEntity.photo, id);

    test('tira pendentes e falhos só do registro', () async {
      final pending = await enqueue('a');
      final failed = await enqueue('a');
      final other = await enqueue('b');
      await failTimes(failed, 5);

      expect(await discard('a'), isTrue);

      expect(await db.outboxDao.findById(pending), isNull);
      expect(await db.outboxDao.findById(failed), isNull);
      expect(await db.outboxDao.findById(other), isNotNull);
    });

    test('mantém os concluídos e o mesmo id em outra entidade', () async {
      final done = await enqueue('a');
      await db.outboxDao.markDone(done);
      final order = await db.outboxDao.enqueue(
        operation: OutboxOperation.update,
        entity: OutboxEntity.maintenanceOrder,
        entityId: 'a',
        userId: 'u1',
        payload: {'id': 'a'},
      );

      expect(await discard('a'), isTrue);

      expect(await db.outboxDao.findById(done), isNotNull);
      expect(await db.outboxDao.findById(order), isNotNull);
    });

    test('não tira nada se algum está sendo enviado', () async {
      final processing = await enqueue('a');
      final pending = await enqueue('a');
      await db.outboxDao.markProcessing(processing);

      expect(await discard('a'), isFalse);

      expect(await db.outboxDao.findById(processing), isNotNull);
      expect(await db.outboxDao.findById(pending), isNotNull);
    });

    test('item descartado não entra mais em envio', () async {
      final id = await enqueue('a');
      await discard('a');

      expect(await db.outboxDao.markProcessing(id), isFalse);
    });
  });

  test('release devolve o estado anterior sem somar tentativa', () async {
    final id = await enqueue('a');
    final at = DateTime(2026, 11, 18, 9, 30);
    await db.outboxDao.markFailed(id, 'erro', at: at);
    await db.outboxDao.markProcessing(id);

    await db.outboxDao.release(id, OutboxStatus.failed);

    final item = await entry(id);
    expect(item.status, OutboxStatus.failed);
    expect(item.attempts, 1);
    expect(item.lastAttemptAt, at);
  });

  test('resetProcessing devolve à fila o que ficou no meio', () async {
    final a = await enqueue('a');
    final b = await enqueue('b');
    await db.outboxDao.markProcessing(a);

    expect(await db.outboxDao.resetProcessing(), 1);

    expect((await entry(a)).status, OutboxStatus.pending);
    expect((await entry(b)).status, OutboxStatus.pending);
  });

  test('resetFailed zera tentativas e erro', () async {
    final id = await enqueue('a');
    await failTimes(id, 5);

    expect(await db.outboxDao.resetFailed(), 1);

    final item = await entry(id);
    expect(item.status, OutboxStatus.pending);
    expect(item.attempts, 0);
    expect(item.lastError, isNull);
  });

  test('purgeDone apaga só os concluídos antigos', () async {
    final cutoff = DateTime(2026, 11, 11);
    final oldDone = await enqueue('a');
    final recentDone = await enqueue('b');
    final oldPending = await enqueue('c');
    final legacyDone = await enqueue('d');
    await db.outboxDao.markDone(oldDone, at: DateTime(2026, 11, 1));
    await db.outboxDao.markDone(recentDone, at: DateTime(2026, 11, 17));
    await (db.update(db.outbox)..where((o) => o.id.equals(oldPending))).write(
      OutboxCompanion(createdAt: Value(DateTime(2026, 10, 1))),
    );
    // Item sem lastAttemptAt (criado antes da v2): vale a data de criação.
    await (db.update(db.outbox)..where((o) => o.id.equals(legacyDone))).write(
      OutboxCompanion(
        status: const Value(OutboxStatus.done),
        createdAt: Value(DateTime(2026, 10, 1)),
      ),
    );

    expect(await db.outboxDao.purgeDone(olderThan: cutoff), 2);

    expect(await db.outboxDao.findById(oldDone), isNull);
    expect(await db.outboxDao.findById(legacyDone), isNull);
    expect(await db.outboxDao.findById(recentDone), isNotNull);
    expect(await db.outboxDao.findById(oldPending), isNotNull);
  });

  test('watchPendingCount conta o que ainda não chegou ao servidor', () async {
    final counts = <int>[];
    final sub = db.outboxDao.watchPendingCount().listen(counts.add);
    addTearDown(sub.cancel);
    await pumpEventQueue();

    final a = await enqueue('a');
    await pumpEventQueue();
    final b = await enqueue('b');
    await pumpEventQueue();
    await db.outboxDao.markFailed(a, 'erro');
    await pumpEventQueue();
    await db.outboxDao.markDone(b);
    await pumpEventQueue();

    expect(counts, [0, 1, 2, 1]);
  });

  test('watchFailedCount e watchLastId', () async {
    expect(await db.outboxDao.watchFailedCount().first, 0);
    expect(await db.outboxDao.watchLastId().first, isNull);

    await enqueue('a');
    final b = await enqueue('b');
    await db.outboxDao.markFailed(b, 'erro');

    expect(await db.outboxDao.watchFailedCount().first, 1);
    expect(await db.outboxDao.watchLastId().first, b);
  });

  test('markDoneAndSynced marca o item e o registro na mesma transação',
      () async {
    await db.storesDao.upsert(
      StoresCompanion.insert(id: 's1', name: 'Loja', qrToken: 'qr'),
    );
    final id = await db.outboxDao.enqueue(
      operation: OutboxOperation.insert,
      entity: OutboxEntity.store,
      entityId: 's1',
      userId: 'u1',
      payload: {'id': 's1'},
    );
    final at = DateTime(2026, 11, 18, 12);

    await db.outboxDao.markDoneAndSynced(await entry(id), at);

    expect((await entry(id)).status, OutboxStatus.done);
    expect((await db.storesDao.findById('s1'))!.syncedAt, at);
  });

  test('guarda o dono do item', () async {
    final id = await db.outboxDao.enqueue(
      operation: OutboxOperation.insert,
      entity: OutboxEntity.photo,
      entityId: 'p1',
      userId: 'u7',
      payload: {'id': 'p1'},
    );

    expect((await entry(id)).userId, 'u7');
  });

  test('a fila sai na ordem do id, mesmo com o relógio fora de ordem',
      () async {
    final first = await enqueue('a');
    final second = await enqueue('b');
    await (db.update(db.outbox)..where((o) => o.id.equals(second))).write(
      OutboxCompanion(createdAt: Value(DateTime(2020))),
    );

    final items = await db.outboxDao.listRetryable(maxAttempts: 5);

    expect(items.map((e) => e.id), [first, second]);
  });

  test('migração v1 → última mantém fila, lojas e fotos e cria as tabelas novas',
      () async {
    final legacy = AppDatabase.forTesting(
      NativeDatabase.memory(
        setup: (raw) {
          raw.execute('''
            CREATE TABLE stores (
              id TEXT NOT NULL PRIMARY KEY,
              name TEXT NOT NULL,
              code TEXT NULL UNIQUE,
              address TEXT NULL,
              city TEXT NULL,
              latitude REAL NULL,
              longitude REAL NULL,
              qr_token TEXT NOT NULL UNIQUE,
              active INTEGER NOT NULL DEFAULT 1,
              created_at INTEGER NOT NULL,
              synced_at INTEGER NULL
            );
          ''');
          raw.execute('''
            CREATE TABLE equipment (
              id TEXT NOT NULL PRIMARY KEY,
              store_id TEXT NOT NULL REFERENCES stores (id) ON DELETE CASCADE,
              name TEXT NOT NULL,
              category TEXT NULL,
              brand TEXT NULL,
              model TEXT NULL,
              serial_number TEXT NULL,
              qr_token TEXT NOT NULL UNIQUE,
              status TEXT NOT NULL DEFAULT 'operando',
              installed_at INTEGER NULL,
              notes TEXT NULL,
              created_at INTEGER NOT NULL,
              synced_at INTEGER NULL
            );
          ''');
          raw.execute('''
            INSERT INTO stores (id, name, qr_token, created_at)
            VALUES ('s1', 'Loja', 'qr-s1', 1763000000);
          ''');
          raw.execute('''
            CREATE TABLE outbox (
              id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
              operation TEXT NOT NULL,
              entity TEXT NOT NULL,
              entity_id TEXT NOT NULL,
              payload TEXT NOT NULL,
              status TEXT NOT NULL,
              attempts INTEGER NOT NULL DEFAULT 0,
              last_error TEXT NULL,
              created_at INTEGER NOT NULL
            );
          ''');
          raw.execute('''
            INSERT INTO outbox
              (operation, entity, entity_id, payload, status, created_at)
            VALUES ('insert', 'photo', 'p1', '{}', 'pending', 1763000000);
          ''');
          raw.execute('''
            CREATE TABLE maintenance_orders (
              id TEXT NOT NULL PRIMARY KEY,
              equipment_id TEXT NOT NULL REFERENCES equipment (id) ON DELETE CASCADE,
              store_id TEXT NOT NULL REFERENCES stores (id) ON DELETE CASCADE,
              type TEXT NOT NULL,
              status TEXT NOT NULL,
              description TEXT NULL,
              notes TEXT NULL,
              scheduled_for INTEGER NULL,
              opened_by TEXT NULL,
              assigned_to TEXT NULL,
              started_at INTEGER NULL,
              completed_at INTEGER NULL,
              created_at INTEGER NOT NULL,
              updated_at INTEGER NOT NULL,
              synced_at INTEGER NULL
            );
          ''');
          raw.execute('''
            CREATE TABLE photos (
              id TEXT NOT NULL PRIMARY KEY,
              order_id TEXT NOT NULL REFERENCES maintenance_orders (id) ON DELETE CASCADE,
              storage_path TEXT NOT NULL,
              local_path TEXT NULL,
              kind TEXT NOT NULL,
              taken_at INTEGER NOT NULL,
              created_by TEXT NULL,
              upload_status TEXT NOT NULL,
              synced_at INTEGER NULL
            );
          ''');
          raw.execute('''
            INSERT INTO equipment (id, store_id, name, qr_token, created_at)
            VALUES ('e1', 's1', 'Freezer', 'qr-e1', 1763000000);
          ''');
          raw.execute('''
            INSERT INTO maintenance_orders
              (id, equipment_id, store_id, type, status, created_at, updated_at)
            VALUES ('o1', 'e1', 's1', 'corretiva', 'aberta', 1763000000,
                    1763000000);
          ''');
          raw.execute('''
            INSERT INTO photos
              (id, order_id, storage_path, local_path, kind, taken_at,
               upload_status)
            VALUES ('p1', 'o1', 'orders/o1/p1.jpg', '/fotos/p1.jpg', 'depois',
                    1763000000, 'pending');
          ''');
          raw.execute('PRAGMA user_version = 1;');
        },
      ),
    );
    addTearDown(legacy.close);

    final items = await legacy.outboxDao.listPending();

    expect(items, hasLength(1));
    expect(items.single.entityId, 'p1');
    expect(items.single.lastAttemptAt, isNull);
    expect(items.single.userId, isNull);
    await legacy.outboxDao.markFailed(items.single.id, 'erro');
    expect(
      (await legacy.outboxDao.findById(items.single.id))!.lastAttemptAt,
      isNotNull,
    );

    final store = await legacy.storesDao.findById('s1');
    expect(store!.name, 'Loja');
    expect(store.updatedAt, isNull);
    await legacy.pullDao.saveCursor('stores', '2026-11-18T10:00:00.000Z');
    expect(
      (await legacy.pullDao.stateFor('stores'))!.cursor,
      '2026-11-18T10:00:00.000Z',
    );

    // v5 (B23): as fotos ganham as colunas das novas tentativas do envio.
    final photo = await legacy.photosDao.findById('p1');
    expect(photo!.localPath, '/fotos/p1.jpg');
    expect(photo.uploadAttempts, 0);
    expect(photo.uploadError, isNull);
    // v4 (B22): tabela de avisos de conflito.
    expect(await legacy.syncConflictsDao.watchActive().first, isEmpty);
  });
}
