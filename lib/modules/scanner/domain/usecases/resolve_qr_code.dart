import '../../../../shared/domain/qr_payload.dart';
import '../../../auth/domain/entities/user_role.dart';
import '../../../auth/domain/entities/user_role_permissions.dart';
import '../../../equipment/domain/repositories/equipment_repository.dart';
import '../../../stores/domain/entities/store.dart';
import '../../../stores/domain/repositories/store_repository.dart';
import '../../../stores/domain/services/store_sync_trigger.dart';
import '../entities/qr_resolution.dart';

/// Decide para onde o QR lido leva, conforme o perfil. A busca é no banco
/// local pelo `qr_token`, então funciona offline.
///
/// Um QR válido que não está no banco local pode ser falta de sincronização:
/// sincroniza uma vez e procura de novo antes de desistir.
class ResolveQrCode {
  ResolveQrCode(this._stores, this._equipment, this._sync);

  final StoreRepository _stores;
  final EquipmentRepository _equipment;
  final StoreSyncTrigger _sync;

  /// Erros do banco local são repassados ao chamador.
  Future<QrResolution> call(String code, UserRole role) async {
    switch (QrPayload.parse(code)) {
      case QrForeign():
        return const QrRejected(QrRejection.foreign);
      case QrMalformed():
        return const QrRejected(QrRejection.malformed);
      case QrUnsupportedVersion():
        return const QrRejected(QrRejection.unsupportedVersion);
      case QrValid(:final payload):
        if (payload.type == QrTargetType.store && !role.canScanStoreQr) {
          return const QrRejected(QrRejection.storeQrNotAllowed);
        }
        final found = await _find(payload, role);
        if (found != null) return found;
        if (!await _trySync()) return const QrRejected(QrRejection.notSynced);
        return await _find(payload, role) ??
            const QrRejected(QrRejection.notFound);
    }
  }

  /// `null` quando não está no banco local: só esse caso vale sincronizar.
  Future<QrResolution?> _find(QrPayload payload, UserRole role) async {
    switch (payload.type) {
      case QrTargetType.equipment:
        final equipment = await _equipment.findByQrToken(payload.token);
        if (equipment == null) return null;
        final store = await _stores.findById(equipment.storeId);
        if (store == null) return null;
        return _unlessInactive(
          store,
          role,
          EquipmentDetailDestination(equipment.id),
        );
      case QrTargetType.store:
        final store = await _stores.findByQrToken(payload.token);
        if (store == null) return null;
        return _unlessInactive(store, role, StoreVisitDestination(store.id));
    }
  }

  /// Como na lista de lojas, só o gestor enxerga loja desativada.
  QrResolution _unlessInactive(
    Store store,
    UserRole role,
    QrDestination destination,
  ) => store.active || role.canViewInactiveStores
      ? QrResolved(destination)
      : const QrRejected(QrRejection.inactiveStore);

  /// `false` quando não houve sincronização real (sem rede ou ainda sem
  /// serviço de sincronização).
  Future<bool> _trySync() async {
    try {
      return await _sync.sync();
    } on SyncFailure {
      return false;
    }
  }
}
