import 'dart:developer' as developer;
import 'dart:typed_data';

import '../database/app_database.dart';
import 'infra/file_stores.dart';
import 'retry_policy.dart';
import 'sync_exception.dart';

/// Resumo de uma rodada de envio de arquivos.
class UploadResult {
  const UploadResult({
    this.uploaded = 0,
    this.failed = 0,
    this.released = 0,
    this.interruptedBy,
    this.nextRetryAt,
  });

  /// Arquivos que chegaram ao Storage.
  final int uploaded;

  /// Arquivos recusados ou ilegíveis nesta rodada.
  final int failed;

  /// Arquivos locais apagados porque já estão no Storage e a ordem terminou.
  final int released;

  /// A rede caiu no meio: os arquivos restantes esperam a próxima conexão.
  final SyncNetworkException? interruptedBy;

  /// Quando há arquivo falho a tentar de novo. Nulo se não há.
  final DateTime? nextRetryAt;
}

/// Envio das fotos pendentes (B23): sobe para o Storage os arquivos tirados
/// offline cuja linha já está no servidor.
///
/// Regras:
/// - A ordem é: linha da ordem → linha da foto (as duas pela outbox) →
///   arquivo. A política do Storage só aceita a foto depois da linha dela
///   (`has_own_photo_record`).
/// - O envio usa `upsert`: reenviar depois de um sucesso parcial (o app
///   fechou com a foto em `uploading`) não duplica.
/// - Erro de rede interrompe sem gastar tentativa; erro do servidor marca
///   `failed` e segue, com a espera crescente da [RetryPolicy] (B19).
/// - Arquivo local que sumiu ou não abre vira `failed` com as tentativas
///   esgotadas, sem travar os outros.
/// - Depois do envio, o arquivo local é apagado só quando a ordem está
///   concluída ou cancelada e sincronizada (o PDF da B41 usa o arquivo).
class PhotoUploader {
  PhotoUploader({
    required this._db,
    required this._remote,
    required this._files,
    this._retryPolicy = const RetryPolicy(),
    this._clock = DateTime.now,
  });

  final AppDatabase _db;
  final RemoteFileStorage _remote;
  final LocalFileStore _files;
  final RetryPolicy _retryPolicy;
  final DateTime Function() _clock;

  Future<UploadResult> run({required String userId}) async {
    final photos = _db.photosDao;
    // Só uma rodada roda por vez (o SyncService garante), então o que está em
    // `uploading` agora é sobra de um app fechado no meio do envio.
    await photos.resetUploading();

    final maxAttempts = _retryPolicy.maxAttempts;
    var uploaded = 0;
    var failed = 0;
    DateTime? nextRetryAt;

    void noteRetry(int attempts, DateTime lastAttemptAt) {
      if (attempts >= maxAttempts) return;
      final at = _retryPolicy.nextAttemptAt(attempts, lastAttemptAt);
      if (at != null && (nextRetryAt == null || at.isBefore(nextRetryAt!))) {
        nextRetryAt = at;
      }
    }

    final pending = await photos.listUploadable(
      userId: userId,
      maxAttempts: maxAttempts,
    );
    for (final photo in pending) {
      if (photo.uploadStatus == PhotoUploadStatus.failed &&
          !_retryPolicy.isDue(
            photo.uploadAttempts,
            photo.lastUploadAt,
            _clock(),
          )) {
        noteRetry(photo.uploadAttempts, photo.lastUploadAt ?? _clock());
        continue;
      }

      final startedAt = _clock();
      final bytes = await _read(photo.localPath!);
      if (bytes == null) {
        await photos.markUploadFailed(
          photo.id,
          'arquivo local não encontrado: ${photo.localPath}',
          at: startedAt,
          exhaust: maxAttempts,
        );
        failed++;
        continue;
      }

      await photos.markUploadStatus(photo.id, PhotoUploadStatus.uploading);
      try {
        await _remote.upload(
          photo.storagePath,
          bytes,
          contentType: contentTypeFor(photo.storagePath),
        );
      } on SyncNetworkException catch (e) {
        await photos.markUploadStatus(photo.id, photo.uploadStatus);
        return UploadResult(
          uploaded: uploaded,
          failed: failed,
          interruptedBy: e,
          nextRetryAt: nextRetryAt,
        );
      } catch (e) {
        await photos.markUploadFailed(
          photo.id,
          e is SyncException ? e.toString() : 'erro inesperado: $e',
          at: startedAt,
        );
        failed++;
        noteRetry(photo.uploadAttempts + 1, startedAt);
        continue;
      }
      await photos.markUploaded(photo.id, _clock());
      uploaded++;
    }

    return UploadResult(
      uploaded: uploaded,
      failed: failed,
      released: await _releaseLocalFiles(),
      nextRetryAt: nextRetryAt,
    );
  }

  Future<Uint8List?> _read(String path) async {
    try {
      final bytes = await _files.read(path);
      return bytes == null || bytes.isEmpty ? null : bytes;
    } catch (e) {
      // Sem permissão ou arquivo corrompido: trata como ausente.
      developer.log('falha ao ler $path', name: 'kym.sync', error: e);
      return null;
    }
  }

  Future<int> _releaseLocalFiles() async {
    var released = 0;
    for (final photo in await _db.photosDao.listReleasable()) {
      try {
        await _files.delete(photo.localPath!);
      } catch (e) {
        developer.log(
          'falha ao apagar ${photo.localPath}',
          name: 'kym.sync',
          error: e,
        );
        continue;
      }
      await _db.photosDao.clearLocalPath(photo.id);
      released++;
    }
    return released;
  }

  /// Tipo do arquivo pela extensão. O bucket só aceita JPEG, PNG e WebP.
  static String contentTypeFor(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    return 'image/jpeg';
  }
}
