import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/database/app_database.dart' as local;
import 'package:kym/app/sync/infra/outbox_mapper.dart';
import 'package:kym/modules/auth/domain/entities/user_role.dart';
import 'package:kym/modules/orders/domain/entities/checklist_item.dart';
import 'package:kym/modules/orders/domain/entities/maintenance_order.dart';
import 'package:kym/modules/orders/domain/entities/maintenance_record.dart';
import 'package:kym/modules/orders/domain/repositories/maintenance_record_repository.dart';
import 'package:kym/modules/orders/domain/rules/maintenance_record_rules.dart';
import 'package:kym/modules/orders/domain/services/checklist_templates.dart';
import 'package:kym/modules/orders/domain/usecases/maintenance_record_usecases.dart';
import 'package:kym/modules/orders/infra/repositories/maintenance_record_repository_impl.dart';
import 'package:mocktail/mocktail.dart';

class _MockRepository extends Mock implements MaintenanceRecordRepository {}

final _now = DateTime.utc(2026, 11, 28, 14, 2);

MaintenanceOrder _order({
  OrderStatus status = OrderStatus.agendada,
  OrderType type = OrderType.preventiva,
  String? assignedTo = 'tec-1',
  String? notes,
  DateTime? startedAt,
}) => MaintenanceOrder(
  id: 'o1',
  equipmentId: 'e1',
  storeId: 's1',
  type: type,
  status: status,
  assignedTo: assignedTo,
  notes: notes,
  startedAt: startedAt,
  createdAt: _now,
  updatedAt: _now,
);

MaintenanceRecord _record({
  MaintenanceOrder? order,
  List<ChecklistItem> checklist = const [],
  int photos = 0,
}) => MaintenanceRecord(
  order: order ?? _order(),
  equipmentName: 'Freezer',
  equipmentCategory: 'refrigeracao',
  storeName: 'Loja Centro',
  checklist: checklist,
  photoCount: photos,
);

ChecklistItem _item(String id, {bool done = false}) => ChecklistItem(
  id: id,
  orderId: 'o1',
  description: 'Item $id',
  done: done,
  position: 0,
);

