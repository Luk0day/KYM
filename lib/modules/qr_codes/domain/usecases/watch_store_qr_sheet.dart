import '../../../../shared/domain/combine_latest.dart';
import '../../../equipment/domain/repositories/equipment_repository.dart';
import '../../../stores/domain/repositories/store_repository.dart';
import '../entities/qr_label.dart';
import '../entities/store_qr_sheet.dart';

/// QR Codes de uma loja e dos equipamentos dela, lidos do banco local.
/// Emite `null` se a loja não existe.
class WatchStoreQrSheet {
  WatchStoreQrSheet(this._stores, this._equipment);

  final StoreRepository _stores;
  final EquipmentRepository _equipment;

  Stream<StoreQrSheet?> call(String storeId) => combineLatest2(
    _stores.watchById(storeId),
    _equipment.watchByStore(storeId),
    (store, equipment) => store == null
        ? null
        : StoreQrSheet(
            storeId: store.id,
            store: QrLabel.store(store),
            storeActive: store.active,
            equipment: [for (final item in equipment) QrLabel.equipment(item)],
          ),
  );
}
