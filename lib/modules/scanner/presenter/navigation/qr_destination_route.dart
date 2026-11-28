import '../../../home/home_routes.dart';
import '../../domain/entities/qr_resolution.dart';

String qrDestinationRoute(QrDestination destination) => switch (destination) {
  EquipmentDetailDestination(:final equipmentId) => HomeRoutes.equipamento(
    equipmentId,
  ),
  StoreDetailDestination(:final storeId) => HomeRoutes.loja(storeId),
  // TODO(B33): abrir o check-in ou check-out; até lá, os detalhes da loja.
  StoreVisitDestination(:final storeId) => HomeRoutes.loja(storeId),
};
