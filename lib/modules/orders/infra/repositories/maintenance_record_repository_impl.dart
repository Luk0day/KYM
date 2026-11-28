import 'package:drift/drift.dart' show Value;

import '../../../../app/database/app_database.dart' as local;
import '../../domain/entities/checklist_item.dart';
import '../../domain/repositories/maintenance_record_repository.dart';
import 'order_repository_impl.dart';

class MaintenanceRecordRepositoryImpl implements MaintenanceRecordRepository {
  MaintenanceRecordRepositoryImpl(
    this._db, {
    required this._idGenerator,
    this._clock = DateTime.now,
  });

  final local.AppDatabase _db;
  final String Function() _idGenerator;
  final DateTime Function() _clock;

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
    var changed = false;

    if (order.status == local.OrderStatus.aberta ||
        order.status == local.OrderStatus.agendada) {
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
      );
      changed = true;
    }

    // O checklist nasce uma vez só; reabrir a ordem não duplica os itens.
    if (checklist.isNotEmpty &&
        await _db.checklistItemsDao.countByOrder(orderId) == 0) {
      for (var i = 0; i < checklist.length; i++) {
        final id = _idGenerator();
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
      changed = true;
    }
    return changed;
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

  ChecklistItem _itemFromLocal(local.ChecklistItem row) => ChecklistItem(
    id: row.id,
    orderId: row.orderId,
    description: row.description,
    done: row.done,
    position: row.position,
  );
}
