import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import 'daos/checklist_items_dao.dart';
import 'daos/equipments_dao.dart';
import 'daos/maintenance_orders_dao.dart';
import 'daos/outbox_dao.dart';
import 'daos/photos_dao.dart';
import 'daos/pull_dao.dart';
import 'daos/signatures_dao.dart';
import 'daos/stores_dao.dart';
import 'daos/sync_conflicts_dao.dart';
import 'daos/visits_dao.dart';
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
    Visits,
    Outbox,
    SyncState,
    SyncConflicts,
    OrphanFiles,
    ChecklistItems,
    Signatures,
  ],
  daos: [
    StoresDao,
    EquipmentsDao,
    MaintenanceOrdersDao,
    PhotosDao,
    OutboxDao,
    PullDao,
    SyncConflictsDao,
    ChecklistItemsDao,
    VisitsDao,
    SignaturesDao,
  ],
)
class AppDatabase extends _$AppDatabase {
  /// Banco real, persistido no aparelho.
  AppDatabase() : super(driftDatabase(name: 'kym'));

  /// Para testes: recebe o executor, por exemplo `NativeDatabase.memory()`.
  AppDatabase.forTesting(super.executor);

  /// Foto apagada com arquivo no aparelho, inclusive pela cascata da ordem:
  /// o caminho vai para `orphan_files`, com a marca de se ele já tinha subido,
  /// e o envio das fotos apaga o arquivo. Com um trigger, nenhum caminho de
  /// remoção escapa, nem os que o Dart não vê (a cascata é do SQLite).
  static final photosOrphanFile = Trigger(
    'CREATE TRIGGER IF NOT EXISTS photos_orphan_file AFTER DELETE ON photos '
        'WHEN OLD.local_path IS NOT NULL '
        'BEGIN '
        'INSERT OR IGNORE INTO orphan_files (path, uploaded) '
        "VALUES (OLD.local_path, OLD.upload_status = 'uploaded'); "
        'END',
    'photos_orphan_file',
  );

  /// Como [photosOrphanFile], para o PNG da assinatura (B39).
  static final signaturesOrphanFile = Trigger(
    'CREATE TRIGGER IF NOT EXISTS signatures_orphan_file AFTER DELETE ON '
        'signatures '
        'WHEN OLD.local_path IS NOT NULL '
        'BEGIN '
        'INSERT OR IGNORE INTO orphan_files (path, uploaded) '
        "VALUES (OLD.local_path, OLD.upload_status = 'uploaded'); "
        'END',
    'signatures_orphan_file',
  );

  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
        ...super.allSchemaEntities,
        photosOrphanFile,
        signaturesOrphanFile,
      ];

  @override
  int get schemaVersion => 9;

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
            // B22: avisos de alterações descartadas por conflito.
            await m.createTable(syncConflicts);
          }
          if (from < 5) {
            // B23: novas tentativas do envio do arquivo da foto.
            await m.addColumn(photos, photos.uploadAttempts);
            await m.addColumn(photos, photos.uploadError);
            await m.addColumn(photos, photos.lastUploadAt);
          }
          if (from < 6) {
            // B23: arquivos de fotos apagadas, para liberar o espaço.
            await m.createTable(orphanFiles);
            await m.create(photosOrphanFile);
          }
          if (from < 7) {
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
          if (from < 8) {
            // B33: visitas (check-in e check-out).
            await m.createTable(visits);
            await m.createIndex(visitsStoreTechnicianIdx);
          }
          if (from < 9) {
            // B39: assinatura do responsável.
            await m.createTable(signatures);
            await m.create(signaturesOrphanFile);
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
