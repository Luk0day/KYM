import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../infra/file_stores.dart';
import '../sync_exception.dart';
import 'supabase_remote_sync_datasource.dart';

/// Envia os arquivos para o bucket privado `order-files` (B05). As políticas
/// do Storage decidem quem pode enviar o quê: a foto só depois da linha dela
/// em `photos`, e a assinatura por quem pode escrever na ordem.
class SupabaseRemoteFileStorage implements RemoteFileStorage {
  SupabaseRemoteFileStorage(
    this._client, {
    this.bucket = 'order-files',
    this.timeout = const Duration(seconds: 60),
    this.minBytesPerSecond = 64 * 1024,
  });

  final SupabaseClient _client;
  final String bucket;

  /// Espera mínima por resposta (o arquivo é maior que uma linha, então ela
  /// já é maior que a do envio da fila).
  final Duration timeout;

  /// Velocidade mais baixa que ainda conta como rede funcionando. O prazo de
  /// cada arquivo cresce com o tamanho dele, para uma foto grande num 3G
  /// lento não estourar o prazo em toda rodada.
  final int minBytesPerSecond;

  /// Prazo para enviar [bytes] bytes.
  Duration timeoutFor(int bytes) =>
      timeout + Duration(milliseconds: bytes * 1000 ~/ minBytesPerSecond);

  @override
  Future<void> upload(
    String path,
    Uint8List bytes, {
    required String contentType,
  }) async {
    // Sem as novas tentativas internas do storage_client: quem decide repetir
    // é a RetryPolicy do envio das fotos.
    final retries = StorageRetryController();
    try {
      await _client.storage
          .from(bucket)
          .uploadBinary(
            path,
            bytes,
            fileOptions: FileOptions(upsert: true, contentType: contentType),
            retryAttempts: 0,
            retryController: retries,
          )
          .timeout(timeoutFor(bytes.length));
    } on TimeoutException {
      // O Dart não cancela a requisição em andamento; o `upsert` faz um envio
      // atrasado que ainda chegue valer o mesmo que o próximo.
      retries.cancel();
      throw SyncTimeoutException(
        'envio de $path passou de ${timeoutFor(bytes.length).inSeconds} s',
      );
    } catch (error) {
      throw classifyStorageError(error);
    }
  }
}

/// Nomes de exceção que o storage_client põe no `statusCode` quando não houve
/// resposta HTTP e que de fato são falha de conexão.
const _connectionErrors = {
  'SocketException',
  'ClientException',
  'HttpException',
  'HandshakeException',
  'TlsException',
};

/// Como [classifySyncError], para os erros do Storage, que vêm com o status
/// HTTP em texto.
SyncException classifyStorageError(Object error) {
  if (error is TimeoutException) {
    return SyncTimeoutException(error.message ?? 'tempo esgotado');
  }
  if (error is SocketException || error is HttpException) {
    return SyncNetworkException(error.toString());
  }
  if (error is! StorageException) return classifySyncError(error);

  final code = error.statusCode;
  final status = int.tryParse(code ?? '');
  if (status == null) {
    // Sem resposta HTTP, o storage_client põe o nome da exceção no
    // statusCode. Só os de conexão são passageiros; o resto (TypeError,
    // FormatException...) é defeito e não melhora repetindo sem fim.
    if (code == 'TimeoutException') {
      return SyncTimeoutException(error.message);
    }
    return _connectionErrors.contains(code)
        ? SyncNetworkException(error.message)
        : SyncServerException(error.message, code: code);
  }
  if (status == 408) return SyncTimeoutException(error.message);
  final transient = status == 401 || status == 429 || status >= 500;
  return transient
      ? SyncNetworkException(error.message)
      : SyncServerException(error.message, code: code);
}
