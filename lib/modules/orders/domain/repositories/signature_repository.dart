import 'dart:typed_data';

import '../entities/order_signature.dart';

/// Assinatura da ordem (B39), sempre no banco local. A linha vai pela outbox
/// e o PNG sobe depois dela.
abstract class SignatureRepository {
  Stream<OrderSignature?> watch(String orderId);

  Future<OrderSignature?> find(String orderId);

  /// Grava o PNG e a linha, e enfileira o envio. Refazer antes do envio
  /// substitui a anterior, na fila também.
  Future<void> save(
    String orderId, {
    required String signerName,
    required Uint8List png,
    required DateTime signedAt,
    required String actorId,
  });
}
