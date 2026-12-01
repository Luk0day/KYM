import 'dart:developer' as developer;
import 'dart:typed_data';

import '../database/app_database.dart';
import 'infra/file_stores.dart';
import 'retry_policy.dart';
import 'sync_cancellation.dart';
import 'sync_exception.dart';

/// Resumo de uma rodada de envio de arquivos.
class UploadResult {
  const UploadResult({
    this.uploaded = 0,
    this.failed = 0,
    this.missing = 0,
    this.released = 0,
    this.interruptedBy,
    this.nextRetryAt,
  });

  /// Arquivos que chegaram ao Storage.
  final int uploaded;

  /// Arquivos recusados pelo servidor, fora do prazo ou que não abriram
  /// nesta rodada.
  final int failed;

  /// Fotos cujo arquivo local não existe mais. Não contam como falha: não há
  /// o que reenviar.
  final int missing;

  /// Arquivos locais apagados: já estão no Storage e a ordem terminou, ou a
  /// foto foi apagada.
  final int released;

  /// A rede caiu ou parou de andar no meio: os arquivos restantes esperam o
  /// próximo gatilho, sem gastar tentativa.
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
/// - Sem rede, interrompe sem gastar tentativa.
/// - Tempo esgotado gasta tentativa só se outro arquivo da rodada subiu (a
///   rede anda; o problema é o arquivo). Dois tempos esgotados seguidos sem
///   nenhum envio bem-sucedido contam como rede parada: interrompe sem gastar
///   tentativa de ninguém.
/// - Erro do servidor marca `failed` e segue, com a espera crescente da
///   [RetryPolicy] (B19). Recusa que repetir não resolve (arquivo acima do
///   limite do bucket, tipo não aceito) vira `rejected`, um estado final.
/// - Arquivo local que não existe mais vira `missing`, também final. Arquivo
///   que existe mas não abre é falha comum: pode voltar a abrir.
/// - Depois do envio, o arquivo local é apagado quando a ordem está concluída
///   ou cancelada e sincronizada (o PDF da B41 usa o arquivo), e quando a foto
///   foi apagada do aparelho: na hora se ele já estava no Storage, depois de
///   [unsentOrphanRetention] se não estava.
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

  /// Códigos HTTP do Storage que não mudam com outra tentativa: arquivo acima
  /// do limite do bucket (413) e tipo não aceito (415).
  static const permanentCodes = {'413', '415'};

  /// Quanto tempo o arquivo de uma foto apagada antes de subir fica no
  /// aparelho. É a única cópia dela: dá tempo de o suporte recuperá-la.
  static const unsentOrphanRetention = Duration(days: 30);

