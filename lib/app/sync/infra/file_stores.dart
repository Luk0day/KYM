import 'dart:typed_data';

/// Arquivos no servidor (bucket privado `order-files` do Supabase Storage).
/// A implementação real fica em external; os testes usam um fake.
abstract class RemoteFileStorage {
  /// Envia [bytes] para [path], substituindo o que houver lá (reenviar o
  /// mesmo arquivo não duplica). Lança `SyncNetworkException` em falha
  /// passageira e `SyncServerException` quando o servidor recusa.
  Future<void> upload(
    String path,
    Uint8List bytes, {
    required String contentType,
  });
}

/// Arquivos no aparelho (fotos e assinaturas tiradas offline).
abstract class LocalFileStore {
  /// Conteúdo do arquivo, ou nulo se ele não existe mais.
  Future<Uint8List?> read(String path);

  /// Apaga o arquivo. Não é erro se ele já não existe.
  Future<void> delete(String path);
}
