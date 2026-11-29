import 'dart:async';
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
  });

  final SupabaseClient _client;
  final String bucket;

  /// Sem resposta nesse tempo, conta como falha de rede (o arquivo é maior
  /// que uma linha, então a espera é maior que a do envio da fila).
  final Duration timeout;

  @override
  Future<void> upload(
    String path,
    Uint8List bytes, {
    required String contentType,
  }) async {
    try {
      await _client.storage
          .from(bucket)
          .uploadBinary(
            path,
            bytes,
            fileOptions: FileOptions(upsert: true, contentType: contentType),
          )
          .timeout(timeout);
    } catch (error) {
      throw classifyStorageError(error);
    }
  }
}

/// Como [classifySyncError], para os erros do Storage, que vêm com o status
/// HTTP em texto.
SyncException classifyStorageError(Object error) {
  if (error is! StorageException) return classifySyncError(error);
  // Sem resposta HTTP (sem rede, por exemplo), o storage_client põe o nome da
  // exceção no statusCode ("SocketException"), e o número não existe.
  final status = int.tryParse(error.statusCode ?? '');
  final transient = status == null ||
      status == 401 ||
      status == 408 ||
      status == 429 ||
      status >= 500;
  return transient
      ? SyncNetworkException(error.message)
      : SyncServerException(error.message, code: error.statusCode);
}
