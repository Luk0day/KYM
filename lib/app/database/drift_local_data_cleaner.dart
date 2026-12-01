import 'dart:developer' as developer;

import '../../modules/auth/domain/services/local_data_cleaner.dart';
import '../storage/key_value_store.dart';
import '../storage/storage_keys.dart';
import '../sync/infra/file_stores.dart';
import '../sync/sync_service.dart';
import 'app_database.dart';

/// Apaga todas as tabelas do Drift e os arquivos locais do usuário que saiu
/// (fotos e o que mais os triggers registrarem como órfão, como as
/// assinaturas).
///
/// Primeiro pausa a sincronização e espera a rodada em andamento: sem isso
/// ela continuaria gravando no banco depois da limpeza, com dados do usuário
/// que saiu. No fim a sincronização volta a poder rodar, sem o progresso do
/// anterior, para o próximo usuário.
///
/// Com [markers], a limpeza fica marcada como pendente até terminar: se
/// falhar (ou o app for encerrado no meio), [clearIfPending] a refaz na
/// próxima abertura, antes de alguém entrar.
class DriftLocalDataCleaner implements LocalDataCleaner {
  DriftLocalDataCleaner(this._db, this._files, {this._sync, this._markers});

  final AppDatabase _db;
  final LocalFileStore _files;
  final SyncService? _sync;
  final KeyValueStore? _markers;

  @override
  Future<void> clearAll() async {
    await _markers?.write(StorageKeys.localDataCleanupPending, 'true');
    await _sync?.pause();
    try {
      final paths = await _clearTables();
      // Só depois do commit: se a transação falhasse, as linhas ficariam
      // apontando para arquivos que não existem mais.
      for (final path in paths) {
        await _deleteFile(path);
      }
      _sync?.resetProgress();
    } finally {
      _sync?.resume();
    }
    await _markers?.delete(StorageKeys.localDataCleanupPending);
  }

  @override
  Future<void> clearIfPending() async {
    final pending = await _markers?.read(StorageKeys.localDataCleanupPending);
    if (pending != null) await clearAll();
  }

  /// Apaga as linhas e devolve os caminhos dos arquivos locais que elas
  /// deixaram.
  ///
  /// Percorre todas as tabelas do banco, então uma tabela nova não fica com
  /// dados do usuário anterior. A ordem é a inversa da declaração (filhas
  /// antes das mães; o cascade faria o mesmo). `orphan_files` vai por último:
  /// apagar fotos e assinaturas dispara os triggers que registram os
  /// arquivos delas ali, e é dali que saem os caminhos.
  Future<List<String>> _clearTables() => _db.transaction(() async {
    final orphans = _db.orphanFiles;
    for (final table in _db.allTables.toList().reversed) {
      if (table.actualTableName == orphans.actualTableName) continue;
      await _db.delete(table).go();
    }
    final paths = [
      for (final row in await _db.select(orphans).get()) row.path,
    ];
    await _db.delete(orphans).go();
    return paths;
  });

  Future<void> _deleteFile(String path) async {
    try {
      await _files.delete(path);
    } catch (e) {
      // Um arquivo que não puder ser apagado não desfaz a limpeza do banco
      // (o dado sensível é o que o app mostra).
      developer.log('falha ao apagar $path', name: 'kym.auth', error: e);
    }
  }
}
