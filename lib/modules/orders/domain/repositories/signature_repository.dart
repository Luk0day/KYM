import 'dart:typed_data';

import '../entities/order_signature.dart';

/// Assinatura da ordem (B39), sempre no banco local. A linha vai pela outbox
/// e o PNG sobe depois dela.
abstract class SignatureRepository {
  Stream<OrderSignature?> watch(String orderId);

  Future<OrderSignature?> find(String orderId);

  /// Grava o PNG e a linha, e enfileira o envio. Refazer antes do envio
  /// substitui a anterior, na fila também. Lança `SignatureException` com
  /// `alreadySent` se ela já chegou ao servidor, ou `sending` se está sendo
  /// enviada agora.
  Future<void> save(
    String orderId, {
    required String signerName,
    required Uint8List png,
    required DateTime signedAt,
    required String actorId,
  });

  /// Troca só o desenho de uma assinatura cuja linha subiu, mas o PNG não
  /// (`OrderSignature.needsRedraw`). O nome, a data e a linha do servidor
  /// ficam; o PNG novo volta à fila de arquivos. Lança `SignatureException`
  /// com `alreadySent` se o desenho não precisa ser refeito.
  Future<void> redraw(String orderId, {required Uint8List png});

  /// Descarta a assinatura que ainda não subiu (linha, fila e PNG), para o
  /// registro voltar a ser editado. Lança `SignatureException` com
  /// `alreadySent` ou `sending`, como [save]. Sem assinatura, não faz nada.
  Future<void> discard(String orderId);
}
