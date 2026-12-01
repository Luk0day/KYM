import 'dart:developer' as developer;

import 'package:drift/drift.dart';

import '../../modules/auth/domain/services/local_data_cleaner.dart';
import '../sync/infra/file_stores.dart';
import '../sync/sync_service.dart';
import 'app_database.dart';

/// Apaga todas as tabelas do Drift e os arquivos locais das fotos (as das
/// linhas e as da lista de órfãos).
///
/// Primeiro pausa a sincronização e espera a rodada em andamento: sem isso
/// ela continuaria gravando no banco depois da limpeza, com dados do usuário
/// que saiu. Os arquivos vão antes das linhas: depois que elas somem, ninguém
/// mais sabe onde eles estão. Um arquivo que não puder ser apagado não impede
/// a limpeza do banco (o dado sensível é o que o app mostra). No fim a
/// sincronização volta a poder rodar, para o próximo usuário.
class DriftLocalDataCleaner implements LocalDataCleaner {
  DriftLocalDataCleaner(this._db, this._files, {this._sync});

  final AppDatabase _db;
  final LocalFileStore _files;
  final SyncService? _sync;

  @override
  Future<void> clearAll() async {
    await _sync?.pause();
    try {
      await _clear();
    } finally {
      _sync?.resume();
    }
  }

  Future<void> _deleteFile(String path) async {
    try {
      await _files.delete(path);
    } catch (e) {
      developer.log('falha ao apagar $path', name: 'kym.auth', error: e);
    }
  }

  Future<void> _clear() async {
    final photos = await _db.select(_db.photos).get();
    for (final photo in photos) {
      final path = photo.localPath;
      if (path == null) continue;
      await _deleteFile(path);
    }
    for (final orphan in await _db.photosDao.listOrphanFiles()) {
      await _deleteFile(orphan.path);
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
        // Por último: apagar fotos e ordens (por cascata) dispara o trigger que
        // registra os arquivos delas como órfãos.
        _db.orphanFiles,
      ]) {
        await _db.delete(table).go();
      }
    });
  }
}
