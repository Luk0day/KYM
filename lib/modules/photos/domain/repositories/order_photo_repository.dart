import '../entities/order_photo.dart';

/// Fotos da ordem no banco local. O registro vai ao Supabase pela outbox; o
/// arquivo vai depois ao Storage (B23), que exige o registro lá.
abstract interface class OrderPhotoRepository {
  /// Fotos da ordem, da mais antiga para a mais nova.
  Stream<List<OrderPhoto>> watchByOrder(String orderId);

  Future<int> countByOrder(String orderId);

  Future<OrderPhoto?> findById(String id);

  /// Grava a foto e a enfileira para envio, numa transação só.
  Future<void> add(OrderPhoto photo, {required String createdBy});

  /// Exclui a foto e a tira da fila. Devolve `false`, sem excluir, se ela já
  /// está no servidor ou está sendo enviada agora.
  Future<bool> remove(String id);
}
