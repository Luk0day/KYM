import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import 'daos/checklist_items_dao.dart';
import 'daos/equipments_dao.dart';
import 'daos/maintenance_orders_dao.dart';
import 'daos/outbox_dao.dart';
import 'daos/photos_dao.dart';
import 'daos/pull_dao.dart';
import 'daos/stores_dao.dart';
import 'enums.dart';
import 'tables.dart';

export 'enums.dart';

part 'app_database.g.dart';

@DriftDatabase(
  tables: [
    Stores,
    Equipments,
    MaintenanceOrders,
    Photos,
    Outbox,
    SyncState,
    ChecklistItems,
  ],
  daos: [
    StoresDao,
    EquipmentsDao,
    MaintenanceOrdersDao,
    PhotosDao,
    OutboxDao,
    PullDao,
    ChecklistItemsDao,
  ],
)
class AppDatabase extends _$AppDatabase {
  /// Banco real, persistido no aparelho.
  AppDatabase() : super(driftDatabase(name: 'kym'));

  /// Para testes: recebe o executor, por exemplo `NativeDatabase.memory()`.
  AppDatabase.forTesting(super.executor);

  @override
  int get schemaVersion => 4;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        onUpgrade: (m, from, to) async {
          // Próximas versões: aumente `schemaVersion` e migre por etapas, sem
          // recriar tabelas (isso apagaria dados offline ainda não enviados).
          if (from < 2) {
            // B19: espera entre tentativas, limpeza e dono de cada item da
            // outbox.
            await m.addColumn(outbox, outbox.lastAttemptAt);
            await m.addColumn(outbox, outbox.userId);
          }
          if (from < 3) {
            // B20: baixada incremental por updated_at.
            await m.addColumn(stores, stores.updatedAt);
            await m.addColumn(equipments, equipments.updatedAt);
            await m.createTable(syncState);
          }
          if (from < 4) {
            // B36: checklist da ordem e rascunho das observações.
            await m.createTable(checklistItems);
            await m.createIndex(checklistOrderIdx);
            // Banco parcial (ex.: só a outbox, como no teste da v1) não tem a
            // tabela de ordens para receber a coluna.
            if (await _hasTable(maintenanceOrders.actualTableName)) {
              await m.addColumn(
                maintenanceOrders,
                maintenanceOrders.notesPendingPush,
              );
            }
          }
        },
        beforeOpen: (details) async {
          // O SQLite não aplica chaves estrangeiras por padrão.
          await customStatement('PRAGMA foreign_keys = ON');
        },
      );

  Future<bool> _hasTable(String name) async {
    final rows = await customSelect(
      "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
      variables: [Variable.withString(name)],
    ).get();
    return rows.isNotEmpty;
  }
}
