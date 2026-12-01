import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables.dart';

part 'sync_conflicts_dao.g.dart';

/// Avisos de alterações locais descartadas por conflito com o servidor (B22).
@DriftAccessor(tables: [SyncConflicts])
class SyncConflictsDao extends DatabaseAccessor<AppDatabase>
    with _$SyncConflictsDaoMixin {
  SyncConflictsDao(super.db);

  /// Registra o conflito com o nome do registro como ele está no aparelho
  /// (antes de a versão do servidor substituí-lo). Devolve o id do aviso.
  Future<int> record({
    required OutboxEntity entity,
    required String entityId,
    required String reason,
    required DateTime at,
    required String userId,
  }) async =>
      into(syncConflicts).insert(
        SyncConflictsCompanion.insert(
          entity: entity,
          entityId: entityId,
          userId: userId,
          reason: reason,
          label: Value(await _labelFor(entity, entityId)),
          detectedAt: Value(at),
        ),
      );

  /// Avisos ainda não dispensados, de todos os usuários, do mais novo ao mais
  /// antigo. Quem mostra filtra pelo usuário logado.
  Stream<List<SyncConflictEntry>> watchActive() => (select(syncConflicts)
        ..where((c) => c.dismissedAt.isNull())
        ..orderBy([(c) => OrderingTerm.desc(c.id)]))
      .watch();

  /// "Entendi": dispensa os avisos ativos de [userId]. Devolve quantos foram.
  Future<int> dismissAll(String userId, {required DateTime at}) =>
      (update(syncConflicts)
            ..where((c) => c.dismissedAt.isNull() & c.userId.equals(userId)))
          .write(SyncConflictsCompanion(dismissedAt: Value(at)));

  /// Apaga os avisos dispensados antes de [olderThan].
  Future<int> purgeDismissed({required DateTime olderThan}) =>
      (delete(syncConflicts)
            ..where((c) => c.dismissedAt.isSmallerThanValue(olderThan)))
          .go();

  Future<String?> _labelFor(OutboxEntity entity, String id) async {
    final db = attachedDatabase;
    switch (entity) {
      case OutboxEntity.maintenanceOrder:
        final query = db.select(db.maintenanceOrders).join([
          innerJoin(
            db.equipments,
            db.equipments.id.equalsExp(db.maintenanceOrders.equipmentId),
          ),
          innerJoin(
            db.stores,
            db.stores.id.equalsExp(db.maintenanceOrders.storeId),
          ),
        ])
          ..where(db.maintenanceOrders.id.equals(id));
        final row = await query.getSingleOrNull();
        if (row == null) return null;
        return '${row.readTable(db.equipments).name} · '
            '${row.readTable(db.stores).name}';
      case OutboxEntity.equipment:
        return (await db.equipmentsDao.findById(id))?.name;
      case OutboxEntity.store:
        return (await db.storesDao.findById(id))?.name;
      case OutboxEntity.storeAssignment:
        // Id composto `loja:usuário` (B29): o aviso cita a loja.
        return (await db.storesDao.findById(id.split(':').first))?.name;
      case OutboxEntity.checklistItem:
        // Item do registro de manutenção (B36): o aviso cita a ordem dele.
        final item = await db.checklistItemsDao.findById(id);
        if (item == null) return null;
        return _labelFor(OutboxEntity.maintenanceOrder, item.orderId);
      case OutboxEntity.signature:
        final signature = await (db.select(db.signatures)
              ..where((s) => s.id.equals(id)))
            .getSingleOrNull();
        if (signature == null) return null;
        return _labelFor(OutboxEntity.maintenanceOrder, signature.orderId);
      case OutboxEntity.photo:
        return null;
      case OutboxEntity.visit:
        final visit = await db.visitsDao.findById(id);
        if (visit == null) return null;
        return (await db.storesDao.findById(visit.storeId))?.name;
    }
  }
}
