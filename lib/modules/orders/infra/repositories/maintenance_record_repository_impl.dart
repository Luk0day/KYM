import 'package:drift/drift.dart' show Value;
import 'package:uuid/uuid.dart';

import '../../../../app/database/app_database.dart' as local;
import '../../domain/entities/checklist_item.dart';
import '../../domain/repositories/maintenance_record_repository.dart';
import 'order_repository_impl.dart';

class MaintenanceRecordRepositoryImpl implements MaintenanceRecordRepository {
  MaintenanceRecordRepositoryImpl(
    this._db, {
    this._checklistItemId = checklistItemIdFor,
    this._clock = DateTime.now,
  });

  final local.AppDatabase _db;
  final String Function(String orderId, int position) _checklistItemId;
  final DateTime Function() _clock;

  /// Id do item do checklist derivado da ordem e da posição (uuid v5). Dois
  /// aparelhos que iniciam a mesma ordem geram os mesmos ids, e o insert no
  /// servidor (que ignora duplicados) não repete os itens.
  static String checklistItemIdFor(String orderId, int position) =>
      const Uuid().v5(_checklistNamespace, '$orderId:$position');

  /// Namespace fixo do uuid v5 dos itens do checklist.
  static const _checklistNamespace = '5f0d3c9a-2b7e-4c61-9a8e-1d4b6e2f7a30';

  @override
  Stream<OrderWithPlace?> watchOrder(String orderId) => _db.maintenanceOrdersDao
      .watchWithPlace(orderId)
      .map(
        (row) => row == null
            ? null
            : (
                order: orderFromLocal(row.order),
                equipmentName: row.equipment.name,
                equipmentCategory: row.equipment.category,
                storeName: row.store.name,
              ),
      );

  @override
  Stream<List<ChecklistItem>> watchChecklist(String orderId) => _db
      .checklistItemsDao
      .watchByOrder(orderId)
      .map((rows) => rows.map(_itemFromLocal).toList());

  @override
  Stream<int> watchPhotoCount(String orderId) =>
      _db.photosDao.watchCountByOrder(orderId);

  @override
  Future<bool> start(
    String orderId, {
    required DateTime startedAt,
    required List<String> checklist,
    required String actorId,
  }) => _db.transaction(() async {
    final order = await _db.maintenanceOrdersDao.findById(orderId);
    if (order == null) {
      throw StateError('ordem $orderId não existe no banco local');
    }
    // Só a passagem de aberta ou agendada para em andamento inicia a ordem e
    // cria o checklist. Uma ordem já em andamento foi iniciada antes, talvez
    // em outro aparelho: criar outro checklist duplicaria os itens.
    if (order.status != local.OrderStatus.aberta &&
        order.status != local.OrderStatus.agendada) {
      return false;
    }
    await (_db.update(
      _db.maintenanceOrders,
    )..where((o) => o.id.equals(orderId))).write(
      local.MaintenanceOrdersCompanion(
        status: const Value(local.OrderStatus.emAndamento),
        startedAt: Value(startedAt),
        updatedAt: Value(_clock()),
      ),
    );
    await _db.outboxDao.enqueue(
      operation: local.OutboxOperation.update,
      entity: local.OutboxEntity.maintenanceOrder,
      entityId: orderId,
      userId: actorId,
      payload: {
        'status': local.OrderStatus.emAndamento.dbValue,
        'started_at': startedAt.toUtc().toIso8601String(),
      },
      // Sem condição de status: se o gestor encerrou a ordem enquanto o
      // técnico estava offline, o banco recusa o início (guard_closed_order,
      // KY409) e vira o conflito comum da B22. A ordem continua encerrada e o
      // checklist e as fotos sobem (regra 4 da sincronização no README).
    );

    // O checklist nasce uma vez só; reabrir a ordem não duplica os itens.
    if (checklist.isNotEmpty &&
        await _db.checklistItemsDao.countByOrder(orderId) == 0) {
      for (var i = 0; i < checklist.length; i++) {
        final id = _checklistItemId(orderId, i);
        await _db.checklistItemsDao.upsert(
          local.ChecklistItemsCompanion.insert(
            id: id,
            orderId: orderId,
            description: checklist[i],
            position: Value(i),
          ),
        );
        await _db.outboxDao.enqueue(
          operation: local.OutboxOperation.insert,
          entity: local.OutboxEntity.checklistItem,
          entityId: id,
          userId: actorId,
          payload: {
            'id': id,
            'order_id': orderId,
            'description': checklist[i],
            'done': false,
            'position': i,
          },
        );
      }
    }
    return true;
  });

  @override
  Future<void> setItemDone(String itemId, bool done) async {
    final updated = await _db.checklistItemsDao.setDone(itemId, done);
    if (updated == 0) {
      throw StateError('item $itemId não existe no banco local');
    }
  }

  @override
  Future<void> saveNotesDraft(String orderId, String? notes) async {
    final updated =
        await (_db.update(
          _db.maintenanceOrders,
        )..where((o) => o.id.equals(orderId))).write(
          local.MaintenanceOrdersCompanion(
            notes: Value(notes),
            notesPendingPush: const Value(true),
            updatedAt: Value(_clock()),
          ),
        );
    if (updated == 0) {
      throw StateError('ordem $orderId não existe no banco local');
    }
  }

  @override
  Future<int> submitDraft(
    String orderId, {
    required String actorId,
  }) => _db.transaction(() async {
    var queued = 0;
    for (final item in await _db.checklistItemsDao.listPendingPush(orderId)) {
      await _db.outboxDao.enqueue(
        operation: local.OutboxOperation.update,
        entity: local.OutboxEntity.checklistItem,
        entityId: item.id,
        userId: actorId,
        // order_id vai junto para a fila esperar a ordem, se ela ainda
        // não tiver subido.
        payload: {'order_id': orderId, 'done': item.done},
      );
      await _db.checklistItemsDao.clearPendingPush(item.id);
      queued++;
    }

    final order = await _db.maintenanceOrdersDao.findById(orderId);
    if (order != null && order.notesPendingPush) {
      await _db.outboxDao.enqueue(
        operation: local.OutboxOperation.update,
        entity: local.OutboxEntity.maintenanceOrder,
        entityId: orderId,
        userId: actorId,
        payload: {'notes': order.notes},
      );
      await (_db.update(
        _db.maintenanceOrders,
      )..where((o) => o.id.equals(orderId))).write(
        const local.MaintenanceOrdersCompanion(notesPendingPush: Value(false)),
      );
      queued++;
    }
    return queued;
  });

  @override
  Future<int> submitAllDrafts() => _db.transaction(() async {
    final orderIds = {
      ...await _db.maintenanceOrdersDao.listNotesDraftIds(),
      for (final item in await _db.checklistItemsDao.listAllPendingPush())
        item.orderId,
    };
    var queued = 0;
    for (final orderId in orderIds) {
      final order = await _db.maintenanceOrdersDao.findById(orderId);
      final actorId = order?.assignedTo;
      // Sem técnico atribuído ninguém edita o registro: não há rascunho dele.
      if (actorId == null) continue;
      queued += await submitDraft(orderId, actorId: actorId);
    }
    return queued;
  });

  ChecklistItem _itemFromLocal(local.ChecklistItem row) => ChecklistItem(
    id: row.id,
    orderId: row.orderId,
    description: row.description,
    done: row.done,
    position: row.position,
  );
}