void main() {
  group('MaintenanceRecordRules', () {
    test('só o técnico atribuído registra ordens abertas', () {
      expect(
        MaintenanceRecordRules.readOnlyReason(
          _order(),
          userId: 'tec-1',
          role: UserRole.tecnico,
        ),
        isNull,
      );
      expect(
        MaintenanceRecordRules.readOnlyReason(
          _order(),
          userId: 'tec-2',
          role: UserRole.tecnico,
        ),
        ReadOnlyReason.notAssignee,
      );
      expect(
        MaintenanceRecordRules.readOnlyReason(
          _order(assignedTo: null),
          userId: 'tec-1',
          role: UserRole.tecnico,
        ),
        ReadOnlyReason.notAssignee,
      );
      expect(
        MaintenanceRecordRules.readOnlyReason(
          _order(assignedTo: 'g'),
          userId: 'g',
          role: UserRole.gestor,
        ),
        ReadOnlyReason.notTechnician,
      );
      for (final status in [OrderStatus.concluida, OrderStatus.cancelada]) {
        expect(
          MaintenanceRecordRules.readOnlyReason(
            _order(status: status),
            userId: 'tec-1',
            role: UserRole.tecnico,
          ),
          ReadOnlyReason.closed,
        );
      }
    });

    test('aberta e agendada ainda não começaram', () {
      expect(
        MaintenanceRecordRules.needsStart(_order(status: OrderStatus.aberta)),
        isTrue,
      );
      expect(MaintenanceRecordRules.needsStart(_order()), isTrue);
      expect(
        MaintenanceRecordRules.needsStart(
          _order(status: OrderStatus.emAndamento),
        ),
        isFalse,
      );
    });

    test('para concluir: checklist completo ou observação, e uma foto', () {
      expect(MaintenanceRecordRules.missingForCompletion(_record()), [
        CompletionRequirement.checklistOrNotes,
        CompletionRequirement.photo,
      ]);
      expect(
        MaintenanceRecordRules.missingForCompletion(
          _record(checklist: [_item('a', done: true)], photos: 1),
        ),
        isEmpty,
      );
      // Item não marcado vale se houver observação.
      expect(
        MaintenanceRecordRules.missingForCompletion(
          _record(
            order: _order(notes: 'Dreno não se aplica'),
            checklist: [_item('a')],
            photos: 2,
          ),
        ),
        isEmpty,
      );
      // Observação só com espaços não conta.
      expect(
        MaintenanceRecordRules.missingForCompletion(
          _record(order: _order(notes: '  '), photos: 1),
        ),
        [CompletionRequirement.checklistOrNotes],
      );
    });

    test('progresso do checklist', () {
      final record = _record(
        checklist: [_item('a', done: true), _item('b'), _item('c', done: true)],
      );
      expect(record.doneCount, 2);
      expect(record.checklistComplete, isFalse);
      expect(_record().checklistComplete, isFalse);
    });
  });

  group('GenericChecklistTemplates', () {
    const templates = GenericChecklistTemplates();

    test('preventiva e corretiva têm itens próprios', () {
      final preventive = templates.itemsFor(type: OrderType.preventiva);
      final corrective = templates.itemsFor(
        type: OrderType.corretiva,
        equipmentCategory: 'refrigeracao',
      );
      expect(preventive, isNotEmpty);
      expect(corrective, isNotEmpty);
      expect(preventive, isNot(corrective));
    });
  });

  group('casos de uso', () {
    late _MockRepository repository;

    setUp(() {
      repository = _MockRepository();
      when(
        () => repository.start(
          any(),
          startedAt: any(named: 'startedAt'),
          checklist: any(named: 'checklist'),
          actorId: any(named: 'actorId'),
        ),
      ).thenAnswer((_) async => true);
    });

    test('StartOrder inicia com a hora do aparelho e o modelo', () async {
      final start = StartOrder(repository, clock: () => _now);

      expect(
        await start(_record(), userId: 'tec-1', role: UserRole.tecnico),
        isTrue,
      );
      verify(
        () => repository.start(
          'o1',
          startedAt: _now,
          checklist: GenericChecklistTemplates.preventive,
          actorId: 'tec-1',
        ),
      ).called(1);
    });

    test('StartOrder não cria checklist para ordem já em andamento (veio de '
        'outro aparelho)', () async {
      final changed = await StartOrder(repository, clock: () => _now)(
        _record(
          order: _order(
            status: OrderStatus.emAndamento,
            startedAt: DateTime.utc(2026, 11, 27, 9),
          ),
        ),
        userId: 'tec-1',
        role: UserRole.tecnico,
      );

      expect(changed, isFalse);
      verifyNever(
        () => repository.start(
          any(),
          startedAt: any(named: 'startedAt'),
          checklist: any(named: 'checklist'),
          actorId: any(named: 'actorId'),
        ),
      );
    });

    test(
      'StartOrder não faz nada para quem só lê ou ordem já pronta',
      () async {
        final start = StartOrder(repository);

        expect(
          await start(_record(), userId: 'tec-2', role: UserRole.tecnico),
          isFalse,
        );
        expect(
          await start(_record(), userId: 'tec-1', role: UserRole.gestor),
          isFalse,
        );
        expect(
          await start(
            _record(
              order: _order(status: OrderStatus.emAndamento),
              checklist: [_item('a')],
            ),
            userId: 'tec-1',
            role: UserRole.tecnico,
          ),
          isFalse,
        );
        verifyNever(
          () => repository.start(
            any(),
            startedAt: any(named: 'startedAt'),
            checklist: any(named: 'checklist'),
            actorId: any(named: 'actorId'),
          ),
        );
      },
    );

    test(
      'ToggleChecklistItem, SaveOrderNotes e SubmitOrderDraft repassam',
      () async {
        when(() => repository.setItemDone(any(), any()))
            .thenAnswer((_) async {});
        when(() => repository.saveNotesDraft(any(), any()))
            .thenAnswer((_) async {});
        when(
          () => repository.submitDraft(any(), actorId: any(named: 'actorId')),
        ).thenAnswer((_) async => 3);

        await ToggleChecklistItem(repository)('i1', done: true);
        await SaveOrderNotes(repository)('o1', '  ');
        await SaveOrderNotes(repository)('o1', 'Trocado o filtro');
        expect(await SubmitOrderDraft(repository)('o1', actorId: 'tec-1'), 3);

        verify(() => repository.setItemDone('i1', true)).called(1);
        verify(() => repository.saveNotesDraft('o1', null)).called(1);
        verify(() => repository.saveNotesDraft('o1', 'Trocado o filtro'))
            .called(1);
      },
    );
  });

  group('MaintenanceRecordRepositoryImpl', () {
    late local.AppDatabase db;
    late MaintenanceRecordRepositoryImpl repository;
    var nextId = 0;

    setUp(() async {
      nextId = 0;
      db = local.AppDatabase.forTesting(NativeDatabase.memory());
      repository = MaintenanceRecordRepositoryImpl(
        db,
        checklistItemId: (_, _) => 'item-${++nextId}',
        clock: () => _now,
      );
      await db.storesDao.upsert(
        local.StoresCompanion.insert(
          id: 's1',
          name: 'Loja Centro',
          qrToken: 'q1',
        ),
      );
      await db.equipmentsDao.upsert(
        local.EquipmentsCompanion.insert(
          id: 'e1',
          storeId: 's1',
          name: 'Freezer',
          qrToken: 'q2',
          category: const Value('refrigeracao'),
        ),
      );
      await db.maintenanceOrdersDao.upsert(
        local.MaintenanceOrdersCompanion.insert(
          id: 'o1',
          equipmentId: 'e1',
          storeId: 's1',
          type: local.OrderType.preventiva,
          status: const Value(local.OrderStatus.agendada),
          assignedTo: const Value('tec-1'),
        ),
      );
    });

    tearDown(() => db.close());

    Future<List<local.OutboxEntry>> queue() => db.outboxDao.listPending();

    Map<String, dynamic> payloadOf(local.OutboxEntry e) =>
        jsonDecode(e.payload) as Map<String, dynamic>;

    Future<void> start() => repository.start(
      'o1',
      startedAt: _now,
      checklist: const ['Limpar filtro', 'Verificar dreno'],
      actorId: 'tec-1',
    );

    test(
      'lê a ordem com equipamento e loja; ordem inexistente dá nulo',
      () async {
        final place = await repository.watchOrder('o1').first;
        expect(place?.equipmentName, 'Freezer');
        expect(place?.equipmentCategory, 'refrigeracao');
        expect(place?.storeName, 'Loja Centro');
        expect(place?.order.status, OrderStatus.agendada);
        expect(await repository.watchOrder('nope').first, isNull);
        expect(await repository.watchPhotoCount('o1').first, 0);
      },
    );

    test(
      'iniciar passa a em andamento e cria o checklist, tudo na fila',
      () async {
        await start();

        final order = (await db.maintenanceOrdersDao.findById('o1'))!;
        expect(order.status, local.OrderStatus.emAndamento);
        expect(order.startedAt?.isAtSameMomentAs(_now), isTrue);

        final items = await repository.watchChecklist('o1').first;
        expect(items.map((i) => (i.description, i.position, i.done)), [
          ('Limpar filtro', 0, false),
          ('Verificar dreno', 1, false),
        ]);

        final entries = await queue();
        expect(entries.map((e) => (e.entity, e.operation)), [
          (local.OutboxEntity.maintenanceOrder, local.OutboxOperation.update),
          (local.OutboxEntity.checklistItem, local.OutboxOperation.insert),
          (local.OutboxEntity.checklistItem, local.OutboxOperation.insert),
        ]);
        expect(entries.every((e) => e.userId == 'tec-1'), isTrue);
        expect(payloadOf(entries.first), {
          'status': 'em_andamento',
          'started_at': '2026-11-28T14:02:00.000Z',
        });
        expect(payloadOf(entries[1]), {
          'id': 'item-1',
          'order_id': 'o1',
          'description': 'Limpar filtro',
          'done': false,
          'position': 0,
        });
        final op = const OutboxMapper().toRemote(entries[1]);
        expect(op.table, 'checklist_items');
        expect(const OutboxMapper().referencedIds(op), ['o1']);
      },
    );

    test('reabrir não duplica o checklist nem reenvia o início', () async {
      await start();
      final changed = await repository.start(
        'o1',
        startedAt: _now,
        checklist: const ['Outro item'],
        actorId: 'tec-1',
      );

      expect(changed, isFalse);
      expect(await repository.watchChecklist('o1').first, hasLength(2));
      expect(await queue(), hasLength(3));
    });

    test(
      'ordem já em andamento não ganha outro checklist nem novo início',
      () async {
        await (db.update(
          db.maintenanceOrders,
        )..where((o) => o.id.equals('o1'))).write(
          const local.MaintenanceOrdersCompanion(
            status: Value(local.OrderStatus.emAndamento),
          ),
        );

        final changed = await repository.start(
          'o1',
          startedAt: _now,
          checklist: const ['Limpar filtro'],
          actorId: 'tec-1',
        );

        expect(changed, isFalse);
        expect(await repository.watchChecklist('o1').first, isEmpty);
        expect(await queue(), isEmpty);
      },
    );

    test('ids do checklist saem da ordem e da posição (iguais em todo '
        'aparelho)', () {
      final a = MaintenanceRecordRepositoryImpl.checklistItemIdFor(
        '6f1c2f9e-7a51-4c1e-9c33-1b8f0d2a4e10',
        0,
      );
      expect(
        MaintenanceRecordRepositoryImpl.checklistItemIdFor(
          '6f1c2f9e-7a51-4c1e-9c33-1b8f0d2a4e10',
          0,
        ),
        a,
      );
      expect(
        MaintenanceRecordRepositoryImpl.checklistItemIdFor(
          '6f1c2f9e-7a51-4c1e-9c33-1b8f0d2a4e10',
          1,
        ),
        isNot(a),
      );
      expect(
        a,
        matches(
          RegExp(
            r'^[0-9a-f]{8}-[0-9a-f]{4}-5[0-9a-f]{3}-[89ab][0-9a-f]{3}-'
            r'[0-9a-f]{12}$',
          ),
        ),
      );
    });

    test('iniciar ordem inexistente falha', () async {
      await expectLater(
        repository.start(
          'nope',
          startedAt: _now,
          checklist: const [],
          actorId: 'tec-1',
        ),
        throwsStateError,
      );
    });

    test('marcar e escrever ficam no rascunho, sem ir para a fila', () async {
      await start();
      final before = (await queue()).length;

      await repository.setItemDone('item-1', true);
      await repository.setItemDone('item-1', false);
      await repository.setItemDone('item-1', true);
      await repository.saveNotesDraft('o1', 'Filtro trocado');

      expect((await queue()).length, before);
      final items = await repository.watchChecklist('o1').first;
      expect(items.first.done, isTrue);
      final order = (await db.maintenanceOrdersDao.findById('o1'))!;
      expect(order.notes, 'Filtro trocado');
      expect(order.notesPendingPush, isTrue);
    });

    test('item ou ordem inexistente no rascunho falha', () async {
      await expectLater(repository.setItemDone('nope', true), throwsStateError);
      await expectLater(
        repository.saveNotesDraft('nope', 'x'),
        throwsStateError,
      );
    });

    test('enviar o rascunho enfileira uma operação por item alterado e uma '
        'para as observações', () async {
      await start();
      await repository.setItemDone('item-1', true);
      await repository.setItemDone('item-1', false);
      await repository.setItemDone('item-2', true);
      await repository.saveNotesDraft('o1', 'Filtro trocado');

      expect(await repository.submitDraft('o1', actorId: 'tec-1'), 3);

      final sent = (await queue()).skip(3).toList();
      expect(sent.map((e) => (e.entity, e.entityId)), [
        (local.OutboxEntity.checklistItem, 'item-1'),
        (local.OutboxEntity.checklistItem, 'item-2'),
        (local.OutboxEntity.maintenanceOrder, 'o1'),
      ]);
      expect(sent.map(payloadOf), [
        {'order_id': 'o1', 'done': false},
        {'order_id': 'o1', 'done': true},
        {'notes': 'Filtro trocado'},
      ]);

      // Sem mudança nova, não enfileira de novo.
      expect(await repository.submitDraft('o1', actorId: 'tec-1'), 0);
      expect(await db.checklistItemsDao.listPendingPush('o1'), isEmpty);
    });

    test('submitAllDrafts leva os rascunhos de todas as ordens à fila, em '
        'nome do técnico atribuído', () async {
      await start();
      final items = await repository.watchChecklist('o1').first;
      for (final e in await queue()) {
        await db.outboxDao.markDone(e.id);
      }
      await repository.setItemDone(items.first.id, true);
      await repository.saveNotesDraft('o1', 'Filtro trocado');

      expect(await repository.submitAllDrafts(), 2);

      final entries = await queue();
      expect(entries.map((e) => e.entity), [
        local.OutboxEntity.checklistItem,
        local.OutboxEntity.maintenanceOrder,
      ]);
      expect(entries.every((e) => e.userId == 'tec-1'), isTrue);
      // Nada mais pendente: chamar de novo não enfileira outra vez.
      expect(await repository.submitAllDrafts(), 0);
    });

    test('o envio confirmado marca o item como sincronizado', () async {
      await start();
      final entry = (await queue())[1];

      await db.outboxDao.markDoneAndSynced(entry, _now);

      final synced = (await db.checklistItemsDao.findById('item-1'))?.syncedAt;
      expect(synced?.isAtSameMomentAs(_now), isTrue);
    });

    test('WatchMaintenanceRecord junta ordem, checklist e fotos', () async {
      await start();
      await repository.setItemDone('item-2', true);

      final record = await WatchMaintenanceRecord(repository)('o1').first;
      expect(record?.equipmentName, 'Freezer');
      expect(record?.storeName, 'Loja Centro');
      expect(record?.doneCount, 1);
      expect(record?.checklist, hasLength(2));
      expect(record?.photoCount, 0);
      expect(await WatchMaintenanceRecord(repository)('nope').first, isNull);
    });
  });

  test('migração da v6 para a v7 cria o checklist sem perder dados', () async {
    final dir = await Directory.systemTemp.createTemp('kym_migration');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/kym.sqlite');

    // Monta um banco no formato da v6: sem checklist_items e sem a coluna
    // de rascunho das observações.
    final v6 = local.AppDatabase.forTesting(NativeDatabase(file));
    await v6.storesDao.upsert(
      local.StoresCompanion.insert(id: 's1', name: 'Loja', qrToken: 'q'),
    );
    await v6.customStatement('DROP TABLE checklist_items');
    await v6.customStatement(
      'ALTER TABLE maintenance_orders DROP COLUMN notes_pending_push',
    );
    // Da v8 (B33); um banco na v6 não a tem.
    await v6.customStatement('DROP TABLE visits');
    await v6.customStatement('PRAGMA user_version = 6');
    await v6.close();

    final v7 = local.AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(v7.close);

    expect((await v7.storesDao.findById('s1'))?.name, 'Loja');
    expect(await v7.checklistItemsDao.countByOrder('o1'), 0);
    await v7.equipmentsDao.upsert(
      local.EquipmentsCompanion.insert(
        id: 'e1',
        storeId: 's1',
        name: 'E',
        qrToken: 'qe',
      ),
    );
    await v7.maintenanceOrdersDao.upsert(
      local.MaintenanceOrdersCompanion.insert(
        id: 'o1',
        equipmentId: 'e1',
        storeId: 's1',
        type: local.OrderType.corretiva,
      ),
    );
    expect(
      (await v7.maintenanceOrdersDao.findById('o1'))?.notesPendingPush,
      isFalse,
    );
  });
}
