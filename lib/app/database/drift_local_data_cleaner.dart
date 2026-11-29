import 'dart:developer' as developer;

import 'package:drift/drift.dart';

import '../../modules/auth/domain/services/local_data_cleaner.dart';
import '../sync/infra/file_stores.dart';
import 'app_database.dart';

/// Apaga todas as tabelas do Drift e os arquivos locais das fotos.
///
/// Os arquivos vão primeiro: depois que as linhas somem, ninguém mais sabe
/// onde eles estão. Um arquivo que não puder ser apagado não impede a limpeza
/// do banco (o dado sensível é o que o app mostra).
class DriftLocalDataCleaner implements LocalDataCleaner {
  DriftLocalDataCleaner(this._db, this._files);

  final AppDatabase _db;
  final LocalFileStore _files;

  @override
  Future<void> clearAll() async {
    final photos = await _db.select(_db.photos).get();
    for (final photo in photos) {
      final path = photo.localPath;
      if (path == null) continue;
      try {
        await _files.delete(path);
      } catch (e) {
        developer.log('falha ao apagar $path', name: 'kym.auth', error: e);
      }
    }

    await _db.transaction(() async {
      // Filhas antes das mães; o cascade faria o mesmo, mas assim não depende
      // das chaves estrangeiras estarem ligadas.
      for (final TableInfo<Table, dynamic> table in [
        _db.outbox,
        _db.syncConflicts,
        _db.syncState,
        _db.photos,
        _db.maintenanceOrders,
        _db.equipments,
        _db.stores,
      ]) {
        await _db.delete(table).go();
      }
    });
  }
}
