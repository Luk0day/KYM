import '../../../home/home_routes.dart';
import '../../domain/entities/qr_resolution.dart';

String qrDestinationRoute(QrDestination destination) => switch (destination) {
  EquipmentDetailDestination(:final equipmentId) => HomeRoutes.equipamento(
    equipmentId,
  ),
  StoreVisitDestination(:final storeId) => HomeRoutes.visitaCheckIn(storeId),
};
