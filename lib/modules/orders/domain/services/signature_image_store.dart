import 'dart:typed_data';

/// Onde o PNG da assinatura fica no aparelho até subir para o Storage e para
/// o comprovante (B41) usar. A implementação real usa a pasta de documentos
/// do app; os testes usam uma em memória.
abstract class SignatureImageStore {
  /// Grava [png] como a assinatura de [orderId], substituindo a anterior, e
  /// devolve o caminho do arquivo.
  Future<String> save(String orderId, Uint8List png);
}
