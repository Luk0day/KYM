import '../../../../shared/domain/qr_payload.dart';
import '../../../auth/domain/entities/user_role.dart';
import '../../../auth/domain/entities/user_role_permissions.dart';
import '../../../equipment/domain/repositories/equipment_repository.dart';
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
        final found = await _find(payload, role);
        if (found != null) return QrResolved(found);
        if (!await _trySync()) return const QrRejected(QrRejection.notSynced);
        final afterSync = await _find(payload, role);
        return afterSync == null
            ? const QrRejected(QrRejection.notFound)
            : QrResolved(afterSync);
    }
  }

  Future<QrDestination?> _find(QrPayload payload, UserRole role) async {
    switch (payload.type) {
      case QrTargetType.equipment:
        final equipment = await _equipment.findByQrToken(payload.token);
        return equipment == null
            ? null
            : EquipmentDetailDestination(equipment.id);
      case QrTargetType.store:
        final store = await _stores.findByQrToken(payload.token);
        // Como na lista de lojas, só o gestor enxerga loja desativada.
        if (store == null || (!store.active && !role.canViewInactiveStores)) {
          return null;
        }
        return role.canCheckIn
            ? StoreVisitDestination(store.id)
            : StoreDetailDestination(store.id);
    }
  }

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
