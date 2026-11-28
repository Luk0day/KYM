import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/database/app_database.dart' as local;
import 'package:kym/app/sync/infra/outbox_mapper.dart';
import 'package:kym/modules/stores/domain/entities/store_draft.dart';
import 'package:kym/modules/stores/infra/repositories/store_write_repository_impl.dart';

void main() {
  late local.AppDatabase db;
  late StoreWriteRepositoryImpl repository;
  var nextId = 0;
  final now = DateTime.utc(2026, 11, 28, 12);

  setUp(() {
    nextId = 0;
    db = local.AppDatabase.forTesting(NativeDatabase.memory());
    repository = StoreWriteRepositoryImpl(
      db.storesDao,
      db.outboxDao,
      idGenerator: () => 'uuid-${++nextId}',
      clock: () => now,
    );
  });

  tearDown(() => db.close());

  Future<List<local.OutboxEntry>> queue() => db.outboxDao.listPending();

  Map<String, dynamic> payloadOf(local.OutboxEntry e) =>
      jsonDecode(e.payload) as Map<String, dynamic>;

  test(
    'criar grava a loja com id e qr_token do aparelho e enfileira',
    () async {
      final store = await repository.create(
        const StoreDraft(
          name: 'Loja Nova',
          code: 'LJ-10',
          address: 'Rua A',
          city: 'Recife',
          latitude: -8.05,
          longitude: -34.9,
        ),
        actorId: 'gestor-1',
      );

      expect(store.id, 'uuid-1');
      expect(store.qrToken, 'uuid-2');
      expect(store.active, isTrue);
      expect((await db.storesDao.findById('uuid-1'))?.name, 'Loja Nova');

      final entry = (await queue()).single;
      expect(entry.operation, local.OutboxOperation.insert);
      expect(entry.entity, local.OutboxEntity.store);
      expect(entry.entityId, 'uuid-1');
      expect(entry.userId, 'gestor-1');
      expect(payloadOf(entry), {
        'id': 'uuid-1',
        'name': 'Loja Nova',
        'code': 'LJ-10',
        'address': 'Rua A',
        'city': 'Recife',
        'latitude': -8.05,
        'longitude': -34.9,
        'qr_token': 'uuid-2',
        'active': true,
        'created_at': '2026-11-28T12:00:00.000Z',
      });
      // O mapeador da sync aceita o payload como está.
      expect(const OutboxMapper().toRemote(entry).table, 'stores');
    },
  );

  test(
    'editar altera o banco local e enfileira todas as colunas editáveis',
    () async {
      final created = await repository.create(
        const StoreDraft(name: 'Loja', code: 'LJ-1', latitude: 1, longitude: 2),
        actorId: 'g',
      );

      final updated = await repository.update(
        created.id,
        const StoreDraft(name: 'Loja Editada', city: 'Olinda'),
        actorId: 'g',
      );

      expect(updated.name, 'Loja Editada');
      expect(updated.code, isNull);
      expect(updated.hasCoordinates, isFalse);
      expect(updated.qrToken, created.qrToken);

      final entry = (await queue()).last;
      expect(entry.operation, local.OutboxOperation.update);
      expect(payloadOf(entry), {
        'name': 'Loja Editada',
        'code': null,
        'address': null,
        'city': 'Olinda',
        'latitude': null,
        'longitude': null,
      });
    },
  );

  test('editar loja inexistente falha sem enfileirar', () async {
    await expectLater(
      repository.update('nope', const StoreDraft(name: 'X'), actorId: 'g'),
      throwsStateError,
    );
    expect(await queue(), isEmpty);
  });

  test('desativar grava active = false e enfileira só essa coluna', () async {
    final created = await repository.create(
      const StoreDraft(name: 'Loja'),
      actorId: 'g',
    );

    await repository.setActive(created.id, false, actorId: 'g');

    expect((await db.storesDao.findById(created.id))?.active, isFalse);
    expect(payloadOf((await queue()).last), {'active': false});
  });

  test('desativar loja inexistente falha sem enfileirar', () async {
    await expectLater(
      repository.setActive('nope', false, actorId: 'g'),
      throwsStateError,
    );
    expect(await queue(), isEmpty);
  });

  test('código já usado é detectado sem diferenciar maiúsculas', () async {
    final created = await repository.create(
      const StoreDraft(name: 'Loja', code: 'LJ-1'),
      actorId: 'g',
    );

    expect(await repository.isCodeTaken('lj-1'), isTrue);
    expect(await repository.isCodeTaken('LJ-2'), isFalse);
    expect(await repository.isCodeTaken('LJ-1', exceptId: created.id), isFalse);
  });
}
