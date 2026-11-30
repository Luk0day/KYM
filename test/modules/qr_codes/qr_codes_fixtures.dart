import 'package:kym/modules/equipment/domain/entities/equipment.dart';
import 'package:kym/modules/equipment/domain/entities/equipment_status.dart';
import 'package:kym/modules/qr_codes/domain/entities/qr_label.dart';
import 'package:kym/modules/qr_codes/domain/entities/store_qr_sheet.dart';
import 'package:kym/modules/stores/domain/entities/store.dart';

final created = DateTime(2026);

Store store({
  String id = 's1',
  String name = 'Loja Centro',
  String? code = 'LJ-001',
  String? city = 'Recife',
  String token = '00000000-0000-4000-8000-0000000001a1',
  bool active = true,
}) => Store(
  id: id,
  name: name,
  code: code,
  city: city,
  qrToken: token,
  active: active,
  createdAt: created,
);

Equipment equipment({
  String id = 'e1',
  String storeId = 's1',
  String name = 'Freezer 03',
  String? serial = 'SN-123',
  String token = '00000000-0000-4000-8000-0000000001e1',
}) => Equipment(
  id: id,
  storeId: storeId,
  name: name,
  serialNumber: serial,
  qrToken: token,
  status: EquipmentStatus.operando,
  createdAt: created,
);

StoreQrSheet sheet({int equipmentCount = 0, bool active = true}) =>
    StoreQrSheet(
      storeId: 's1',
      store: QrLabel.store(store(active: active)),
      storeActive: active,
      equipment: [
        for (var i = 1; i <= equipmentCount; i++)
          QrLabel.equipment(
            equipment(
              id: 'e$i',
              name: 'Equipamento $i',
              token: '00000000-0000-4000-8000-00000000${(0xe00 + i).toRadixString(16).padLeft(4, '0')}',
            ),
          ),
      ],
    );
