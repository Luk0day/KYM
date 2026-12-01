import 'dart:typed_data';

/// Onde o PNG da assinatura fica no aparelho até subir para o Storage e para
/// o comprovante (B41) usar. A implementação real usa a pasta de documentos
/// do app; os testes usam uma em memória.
abstract class SignatureImageStore {
  /// Grava [png] como uma assinatura de [orderId] num arquivo novo e devolve
  /// o caminho. Nunca sobrescreve uma assinatura anterior: quem grava decide
  /// quando apagar a antiga (veja [delete]).
  Future<String> save(String orderId, Uint8List png);

  /// Apaga o arquivo. Não é erro se ele já não existe.
  Future<void> delete(String path);
}
