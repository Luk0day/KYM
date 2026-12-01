import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables.dart';

part 'maintenance_orders_dao.g.dart';

typedef AgendaRow = ({
  MaintenanceOrder order,
  Equipment equipment,
  Store store,
});

@DriftAccessor(tables: [MaintenanceOrders, Equipments, Stores])
class MaintenanceOrdersDao extends DatabaseAccessor<AppDatabase>
    with _$MaintenanceOrdersDaoMixin {
  MaintenanceOrdersDao(super.db);

  Future<void> upsert(Insertable<MaintenanceOrder> order) =>
      into(maintenanceOrders).insertOnConflictUpdate(order);

  /// Ordens com observações no rascunho ainda não enfileiradas (B36). A
  /// baixada (B20) não as sobrescreve, para não apagar o que o técnico
  /// digitou.
  Future<List<String>> listNotesDraftIds() async {
    final rows = await (select(
      maintenanceOrders,
    )..where((o) => o.notesPendingPush.equals(true))).get();
    return [for (final row in rows) row.id];
  }

  Future<MaintenanceOrder?> findById(String id) => (select(
    maintenanceOrders,
  )..where((o) => o.id.equals(id))).getSingleOrNull();

  Future<List<MaintenanceOrder>> listAll() => (select(
    maintenanceOrders,
  )..orderBy([(o) => OrderingTerm.desc(o.createdAt)])).get();

  Stream<List<MaintenanceOrder>> watchAll() => (select(
    maintenanceOrders,
  )..orderBy([(o) => OrderingTerm.desc(o.createdAt)])).watch();

  Stream<MaintenanceOrder?> watchById(String id) => (select(
    maintenanceOrders,
  )..where((o) => o.id.equals(id))).watchSingleOrNull();

  Stream<List<MaintenanceOrder>> watchByStore(String storeId) =>
      (select(maintenanceOrders)
            ..where((o) => o.storeId.equals(storeId))
            ..orderBy([(o) => OrderingTerm.desc(o.createdAt)]))
          .watch();

  Stream<List<MaintenanceOrder>> watchByEquipment(String equipmentId) =>
      (select(maintenanceOrders)
            ..where((o) => o.equipmentId.equals(equipmentId))
            ..orderBy([(o) => OrderingTerm.desc(o.createdAt)]))
          .watch();

  Future<List<MaintenanceOrder>> listByStore(String storeId) =>
      (select(maintenanceOrders)
            ..where((o) => o.storeId.equals(storeId))
            ..orderBy([(o) => OrderingTerm.desc(o.createdAt)]))
          .get();

  Future<List<MaintenanceOrder>> listByEquipment(String equipmentId) =>
      (select(maintenanceOrders)
            ..where((o) => o.equipmentId.equals(equipmentId))
            ..orderBy([(o) => OrderingTerm.desc(o.createdAt)]))
          .get();

  /// A ordem com o equipamento e a loja (registro de manutenção, B36). Emite
  /// `null` se a ordem não existe.
  Stream<AgendaRow?> watchWithPlace(String orderId) {
    final query = select(maintenanceOrders).join([
      innerJoin(
        equipments,
        equipments.id.equalsExp(maintenanceOrders.equipmentId),
      ),
      innerJoin(stores, stores.id.equalsExp(maintenanceOrders.storeId)),
    ])..where(maintenanceOrders.id.equals(orderId));
    return query.watchSingleOrNull().map(
      (row) => row == null
          ? null
          : (
              order: row.readTable(maintenanceOrders),
              equipment: row.readTable(equipments),
              store: row.readTable(stores),
            ),
    );
  }

  /// Ordens com o equipamento e a loja, para a agenda. Sem as canceladas e,
  /// quando [assignedTo] vier preenchido, só as atribuídas a essa pessoa.
  /// O innerJoin não perde ordens porque as chaves estrangeiras estão ligadas:
  /// a sincronização (B20) precisa gravar lojas e equipamentos antes das ordens.
  Stream<List<AgendaRow>> watchAgenda({String? assignedTo}) {
    final query =
        select(maintenanceOrders).join([
            innerJoin(
              equipments,
              equipments.id.equalsExp(maintenanceOrders.equipmentId),
            ),
            innerJoin(stores, stores.id.equalsExp(maintenanceOrders.storeId)),
          ])
          ..where(
            maintenanceOrders.status.equalsValue(OrderStatus.cancelada).not(),
          )
          ..orderBy([
            OrderingTerm.asc(maintenanceOrders.scheduledFor),
            OrderingTerm.asc(equipments.name),
          ]);

    if (assignedTo != null) {
      query.where(maintenanceOrders.assignedTo.equals(assignedTo));
    }

    return query.watch().map(
      (rows) => [
        for (final row in rows)
          (
            order: row.readTable(maintenanceOrders),
            equipment: row.readTable(equipments),
            store: row.readTable(stores),
          ),
      ],
    );
  }
}
