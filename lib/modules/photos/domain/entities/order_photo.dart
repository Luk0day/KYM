/// Tipo da foto (enum `photo_kind` do Supabase).
enum ServicePhotoKind {
  /// Foto do chamado corretivo aberto pelo lojista (B34).
  chamado,
  antes,
  depois,
}

/// Foto ligada a uma ordem. O arquivo fica no aparelho até o envio (B23).
class OrderPhoto {
  const OrderPhoto({
    required this.id,
    required this.orderId,
    required this.storagePath,
    required this.kind,
    required this.takenAt,
    required this.uploaded,
    this.localPath,
  });

  final String id;
  final String orderId;

  /// Arquivo no aparelho; nulo depois de enviada e liberada.
  final String? localPath;

  /// Caminho final no Storage: `orders/<orderId>/<photoId>.jpg`.
  final String storagePath;
  final ServicePhotoKind kind;
  final DateTime takenAt;

  /// Já enviada ao Storage: não pode mais ser excluída pelo app.
  final bool uploaded;

  static String storagePathFor(String orderId, String photoId) =>
      'orders/$orderId/$photoId.jpg';
}
