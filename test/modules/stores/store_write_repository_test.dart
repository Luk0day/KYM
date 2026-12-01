import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/database/app_database.dart' as local;
import 'package:kym/app/sync/infra/outbox_mapper.dart';
import 'package:kym/modules/stores/domain/entities/store_draft.dart';
import 'package:kym/modules/stores/infra/datasources/store_code_remote_datasource.dart';
import 'package:kym/modules/stores/infra/repositories/store_write_repository_impl.dart';

/// Servidor falso: conhece [codes] (por loja) ou falha com [error].
class _FakeCodeRemote implements StoreCodeRemoteDataSource {
  _FakeCodeRemote({this.codes = const {}, this.error});

  final Map<String, String> codes;
  final Object? error;

  @override
  Future<bool> isCodeTaken(String code, {String? exceptId}) async {
    final failure = error;
    if (failure != null) throw failure;
    return codes.entries.any(
      (e) => e.key != exceptId && e.value.toLowerCase() == code.toLowerCase(),
    );
  }
}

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

  StoreWriteRepositoryImpl withRemote(StoreCodeRemoteDataSource remote) =>
      StoreWriteRepositoryImpl(
        db.storesDao,
        db.outboxDao,
        idGenerator: () => 'uuid-${++nextId}',
        clock: () => now,
        codeRemote: remote,
      );

  test('com internet, o código também é conferido no servidor', () async {
    final online = withRemote(
      _FakeCodeRemote(codes: {'de-outro-gestor': 'LJ-9'}),
    );

    expect(await online.isCodeTaken('lj-9'), isTrue);
    expect(
      await online.isCodeTaken('LJ-9', exceptId: 'de-outro-gestor'),
      isFalse,
    );
    expect(await online.isCodeTaken('LJ-8'), isFalse);
  });

  test('sem internet, vale só a conferência do aparelho', () async {
    final offline = withRemote(_FakeCodeRemote(error: Exception('sem rede')));
    await offline.create(
      const StoreDraft(name: 'Loja', code: 'LJ-1'),
      actorId: 'g',
    );

    expect(await offline.isCodeTaken('LJ-1'), isTrue);
    expect(await offline.isCodeTaken('LJ-2'), isFalse);
  });

  test(
    'loja recusada por código repetido: a edição corrige o insert e destrava',
    () async {
      final store = await repository.create(
        const StoreDraft(name: 'Loja', code: 'LJ-1'),
        actorId: 'g',
      );
      final insert = (await queue()).single;
      final rejected = repository.watchCodeRejected(store.id);
      expect(await rejected.first, isFalse);

      for (var i = 0; i < 5; i++) {
        await db.outboxDao.markFailed(
          insert.id,
          '[23505] duplicate key value violates unique constraint',
        );
      }
      expect(await repository.watchCodeRejected(store.id).first, isTrue);

      await repository.update(
        store.id,
        const StoreDraft(name: 'Loja', code: 'LJ-2'),
        actorId: 'g',
      );

      final items = await queue();
      expect(items.map((e) => e.operation), [
        local.OutboxOperation.insert,
        local.OutboxOperation.update,
      ]);
      // O insert volta à fila com o código novo e as tentativas zeradas;
      // id, qr_token e criação continuam os do cadastro.
      final retried = items.first;
      expect(retried.id, insert.id);
      expect(retried.attempts, 0);
      expect(retried.lastError, isNull);
      expect(payloadOf(retried)['code'], 'LJ-2');
      expect(payloadOf(retried)['qr_token'], payloadOf(insert)['qr_token']);
      expect(await repository.watchCodeRejected(store.id).first, isFalse);
    },
  );

  test('edição não mexe em operação que está sendo enviada', () async {
    final store = await repository.create(
      const StoreDraft(name: 'Loja', code: 'LJ-1'),
      actorId: 'g',
    );
    final insert = (await queue()).single;
    await db.outboxDao.markProcessing(insert.id);

    await repository.update(
      store.id,
      const StoreDraft(name: 'Loja', code: 'LJ-2'),
      actorId: 'g',
    );

    final sending = await db.outboxDao.findById(insert.id);
    expect(payloadOf(sending!)['code'], 'LJ-1');
    expect(sending.status, local.OutboxStatus.processing);
  });

  test('setActive não é afetado: só as chaves que o item já tem', () async {
    final store = await repository.create(
      const StoreDraft(name: 'Loja', code: 'LJ-1'),
      actorId: 'g',
    );
    for (final e in await queue()) {
      await db.outboxDao.markDone(e.id);
    }
    await repository.setActive(store.id, false, actorId: 'g');

    await repository.update(
      store.id,
      const StoreDraft(name: 'Loja 2', code: 'LJ-1'),
      actorId: 'g',
    );

    final items = await queue();
    expect(payloadOf(items.first), {'active': false});
    expect(payloadOf(items.last)['name'], 'Loja 2');
  });
}
