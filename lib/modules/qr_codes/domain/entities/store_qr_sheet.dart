import 'qr_label.dart';

/// QR da loja e dos equipamentos dela, na ordem por nome.
class StoreQrSheet {
  const StoreQrSheet({
    required this.storeId,
    required this.store,
    required this.equipment,
    required this.storeActive,
  });

  final String storeId;
  final QrLabel store;
  final List<QrLabel> equipment;
  final bool storeActive;
}
