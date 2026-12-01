import 'dart:developer' as developer;
import 'dart:typed_data';

import '../database/app_database.dart';
import 'infra/file_stores.dart';
import 'photo_uploader.dart';
import 'retry_policy.dart';
import 'sync_exception.dart';

/// Envio do PNG das assinaturas (B39) para o Storage, depois da linha delas,
/// com as regras do envio das fotos (B23) num caso mais simples: o PNG é
/// pequeno e há no máximo um por ordem. Falta de rede interrompe sem gastar
/// tentativa. Tempo esgotado gasta (com a espera crescente), a não ser que
/// seja o segundo seguido sem nada subir: aí a rede parou e a rodada para.
class SignatureUploader {
  SignatureUploader({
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

  static const contentType = 'image/png';

  Future<UploadResult> run({required String userId}) async {
    final dao = _db.signaturesDao;
    await dao.resetUploading();

    final maxAttempts = _retryPolicy.maxAttempts;
    var uploaded = 0;
    var failed = 0;
    var missing = 0;
    // Tempos esgotados seguidos, sem nenhum envio entre eles.
    var stalled = 0;
    DateTime? nextRetryAt;

    void noteRetry(int attempts, DateTime lastAttemptAt) {
      if (attempts >= maxAttempts) return;
      final at = _retryPolicy.nextAttemptAt(attempts, lastAttemptAt);
      if (at != null && (nextRetryAt == null || at.isBefore(nextRetryAt!))) {
        nextRetryAt = at;
      }
    }

    Future<void> fail(SignatureEntry signature, String error, DateTime at) async {
      await dao.markUploadFailed(signature.id, error, at: at);
      failed++;
      noteRetry(signature.uploadAttempts + 1, at);
    }

    final pending = await dao.listUploadable(
      userId: userId,
      maxAttempts: maxAttempts,
    );
    for (final signature in pending) {
      if (signature.uploadStatus == PhotoUploadStatus.failed &&
          !_retryPolicy.isDue(
            signature.uploadAttempts,
            signature.lastUploadAt,
            _clock(),
          )) {
        noteRetry(signature.uploadAttempts, signature.lastUploadAt ?? _clock());
        continue;
      }

      final startedAt = _clock();
      final Uint8List? bytes;
      try {
        bytes = await _files.read(signature.localPath!);
      } catch (e) {
        developer.log(
          'falha ao ler ${signature.localPath}',
          name: 'kym.sync',
          error: e,
        );
        await fail(signature, 'arquivo local não abre: $e', startedAt);
        continue;
      }
      if (bytes == null) {
        await dao.markUploadFinal(
          signature.id,
          PhotoUploadStatus.missing,
          'arquivo local não encontrado: ${signature.localPath}',
          at: startedAt,
        );
        missing++;
        continue;
      }
      if (bytes.isEmpty) {
        await fail(
          signature,
          'arquivo local vazio: ${signature.localPath}',
          startedAt,
        );
        continue;
      }

      await dao.markUploadStatus(signature.id, PhotoUploadStatus.uploading);
      try {
        await _remote.upload(
          signature.storagePath,
          bytes,
          contentType: contentType,
        );
      } on SyncTimeoutException catch (e) {
        stalled++;
        if (stalled >= 2) {
          // Dois seguidos sem nada subir: a rede parou de andar. Este não
          // gasta tentativa.
          await dao.markUploadStatus(signature.id, signature.uploadStatus);
          return UploadResult(
            uploaded: uploaded,
            failed: failed,
            missing: missing,
            interruptedBy: e,
            nextRetryAt: nextRetryAt,
          );
        }
        // O PNG é pequeno: se o prazo estourou, conta como tentativa, com a
        // espera crescente. Sem isso, um PNG que nunca cabe no prazo ficaria
        // "pendente" para sempre, sem chegar a falha nem ao "Tentar de novo".
        await fail(signature, e.toString(), startedAt);
        continue;
      } on SyncNetworkException catch (e) {
        await dao.markUploadStatus(signature.id, signature.uploadStatus);
        return UploadResult(
          uploaded: uploaded,
          failed: failed,
          missing: missing,
          interruptedBy: e,
          nextRetryAt: nextRetryAt,
        );
      } on SyncServerException catch (e) {
        if (PhotoUploader.permanentCodes.contains(e.code)) {
          await dao.markUploadFinal(
            signature.id,
            PhotoUploadStatus.rejected,
            e.toString(),
            at: startedAt,
          );
          failed++;
        } else {
          await fail(signature, e.toString(), startedAt);
        }
        continue;
      } catch (e) {
        await fail(signature, 'erro inesperado: $e', startedAt);
        continue;
      }
      await dao.markUploaded(signature.id, _clock());
      stalled = 0;
      uploaded++;
    }

    return UploadResult(
      uploaded: uploaded,
      failed: failed,
      missing: missing,
      nextRetryAt: nextRetryAt,
    );
  }
}
