import '../entities/order_photo.dart';

/// Fotos da ordem no banco local. O envio ao Storage e a linha no Supabase
/// ficam com a B23, que lê as fotos com `uploadStatus = pending`.
abstract interface class OrderPhotoRepository {
  /// Fotos da ordem, da mais antiga para a mais nova.
  Stream<List<OrderPhoto>> watchByOrder(String orderId);

  Future<int> countByOrder(String orderId);

  Future<OrderPhoto?> findById(String id);

  Future<void> add(OrderPhoto photo, {required String createdBy});

  Future<void> remove(String id);
}
