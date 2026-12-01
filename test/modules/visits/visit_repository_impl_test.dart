import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/database/app_database.dart' hide Visit;
import 'package:kym/app/sync/infra/outbox_mapper.dart';
import 'package:kym/modules/visits/domain/entities/visit.dart';
import 'package:kym/modules/visits/infra/repositories/visit_repository_impl.dart';

void main() {
  late AppDatabase db;
  late VisitRepositoryImpl repository;
  var nextId = 0;

  final checkInAt = DateTime(2026, 11, 28, 14, 2);
  final checkOutAt = DateTime(2026, 11, 28, 15, 30);

  Future<void> insertStore(String id) => db.storesDao.upsert(
    StoresCompanion.insert(id: id, name: 'Loja $id', qrToken: 'qr-$id'),
  );

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    nextId = 0;
    repository = VisitRepositoryImpl(db, idGenerator: () => 'v${++nextId}');
    await insertStore('s1');
    await insertStore('s2');
  });

  tearDown(() => db.close());

  test('check-in grava a visita aberta e enfileira o insert', () async {
    final visit = await repository.checkIn(
      storeId: 's1',
      technicianId: 'tec-1',
      at: checkInAt,
    );

    expect(visit.id, 'v1');
    expect(visit.isOpen, isTrue);
    expect(await repository.findOpen('tec-1'), visit);

    final [entry] = await db.outboxDao.listPending();
    expect(entry.entity, OutboxEntity.visit);
    expect(entry.operation, OutboxOperation.insert);
    expect(entry.entityId, 'v1');
    expect(entry.userId, 'tec-1');
    expect(jsonDecode(entry.payload), {
      'id': 'v1',
      'store_id': 's1',
      'technician_id': 'tec-1',
      'checked_in_at': checkInAt.toUtc().toIso8601String(),
    });
  });

  Future<List<Visit>> allOpen() async => [
    for (final row
        in await (db.select(db.visits)
              ..where((v) => v.checkedOutAt.isNull()))
            .get())
      Visit(
        id: row.id,
        storeId: row.storeId,
        technicianId: row.technicianId,
        checkedInAt: row.checkedInAt,
      ),
  ];

  test('check-in de novo na mesma loja devolve a visita aberta', () async {
    final first = await repository.checkIn(
      storeId: 's1',
      technicianId: 'tec-1',
      at: checkInAt,
    );

    final again = await repository.checkIn(
      storeId: 's1',
      technicianId: 'tec-1',
      at: checkOutAt,
    );

    expect(again, first);
    expect(await db.outboxDao.listPending(), hasLength(1));
  });

  test('check-in em outra loja encerra a anterior antes, na fila também', () async {
    final first = await repository.checkIn(
      storeId: 's1',
      technicianId: 'tec-1',
      at: checkInAt,
    );

    final second = await repository.checkIn(
      storeId: 's2',
      technicianId: 'tec-1',
      at: checkOutAt,
    );

    expect((await db.visitsDao.findById(first.id))!.checkedOutAt, checkOutAt);
    expect(await allOpen(), [second]);
    // O servidor só aceita uma aberta por técnico: o check-out vai primeiro.
    final entries = await db.outboxDao.listPending();
    expect(entries.map((e) => (e.operation, e.entityId)), [
      (OutboxOperation.insert, first.id),
      (OutboxOperation.update, first.id),
      (OutboxOperation.insert, second.id),
    ]);
  });

  group('com outra visita aberta, vinda da baixada', () {
    Future<void> pulled(String id, String storeId, DateTime at) =>
        db.visitsDao.insertVisit(
          VisitsCompanion.insert(
            id: id,
            storeId: storeId,
            technicianId: 'tec-1',
            checkedInAt: at,
          ),
        );

    test('check-in encerra todas as abertas antes do novo', () async {
      await insertStore('s3');
      await pulled('servidor', 's1', checkInAt);
      await pulled('outra', 's2', checkInAt.add(const Duration(minutes: 5)));

      final visit = await repository.checkIn(
        storeId: 's3',
        technicianId: 'tec-1',
        at: checkOutAt,
      );

      expect(await allOpen(), [visit]);
      final entries = await db.outboxDao.listPending();
      expect(entries.map((e) => (e.operation, e.entityId)), [
        (OutboxOperation.update, 'outra'),
        (OutboxOperation.update, 'servidor'),
        (OutboxOperation.insert, visit.id),
      ]);
    });

    test('check-in na loja da mais recente encerra só as outras', () async {
      await pulled('servidor', 's1', checkInAt);
      await pulled('outra', 's2', checkInAt.add(const Duration(minutes: 5)));

      final visit = await repository.checkIn(
        storeId: 's2',
        technicianId: 'tec-1',
        at: checkOutAt,
      );

      expect(visit.id, 'outra');
      expect(await allOpen(), [visit]);
      final [entry] = await db.outboxDao.listPending();
      expect(entry.operation, OutboxOperation.update);
      expect(entry.entityId, 'servidor');
    });
  });

  test('check-ins simultâneos deixam só uma visita aberta', () async {
    await Future.wait([
      for (final store in ['s1', 's2', 's1'])
        repository.checkIn(
          storeId: store,
          technicianId: 'tec-1',
          at: checkInAt,
        ),
    ]);

    expect(await allOpen(), hasLength(1));
  });

  test('se o novo check-in falha, a visita anterior continua aberta', () async {
    final first = await repository.checkIn(
      storeId: 's1',
      technicianId: 'tec-1',
      at: checkInAt,
    );

    // Loja fora do banco: a chave estrangeira recusa o insert, depois do
    // check-out da anterior.
    await expectLater(
      repository.checkIn(
        storeId: 'nada',
        technicianId: 'tec-1',
        at: checkOutAt,
      ),
      throwsA(anything),
    );

    expect(await repository.findOpen('tec-1'), first);
    expect(await db.outboxDao.listPending(), hasLength(1));
  });

  test('check-out fecha a visita certa e enfileira o update', () async {
    final visit = await repository.checkIn(
      storeId: 's1',
      technicianId: 'tec-1',
      at: checkInAt,
    );

    final closed = await repository.checkOut(visit, checkOutAt);

    expect(closed.checkedOutAt, checkOutAt);
    expect(closed.isOpen, isFalse);
    expect(await repository.findOpen('tec-1'), isNull);

    final entries = await db.outboxDao.listPending();
    expect(entries.map((e) => e.operation), [
      OutboxOperation.insert,
      OutboxOperation.update,
    ]);
    expect(jsonDecode(entries.last.payload), {
      'checked_out_at': checkOutAt.toUtc().toIso8601String(),
    });
    expect(
      const OutboxMapper().toRemote(entries.last).table,
      'visits',
      reason: 'a sync (B19) envia para a tabela visits',
    );
  });

  test('check-out repetido não enfileira de novo nem muda o horário', () async {
    final visit = await repository.checkIn(
      storeId: 's1',
      technicianId: 'tec-1',
      at: checkInAt,
    );
    await repository.checkOut(visit, checkOutAt);

    final again = await repository.checkOut(
      visit,
      checkOutAt.add(const Duration(hours: 1)),
    );

    expect(again.checkedOutAt, checkOutAt);
    expect(await db.outboxDao.listPending(), hasLength(2));
  });

  test('a visita aberta é a do técnico, a mais recente', () async {
    await repository.checkIn(storeId: 's1', technicianId: 'tec-2', at: checkInAt);
    final mine = await repository.checkIn(
      storeId: 's2',
      technicianId: 'tec-1',
      at: checkInAt,
    );

    expect(await repository.findOpen('tec-1'), mine);
    expect((await repository.findOpen('tec-2'))!.storeId, 's1');
    expect(await repository.findOpen('ninguem'), isNull);
  });

  test('watchOpen acompanha check-in e check-out', () async {
    final emitted = <Visit?>[];
    final sub = repository.watchOpen('tec-1').listen(emitted.add);
    await pumpEventQueue();

    final visit = await repository.checkIn(
      storeId: 's1',
      technicianId: 'tec-1',
      at: checkInAt,
    );
    await pumpEventQueue();
    await repository.checkOut(visit, checkOutAt);
    await pumpEventQueue();

    expect(emitted.map((v) => v?.id), [null, 'v1', null]);
    await sub.cancel();
  });

  test('apagar a loja apaga as visitas dela', () async {
    await repository.checkIn(storeId: 's1', technicianId: 'tec-1', at: checkInAt);

    await (db.delete(db.stores)..where((s) => s.id.equals('s1'))).go();

    expect(await repository.findOpen('tec-1'), isNull);
  });

  test('a sync marca a visita como enviada', () async {
    await repository.checkIn(storeId: 's1', technicianId: 'tec-1', at: checkInAt);
    final [entry] = await db.outboxDao.listPending();

    await db.outboxDao.markDoneAndSynced(entry, DateTime(2026, 11, 28, 16));

    final row = await db.visitsDao.findById('v1');
    expect(row!.syncedAt, isNotNull);
  });

  test('migração da v7 cria a tabela de visitas sem apagar dados', () async {
    final dir = await Directory.systemTemp.createTemp('kym_v7_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/kym.sqlite');

    // Banco na v7: tudo menos visits.
    final old = AppDatabase.forTesting(NativeDatabase(file));
    await old.storesDao.upsert(
      StoresCompanion.insert(id: 'antiga', name: 'Antiga', qrToken: 'qr-a'),
    );
    await old.customStatement('DROP TABLE visits');
    await old.customStatement('PRAGMA user_version = 7');
    await old.close();

    final upgraded = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(upgraded.close);
    final tables = await upgraded
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
        .get();

    expect(tables.map((r) => r.read<String>('name')), contains('visits'));
    expect(await upgraded.storesDao.findById('antiga'), isNotNull);
    await VisitRepositoryImpl(
      upgraded,
      idGenerator: () => 'nova',
    ).checkIn(storeId: 'antiga', technicianId: 't', at: checkInAt);
  });
}