  /// Com [cancellation] acionada (logout, B16), o envio em andamento deixa de
  /// ser esperado e a rodada para como se a rede tivesse caído.
  Future<UploadResult> run({
    required String userId,
    SyncCancellation? cancellation,
  }) async {
    final photos = _db.photosDao;
    // Só uma rodada roda por vez (o SyncService garante), então o que está em
    // `uploading` agora é sobra de um app fechado no meio do envio.
    await photos.resetUploading();

    final maxAttempts = _retryPolicy.maxAttempts;
    var uploaded = 0;
    var failed = 0;
    var missing = 0;
    DateTime? nextRetryAt;

    void noteRetry(int attempts, DateTime lastAttemptAt) {
      if (attempts >= maxAttempts) return;
      final at = _retryPolicy.nextAttemptAt(attempts, lastAttemptAt);
      if (at != null && (nextRetryAt == null || at.isBefore(nextRetryAt!))) {
        nextRetryAt = at;
      }
    }

    Future<void> fail(Photo photo, String error, DateTime at) async {
      await photos.markUploadFailed(photo.id, error, at: at);
      failed++;
      noteRetry(photo.uploadAttempts + 1, at);
    }

    Future<UploadResult> interrupt(SyncNetworkException e) async =>
        UploadResult(
          uploaded: uploaded,
          failed: failed,
          missing: missing,
          released: await _releaseLocalFiles(),
          interruptedBy: e,
          nextRetryAt: nextRetryAt,
        );

    // Tempos esgotados desde o último envio bem-sucedido, ainda sem tentativa
    // gasta: só se sabe se a culpa é do arquivo quando outro sobe.
    final stalled = <(Photo, DateTime, SyncTimeoutException)>[];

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
      final contentType = contentTypeFor(photo.storagePath);
      if (contentType == null) {
        await photos.markUploadFinal(
          photo.id,
          PhotoUploadStatus.rejected,
          'tipo de arquivo não aceito pelo bucket: ${photo.storagePath}',
          at: startedAt,
        );
        failed++;
        continue;
      }

      final Uint8List? bytes;
      try {
        bytes = await _files.read(photo.localPath!);
      } catch (e) {
        // Sem permissão, armazenamento indisponível: pode passar.
        developer.log(
          'falha ao ler ${photo.localPath}',
          name: 'kym.sync',
          error: e,
        );
        await fail(photo, 'arquivo local não abre: $e', startedAt);
        continue;
      }
      if (bytes == null) {
        await photos.markUploadFinal(
          photo.id,
          PhotoUploadStatus.missing,
          'arquivo local não encontrado: ${photo.localPath}',
          at: startedAt,
        );
        missing++;
        continue;
      }
      if (bytes.isEmpty) {
        // Arquivo ainda sendo gravado, ou corrompido.
        await fail(photo, 'arquivo local vazio: ${photo.localPath}', startedAt);
        continue;
      }

      await photos.markUploadStatus(photo.id, PhotoUploadStatus.uploading);
      try {
        final upload = _remote.upload(
          photo.storagePath,
          bytes,
          contentType: contentType,
        );
        await (cancellation?.guard(upload) ?? upload);
      } on SyncTimeoutException catch (e) {
        if (uploaded > 0) {
          // A rede anda nesta rodada: o problema é este arquivo.
          await fail(photo, e.toString(), startedAt);
          continue;
        }
        await photos.markUploadStatus(photo.id, photo.uploadStatus);
        stalled.add((photo, startedAt, e));
        // Dois seguidos sem nada subir: a rede parou de andar. Esperar o
        // prazo de cada arquivo restante só seguraria a rodada.
        if (stalled.length >= 2) return interrupt(e);
        continue;
      } on SyncNetworkException catch (e) {
        await photos.markUploadStatus(photo.id, photo.uploadStatus);
        return interrupt(e);
      } on SyncServerException catch (e) {
        if (permanentCodes.contains(e.code)) {
          await photos.markUploadFinal(
            photo.id,
            PhotoUploadStatus.rejected,
            e.toString(),
            at: startedAt,
          );
          failed++;
        } else {
          await fail(photo, e.toString(), startedAt);
        }
        continue;
      } catch (e) {
        await fail(photo, 'erro inesperado: $e', startedAt);
        continue;
      }
      await photos.markUploaded(photo.id, _clock());
      uploaded++;

      // A rede anda: os tempos esgotados de antes eram culpa dos arquivos.
      for (final (p, at, e) in stalled) {
        await fail(p, e.toString(), at);
      }
      stalled.clear();
    }

    // Um tempo esgotado e nada subiu depois: não dá para culpar o arquivo.
    if (stalled.isNotEmpty) return interrupt(stalled.last.$3);

    return UploadResult(
      uploaded: uploaded,
      failed: failed,
      missing: missing,
      released: await _releaseLocalFiles(),
      nextRetryAt: nextRetryAt,
    );
  }

  /// Apaga os arquivos locais que não são mais necessários: os já enviados
  /// de ordens terminadas e os de fotos apagadas. Não depende da rede.
  Future<int> _releaseLocalFiles() async {
    final photos = _db.photosDao;
    var released = 0;
    for (final photo in await photos.listReleasable()) {
      if (await _delete(photo.localPath!)) {
        await photos.clearLocalPath(photo.id);
        released++;
      }
    }
    final orphans = await photos.listReleasableOrphanFiles(
      unsentBefore: _clock().subtract(unsentOrphanRetention),
    );
    for (final path in orphans) {
      if (await _delete(path)) {
        await photos.forgetOrphanFile(path);
        released++;
      }
    }
    return released;
  }

  Future<bool> _delete(String path) async {
    try {
      await _files.delete(path);
      return true;
    } catch (e) {
      developer.log('falha ao apagar $path', name: 'kym.sync', error: e);
      return false;
    }
  }

  /// Tipo do arquivo pela extensão, entre os que o bucket aceita (JPEG, PNG
  /// e WebP). Nulo para qualquer outro: mandar como JPEG passaria pelo filtro
  /// do bucket e deixaria lá um arquivo que o painel e o PDF não abrem.
  static String? contentTypeFor(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    return null;
  }
}
