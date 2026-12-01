import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/database/app_database.dart';
import 'package:kym/app/sync/incremental_puller.dart';
import 'package:kym/app/sync/infra/remote_sync_datasource.dart';
import 'package:kym/app/sync/sync_exception.dart';
import 'package:kym/app/sync/sync_service.dart';
import 'package:kym/modules/orders/infra/repositories/maintenance_record_repository_impl.dart';

import 'fake_remote_sync_datasource.dart';
import 'server_rows.dart';

/// Cenários da B22: ordem encerrada no servidor enquanto o técnico a alterava
/// offline.
void main() {
  late AppDatabase db;
  late FakeRemoteSyncDataSource remote;
  late SyncService service;
  final now = DateTime(2026, 11, 29, 12);

  /// Faz o servidor de mentira se comportar como o trigger
  /// `guard_closed_order`: recusa update de ordem concluída ou cancelada,
  /// menos o reenvio do que já está gravado (as datas de execução e o
  /// `updated_at` ficam fora da comparação).
  void guardClosedOrders() {
    const ignored = {'id', 'started_at', 'completed_at', 'updated_at'};
    remote.onPush = (op) {
      if (op.table != 'maintenance_orders' ||
          op.kind != RemoteOperationKind.update) {
        return;
      }
      final row = remote.rows['maintenance_orders']?[op.id];
      final status = row?['status'];
      if (status != 'concluida' && status != 'cancelada') return;
      final changes = op.data.entries.where((e) => !ignored.contains(e.key));
      if (changes.every((e) => row![e.key] == e.value)) return;
      throw SyncConflictException('a ordem ${op.id} está $status');
    };
  }

  Future<void> enqueueStatus(String orderId, OrderStatus status) =>
      db.outboxDao.enqueue(
        userId: 'u1',
        operation: OutboxOperation.update,
        entity: OutboxEntity.maintenanceOrder,
        entityId: orderId,
        payload: {'status': status.dbValue},
      );

  /// Loja, equipamento e ordem no servidor; a primeira sincronização os
  /// traz para o aparelho.
  Future<void> seed({String serverStatus = 'em_andamento'}) async {
    remote
      ..serverUpsert('stores', serverStore('s1', name: 'Loja Centro'))
      ..serverUpsert('equipment', serverEquipment('e1', 's1'))
      ..serverUpsert(
        'maintenance_orders',
        serverOrder('o1', 'e1', 's1', status: serverStatus),
      );
    await service.sync();
  }

  /// O técnico altera a ordem offline: espelho local e outbox.
  Future<void> localChange(OrderStatus status) async {
    final order = await db.maintenanceOrdersDao.findById('o1');
    await db.maintenanceOrdersDao.upsert(
      order!.toCompanion(false).copyWith(status: Value(status)),
    );
    await enqueueStatus('o1', status);
  }

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    remote = FakeRemoteSyncDataSource();
    service = SyncService(
      outbox: db.outboxDao,
      remote: remote,
      puller: IncrementalPuller(db: db, remote: remote, clock: () => now),
      clock: () => now,
    );
  });

  tearDown(() async {
    await service.dispose();
    await remote.sessionController.close();
    await db.close();
  });

  test('ordem concluída no servidor não regride e a versão local é '
      'descartada', () async {
    await seed();
    // O gestor conclui a ordem; a linha é mais antiga que a marca da baixada
    // (o incremental sozinho não a traria de volta).
    remote.serverUpsert(
      'maintenance_orders',
      serverOrder('o1', 'e1', 's1', status: 'concluida', at: -3600),
    );
    await localChange(OrderStatus.emAndamento);
    guardClosedOrders();

    final result = await service.sync();

    expect(result.conflicts, 1);
    expect(result.failed, 0);
    expect(result.nextRetryAt, isNull);
    expect(remote.rows['maintenance_orders']!['o1']!['status'], 'concluida');
    final local = await db.maintenanceOrdersDao.findById('o1');
    expect(local!.status, OrderStatus.concluida);

    final entries = await db.select(db.outbox).get();
    expect(entries.single.status, OutboxStatus.done);
    expect(entries.single.lastError, startsWith('conflito:'));
  });

  test('o conflito vira aviso com o nome do equipamento e da loja', () async {
    await seed();
    remote.serverUpsert(
      'maintenance_orders',
      serverOrder('o1', 'e1', 's1', status: 'concluida'),
    );
    await localChange(OrderStatus.emAndamento);
    guardClosedOrders();

    await service.sync();

    final conflicts = await db.syncConflictsDao.watchActive().first;
    expect(conflicts, hasLength(1));
    expect(conflicts.single.entity, OutboxEntity.maintenanceOrder);
    expect(conflicts.single.entityId, 'o1');
    expect(conflicts.single.label, 'Freezer e1 · Loja Centro');
    expect(conflicts.single.detectedAt, now);
    expect(conflicts.single.userId, 'u1');
  });

  test('item sem dono (anterior à v2): o aviso fica com quem está logado',
      () async {
    await seed();
    remote.serverUpsert(
      'maintenance_orders',
      serverOrder('o1', 'e1', 's1', status: 'concluida'),
    );
    await db.outboxDao.enqueue(
      userId: null,
      operation: OutboxOperation.update,
      entity: OutboxEntity.maintenanceOrder,
      entityId: 'o1',
      payload: {'status': OrderStatus.emAndamento.dbValue},
    );
    guardClosedOrders();

    await service.sync();

    final conflicts = await db.syncConflictsDao.watchActive().first;
    expect(conflicts.single.userId, 'u1');
  });

  test('cancelada pelo gestor e concluída offline: fica cancelada', () async {
    await seed();
    remote.serverUpsert(
      'maintenance_orders',
      serverOrder('o1', 'e1', 's1', status: 'cancelada', at: 60),
    );
    await localChange(OrderStatus.concluida);
    // A foto tirada antes de concluir sobe mesmo assim: o trabalho do
    // técnico fica registrado.
    await db.outboxDao.enqueue(
      userId: 'u1',
      operation: OutboxOperation.insert,
      entity: OutboxEntity.photo,
      entityId: 'p1',
      payload: {
        'id': 'p1',
        'orderId': 'o1',
        'storagePath': 'orders/o1/p1.jpg',
        'kind': 'depois',
        'takenAt': stamp(30),
        'createdBy': 'u1',
      },
    );
    guardClosedOrders();

    final result = await service.sync();

    expect(result.conflicts, 1);
    expect(result.sent, 1);
    expect(remote.rows['photos']!.keys, ['p1']);
    expect(remote.rows['maintenance_orders']!['o1']!['status'], 'cancelada');
    final local = await db.maintenanceOrdersDao.findById('o1');
    expect(local!.status, OrderStatus.cancelada);
    expect(await db.syncConflictsDao.watchActive().first, hasLength(1));
  });

  test(
    'cancelada pelo gestor e iniciada offline: o checklist sobe e a ordem '
    'fica cancelada',
    () async {
      await seed(serverStatus: 'agendada');
      remote.serverUpsert(
        'maintenance_orders',
        serverOrder('o1', 'e1', 's1', status: 'cancelada', at: 60),
      );
      // O técnico abre o registro offline (B36): o início e o checklist vão
      // para a fila, e ele marca um item antes de sair da tela.
      final record = MaintenanceRecordRepositoryImpl(db, clock: () => now);
      await record.start(
        'o1',
        startedAt: now,
        checklist: const ['Limpar filtro', 'Verificar dreno'],
        actorId: 'u1',
      );
      final items = await db.checklistItemsDao.watchByOrder('o1').first;
      await record.setItemDone(items.first.id, true);
      await record.submitDraft('o1', actorId: 'u1');
      guardClosedOrders();

      final result = await service.sync();

      // Só o início é conflito; os dois itens e a marcação sobem.
      expect(result.conflicts, 1);
      expect(result.sent, 3);
      final server = remote.rows['checklist_items']!;
      expect(server.keys, unorderedEquals(items.map((i) => i.id)));
      expect(server[items.first.id]!['done'], isTrue);
      expect(remote.rows['maintenance_orders']!['o1']!['status'], 'cancelada');
      expect(
        (await db.maintenanceOrdersDao.findById('o1'))!.status,
        OrderStatus.cancelada,
      );
      expect(await db.outboxDao.listUnsent(), isEmpty);
      expect(await db.syncConflictsDao.watchActive().first, hasLength(1));
    },
  );

  test('outras alterações da mesma ordem também são descartadas', () async {
    await seed();
    remote.serverUpsert(
      'maintenance_orders',
      serverOrder('o1', 'e1', 's1', status: 'cancelada'),
    );
    await localChange(OrderStatus.emAndamento);
    await localChange(OrderStatus.concluida);
    guardClosedOrders();

    final result = await service.sync();

    expect(result.conflicts, 2);
    expect(await db.outboxDao.listUnsent(), isEmpty);
  });

  test('pendência local protege a ordem no pull', () async {
    await seed();
    await localChange(OrderStatus.concluida);
    // O envio é recusado (fica na fila como falho) e a baixada roda em
    // seguida, com uma versão mais nova da ordem no servidor.
    remote.onPush = (_) => throw const SyncServerException('fora', code: '23');
    remote.serverUpsert(
      'maintenance_orders',
      serverOrder('o1', 'e1', 's1', status: 'agendada', at: 120),
    );

    await service.sync();

    final local = await db.maintenanceOrdersDao.findById('o1');
    expect(local!.status, OrderStatus.concluida);
    expect(await db.syncConflictsDao.watchActive().first, isEmpty);
  });

  test('sem conflito, nada é registrado', () async {
    await seed();
    await localChange(OrderStatus.concluida);
    guardClosedOrders();

    final result = await service.sync();

    expect(result.conflicts, 0);
    expect(result.sent, 1);
    expect(remote.rows['maintenance_orders']!['o1']!['status'], 'concluida');
    expect(await db.syncConflictsDao.watchActive().first, isEmpty);
  });

  test('concluir offline uma ordem que o gestor já concluiu não é conflito',
      () async {
    await seed();
    remote.serverUpsert(
      'maintenance_orders',
      serverOrder('o1', 'e1', 's1', status: 'concluida'),
    );
    await localChange(OrderStatus.concluida);
    guardClosedOrders();

    final result = await service.sync();

    expect(result.conflicts, 0);
    expect(result.sent, 1);
    expect(await db.syncConflictsDao.watchActive().first, isEmpty);
  });

  test('reenvio depois de a resposta se perder não é conflito', () async {
    await seed();
    await localChange(OrderStatus.concluida);
    guardClosedOrders();
    // O servidor grava a conclusão, mas a resposta não chega ao aparelho.
    var lost = false;
    remote.afterApply = (op) {
      if (lost) return;
      lost = true;
      throw const SyncNetworkException('resposta perdida');
    };

    final first = await service.sync();
    expect(first.interrupted, isTrue);
    expect(remote.rows['maintenance_orders']!['o1']!['status'], 'concluida');

    final second = await service.sync();

    expect(second.conflicts, 0);
    expect(second.sent, 1);
    expect(await db.syncConflictsDao.watchActive().first, isEmpty);
    expect(await db.outboxDao.listUnsent(), isEmpty);
  });

  /// O gestor passa a ordem para outro técnico: a RLS a esconde deste. O
  /// update volta sem linhas (o datasource real traduz isso em conflito) e a
  /// foto nova é recusada, porque o técnico perdeu o acesso à ordem.
  void reassignOrder() {
    remote.rows['maintenance_orders']!.remove('o1');
    remote.onPush = (op) {
      if (remote.rows['maintenance_orders']!['o1'] != null) return;
      if (op.table == 'maintenance_orders' &&
          op.kind == RemoteOperationKind.update) {
        throw const SyncConflictException(
          'ordem indisponível',
          unreachable: true,
        );
      }
      if (op.table == 'photos' && op.data['order_id'] == 'o1') {
        throw const SyncServerException('RLS', code: '42501');
      }
    };
  }

  /// O técnico tira uma foto da ordem offline: espelho local e outbox.
  Future<void> localPhoto(String id) async {
    final payload = {
      'id': id,
      'orderId': 'o1',
      'storagePath': 'orders/o1/$id.jpg',
      'kind': 'execucao',
    };
    await db.photosDao.upsert(
      PhotosCompanion.insert(
        id: id,
        orderId: 'o1',
        storagePath: 'orders/o1/$id.jpg',
      ),
    );
    await db.outboxDao.enqueue(
      userId: 'u1',
      operation: OutboxOperation.insert,
      entity: OutboxEntity.photo,
      entityId: id,
      payload: payload,
    );
  }

  test('ordem reatribuída a outro técnico é conflito e sai do aparelho',
      () async {
    await seed();
    await localChange(OrderStatus.concluida);
    reassignOrder();

    final result = await service.sync();

    expect(result.conflicts, 1);
    expect(result.failed, 0);
    expect(result.nextRetryAt, isNull);
    expect(await db.maintenanceOrdersDao.findById('o1'), isNull);
    final conflicts = await db.syncConflictsDao.watchActive().first;
    expect(conflicts.single.label, 'Freezer e1 · Loja Centro');
  });

  test('ordem reatribuída com foto recusada antes: a foto é descartada e a '
      'ordem sai do aparelho', () async {
    await seed();
    // A foto entra na fila antes da alteração da ordem e é enviada primeiro.
    await localPhoto('p1');
    await localChange(OrderStatus.emAndamento);
    reassignOrder();

    final result = await service.sync();

    expect(result.conflicts, 1);
    expect(result.nextRetryAt, isNull);
    expect(await db.outboxDao.listUnsent(), isEmpty);
    final photo = (await db.select(db.outbox).get())
        .singleWhere((e) => e.entityId == 'p1');
    expect(photo.status, OutboxStatus.done);
    expect(photo.lastError, startsWith('conflito:'));
    expect(await db.maintenanceOrdersDao.findById('o1'), isNull);
    expect(await db.photosDao.findById('p1'), isNull);
    expect(await db.syncConflictsDao.watchActive().first, hasLength(1));
  });

  test('ordem reatribuída: a foto que vinha depois nem é enviada', () async {
    await seed();
    await localChange(OrderStatus.emAndamento);
    await localPhoto('p1');
    reassignOrder();

    final result = await service.sync();

    expect(result.conflicts, 1);
    expect(result.failed, 0);
    expect(remote.pushedIds, isNot(contains('p1')));
    expect(await db.outboxDao.listUnsent(), isEmpty);
    expect(await db.maintenanceOrdersDao.findById('o1'), isNull);
    expect(await db.syncConflictsDao.watchActive().first, hasLength(1));
  });

  test('ordem encerrada (ainda visível) não descarta a foto da fila', () async {
    await seed();
    remote.serverUpsert(
      'maintenance_orders',
      serverOrder('o1', 'e1', 's1', status: 'concluida'),
    );
    await localChange(OrderStatus.emAndamento);
    await localPhoto('p1');
    guardClosedOrders();

    final result = await service.sync();

    expect(result.conflicts, 1);
    expect(result.sent, 1);
    expect(remote.rows['photos']!['p1'], isNotNull);
  });

  test('o pedido de reconciliação sobrevive ao app fechar antes da '
      'baixada', () async {
    await seed();
    remote.serverUpsert(
      'maintenance_orders',
      serverOrder('o1', 'e1', 's1', status: 'concluida', at: -3600),
    );
    await localChange(OrderStatus.emAndamento);
    guardClosedOrders();
    remote.onFetch = (_, _) => throw const SyncNetworkException('caiu');

    await service.sync();
    expect(
      (await db.maintenanceOrdersDao.findById('o1'))!.status,
      OrderStatus.emAndamento,
    );

    // "Reabre o app": serviço novo, mesmo banco.
    remote.onFetch = null;
    final reopened = SyncService(
      outbox: db.outboxDao,
      remote: remote,
      puller: IncrementalPuller(db: db, remote: remote, clock: () => now),
      clock: () => now,
    );
    await reopened.sync();
    await reopened.dispose();

    expect(
      (await db.maintenanceOrdersDao.findById('o1'))!.status,
      OrderStatus.concluida,
    );
  });

  group('SyncConflictsDao', () {
    test('dismissAll esconde os avisos e purgeDismissed os apaga', () async {
      await db.syncConflictsDao.record(
        entity: OutboxEntity.photo,
        entityId: 'p1',
        reason: 'x',
        at: now,
        userId: 'u1',
      );
      expect(await db.syncConflictsDao.watchActive().first, hasLength(1));

      expect(await db.syncConflictsDao.dismissAll('u1', at: now), 1);
      expect(await db.syncConflictsDao.watchActive().first, isEmpty);

      expect(
        await db.syncConflictsDao.purgeDismissed(
          olderThan: now.add(const Duration(days: 1)),
        ),
        1,
      );
    });

    test('dismissAll só dispensa os avisos do usuário', () async {
      for (final user in ['u1', 'u2']) {
        await db.syncConflictsDao.record(
          entity: OutboxEntity.store,
          entityId: 's1',
          reason: 'x',
          at: now,
          userId: user,
        );
      }

      expect(await db.syncConflictsDao.dismissAll('u1', at: now), 1);

      final active = await db.syncConflictsDao.watchActive().first;
      expect(active.single.userId, 'u2');
    });

    test('rótulo de loja, equipamento e registro inexistente', () async {
      await seed();
      Future<String?> labelOf(OutboxEntity entity, String id) async {
        await db.syncConflictsDao.record(
          entity: entity,
          entityId: id,
          reason: 'x',
          at: now,
          userId: 'u1',
        );
        return (await db.syncConflictsDao.watchActive().first).first.label;
      }

      expect(await labelOf(OutboxEntity.store, 's1'), 'Loja Centro');
      expect(await labelOf(OutboxEntity.equipment, 'e1'), 'Freezer e1');
      expect(await labelOf(OutboxEntity.maintenanceOrder, 'nada'), isNull);
      await db.visitsDao.insertVisit(
        VisitsCompanion.insert(
          id: 'v1',
          storeId: 's1',
          technicianId: 't1',
          checkedInAt: DateTime(2026, 11, 30, 9),
        ),
      );
      expect(await labelOf(OutboxEntity.visit, 'v1'), 'Loja Centro');
      expect(await labelOf(OutboxEntity.visit, 'nada'), isNull);
    });
  });
}
