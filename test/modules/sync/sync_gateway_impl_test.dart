import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/database/app_database.dart';
import 'package:kym/app/sync/incremental_puller.dart';
import 'package:kym/app/sync/sync_exception.dart';
import 'package:kym/app/sync/sync_service.dart';
import 'package:kym/modules/sync/domain/entities/sync_activity.dart';
import 'package:kym/modules/sync/domain/entities/sync_conflict_notice.dart';
import 'package:kym/modules/sync/domain/entities/unsent_operations.dart';
import 'package:kym/modules/sync/infra/services/sync_gateway_impl.dart';

import '../../app/sync/fake_remote_sync_datasource.dart';

void main() {
  late AppDatabase db;
  late FakeRemoteSyncDataSource remote;
  late SyncService service;
  late SyncGatewayImpl gateway;
  var now = DateTime(2026, 11, 24, 14, 32);

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    remote = FakeRemoteSyncDataSource();
    now = DateTime(2026, 11, 24, 14, 32);
    service = SyncService(
      outbox: db.outboxDao,
      remote: remote,
      puller: IncrementalPuller(db: db, remote: remote, clock: () => now),
      clock: () => now,
    );
    gateway = SyncGatewayImpl(
      db.outboxDao,
      service,
      db.syncConflictsDao,
      db.photosDao,
      clock: () => now,
    );
  });

  tearDown(() async {
    await service.dispose();
    await remote.sessionController.close();
    await db.close();
  });

  Future<int> enqueue(String id) => db.outboxDao.enqueue(
        userId: 'u1',
        operation: OutboxOperation.update,
        entity: OutboxEntity.store,
        entityId: id,
        payload: {'name': id},
      );

  test('conta pendentes e recusadas a partir da outbox', () async {
    final a = await enqueue('s-a');
    await enqueue('s-b');
    await db.outboxDao.markFailed(a, 'recusado');

    expect(await gateway.watchPendingCount().first, 2);
    expect(await gateway.watchFailedCount().first, 1);
  });

  test('o serviço começa parado e sem rodada', () async {
    final activity = await gateway.watchActivity().first;

    expect(activity.running, isFalse);
    expect(activity.lastOutcome, isNull);
    expect(activity.lastSuccessAt, isNull);
  });

  test('acompanha a rodada: começa, termina e chega ao servidor', () async {
    final events = <SyncActivity>[];
    final sub = gateway.watchActivity().listen(events.add);
    await pumpEventQueue();

    await gateway.syncNow();
    await pumpEventQueue();
    await sub.cancel();

    expect(events.map((e) => e.running), [false, true, false]);
    expect(events.last.lastOutcome, SyncOutcome.reachedServer);
    expect(events.last.lastSuccessAt, now);
  });

  test('rede caindo vira offline e mantém o último envio bem-sucedido',
      () async {
    await gateway.syncNow();
    final firstSuccess = now;

    now = now.add(const Duration(minutes: 5));
    remote.onFetch = (_, _) => throw const SyncNetworkException('caiu');
    await gateway.syncNow();

    final activity = await gateway.watchActivity().first;
    expect(activity.lastOutcome, SyncOutcome.offline);
    expect(activity.lastSuccessAt, firstSuccess);
  });

  test('servidor recusando o envio não conta como envio bem-sucedido',
      () async {
    await enqueue('s-a');
    remote.onPush = (_) => throw const SyncServerException('recusado');

    await gateway.syncNow();

    var activity = await gateway.watchActivity().first;
    expect(activity.lastOutcome, SyncOutcome.reachedServer);
    expect(activity.lastSuccessAt, isNull);

    // Servidor aceitou na volta seguinte: aí sim conta.
    remote.onPush = null;
    now = now.add(const Duration(minutes: 5));
    await gateway.retryFailed();
    await gateway.syncNow();

    activity = await gateway.watchActivity().first;
    expect(activity.lastSuccessAt, now);
  });

  test('erro do servidor na baixada vira serverError', () async {
    remote.onFetch =
        (_, _) => throw const SyncServerException('coluna', code: '42703');

    await gateway.syncNow();

    final activity = await gateway.watchActivity().first;
    expect(activity.lastOutcome, SyncOutcome.serverError);
    expect(activity.lastSuccessAt, isNull);
  });

  test('retryFailed devolve as recusadas à fila', () async {
    final a = await enqueue('s-a');
    await db.outboxDao.markFailed(a, 'recusado');

    await gateway.retryFailed();

    expect(await gateway.watchFailedCount().first, 0);
    expect((await db.outboxDao.findById(a))!.status, OutboxStatus.pending);
  });

  test('SyncResult.reachedServer só quando a rodada foi até o fim', () {
    expect(const SyncResult().reachedServer, isTrue);
    expect(
      const SyncResult(interruptedBy: SyncNetworkException('x')).reachedServer,
      isFalse,
    );
    expect(const SyncResult(pullError: 'x').reachedServer, isFalse);
  });

  Future<void> recordConflict(String userId, {String entityId = 'o1'}) =>
      db.syncConflictsDao.record(
        entity: OutboxEntity.maintenanceOrder,
        entityId: entityId,
        reason: 'concluida',
        at: now,
        userId: userId,
      );

  test('avisos de conflito: lista os ativos e o "Entendi" os esconde',
      () async {
    await recordConflict('u1');

    final notices = await gateway.watchConflicts().first;
    expect(notices.single.subject, ConflictSubject.order);
    expect(notices.single.label, isNull);
    expect(notices.single.detectedAt, now);

    await gateway.dismissConflicts();

    expect(await gateway.watchConflicts().first, isEmpty);
  });

  test('mostra só os avisos de quem está logado', () async {
    await recordConflict('u1', entityId: 'o1');
    await recordConflict('u2', entityId: 'o2');

    final notices = await gateway.watchConflicts().first;

    expect(notices, hasLength(1));
    expect(notices.single.id, 1);
  });

  test('outro usuário entra: passa a ver só os avisos dele', () async {
    await recordConflict('u1', entityId: 'o1');
    await recordConflict('u2', entityId: 'o2');
    final seen = <int>[];
    final sub = gateway
        .watchConflicts()
        .listen((notices) => seen.add(notices.length));
    await pumpEventQueue();

    remote.userId = 'u2';
    remote.sessionController.add(null);
    await pumpEventQueue();
    await db.syncConflictsDao.dismissAll('u2', at: now);
    await pumpEventQueue();
    await sub.cancel();

    expect(seen.first, 1);
    expect(seen.last, 0);
  });

  test('o "Entendi" não dispensa os avisos de outro usuário', () async {
    await recordConflict('u1', entityId: 'o1');
    await recordConflict('u2', entityId: 'o2');

    await gateway.dismissConflicts();

    remote.userId = 'u2';
    expect(await gateway.watchConflicts().first, hasLength(1));
  });

  test('sem sessão não há avisos', () async {
    await recordConflict('u1');
    remote.session = false;

    expect(await gateway.watchConflicts().first, isEmpty);
  });

  test('o "Entendi" apaga os avisos dispensados há muito tempo', () async {
    await db.syncConflictsDao.record(
      entity: OutboxEntity.store,
      entityId: 's1',
      reason: 'x',
      at: now,
      userId: 'u1',
    );
    await gateway.dismissConflicts();

    now = now.add(SyncGatewayImpl.dismissedRetention * 2);
    await gateway.dismissConflicts();

    expect(await db.select(db.syncConflicts).get(), isEmpty);
  });

  test('converte cada entidade no assunto do aviso', () {
    SyncConflictNotice notice(OutboxEntity entity) => SyncGatewayImpl.toNotice(
          SyncConflictEntry(
            id: 1,
            entity: entity,
            entityId: 'x',
            userId: 'u1',
            reason: 'r',
            detectedAt: now,
          ),
        );

    expect(notice(OutboxEntity.store).subject, ConflictSubject.store);
    expect(notice(OutboxEntity.equipment).subject, ConflictSubject.equipment);
    expect(notice(OutboxEntity.photo).subject, ConflictSubject.photo);
    expect(notice(OutboxEntity.visit).subject, ConflictSubject.visit);
    expect(
      notice(OutboxEntity.storeAssignment).subject,
      ConflictSubject.store,
    );
    expect(notice(OutboxEntity.checklistItem).subject, ConflictSubject.order);
  });

  test('aviso de atribuição cita a loja pelo id composto', () async {
    await db.storesDao.upsert(
      StoresCompanion.insert(id: 's1', name: 'Loja Centro', qrToken: 'q'),
    );
    await db.syncConflictsDao.record(
      entity: OutboxEntity.storeAssignment,
      entityId: 's1:u2',
      reason: 'r',
      at: now,
      userId: 'u1',
    );

    final notices = await gateway.watchConflicts().first;
    expect(notices.single.label, 'Loja Centro');
  });

  test('SyncResult.succeeded exige que nada tenha sido recusado', () {
    expect(const SyncResult(sent: 1).succeeded, isTrue);
    expect(const SyncResult(sent: 1, failed: 1).succeeded, isFalse);
    // Foto recusada pelo Storage (B23) também não é envio bem-sucedido.
    expect(const SyncResult(sent: 1, uploadFailed: 1).succeeded, isFalse);
    expect(const SyncResult(pullError: 'x').succeeded, isFalse);
  });

  group('countUnsent', () {
    Future<int> enqueueFor(String id, String? userId) => db.outboxDao.enqueue(
          userId: userId,
          operation: OutboxOperation.update,
          entity: OutboxEntity.store,
          entityId: id,
          payload: {'name': id},
        );

    test('separa as operações do usuário logado das de outro', () async {
      await enqueueFor('a', 'u1');
      await enqueueFor('b', null);
      await enqueueFor('c', 'u2');

      final unsent = await gateway.countUnsent();

      expect(unsent, const UnsentOperations(own: 2, others: 1));
      expect(await gateway.watchPendingCount().first, 3);
    });

    test('sem sessão, tudo é próprio', () async {
      remote.session = false;
      await enqueueFor('a', 'u1');
      await enqueueFor('b', 'u2');

      expect(await gateway.countUnsent(), const UnsentOperations(own: 2));
    });

    test('soma os arquivos de fotos pendentes por dono', () async {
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
          syncedAt: Value(now),
        ),
      );
      for (final (id, owner) in [('p1', 'u1'), ('p2', 'u2'), ('p3', 'u2')]) {
        await db.photosDao.upsert(
          PhotosCompanion.insert(
            id: id,
            orderId: 'o1',
            storagePath: 'orders/o1/$id.jpg',
            localPath: Value('/fotos/$id.jpg'),
            createdBy: Value(owner),
            syncedAt: Value(now),
          ),
        );
      }

      expect(
        await gateway.countUnsent(),
        const UnsentOperations(own: 1, others: 2),
      );
    });
  });

  test('UnsentOperations: vazia, igualdade e hashCode', () {
    expect(const UnsentOperations().isEmpty, isTrue);
    expect(const UnsentOperations(others: 1).isEmpty, isFalse);
    expect(const UnsentOperations(own: 1).isEmpty, isFalse);
    expect(
      const UnsentOperations(own: 1, others: 2),
      const UnsentOperations(own: 1, others: 2),
    );
    expect(
      const UnsentOperations(own: 1, others: 2).hashCode,
      const UnsentOperations(own: 1, others: 2).hashCode,
    );
    expect(
      const UnsentOperations(own: 1),
      isNot(const UnsentOperations(others: 1)),
    );
  });
}
