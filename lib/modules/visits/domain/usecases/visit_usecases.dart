import '../../../auth/domain/entities/user_role.dart';
import '../../../auth/domain/entities/user_role_permissions.dart';
import '../../../stores/domain/repositories/store_repository.dart';
import '../entities/visit.dart';
import '../entities/visit_action.dart';
import '../repositories/visit_repository.dart';
import '../services/visit_clock.dart';

enum VisitFailureType {
  /// Só o técnico faz check-in e check-out.
  notAllowed,

  /// A loja do QR não está no banco local.
  storeNotFound,

  /// Check-out sem visita aberta nessa loja.
  noOpenVisit,
}

class VisitFailure implements Exception {
  const VisitFailure(this.type);

  final VisitFailureType type;

  @override
  String toString() => 'VisitFailure: ${type.name}';
}

/// Decide, sem gravar nada, o que a leitura do QR da loja deve fazer.
class ResolveStoreVisit {
  ResolveStoreVisit(this._stores, this._visits);

  final StoreRepository _stores;
  final VisitRepository _visits;

  /// Lança [VisitFailure] se o perfil não faz check-in ou a loja não existe.
  Future<VisitAction> call({
    required String storeId,
    required String technicianId,
    required UserRole role,
  }) async {
    if (!role.canCheckIn) throw const VisitFailure(VisitFailureType.notAllowed);
    final store = await _stores.findById(storeId);
    if (store == null) {
      throw const VisitFailure(VisitFailureType.storeNotFound);
    }

    final open = await _visits.findOpen(technicianId);
    if (open == null) return VisitCheckIn(store);
    if (open.storeId == storeId) return VisitCheckOut(store, open);
    final openStore = await _stores.findById(open.storeId);
    return VisitSwitchStore(store, open, openStore?.name);
  }
}

/// Check-in na loja. O técnico tem no máximo uma visita aberta: uma visita
/// aberta em outra loja é encerrada antes, com o horário atual.
class CheckIn {
  CheckIn(this._visits, this._clock);

  final VisitRepository _visits;
  final VisitClock _clock;

  Future<Visit> call({
    required String storeId,
    required String technicianId,
    required UserRole role,
  }) async {
    if (!role.canCheckIn) throw const VisitFailure(VisitFailureType.notAllowed);
    final now = _clock.now();

    final open = await _visits.findOpen(technicianId);
    // Ler o QR de novo na mesma loja não abre uma visita duplicada.
    if (open != null && open.storeId == storeId) return open;
    if (open != null) await _visits.checkOut(open, now);

    return _visits.checkIn(storeId: storeId, technicianId: technicianId, at: now);
  }
}

/// Check-out: fecha a visita aberta do técnico nesta loja.
class CheckOut {
  CheckOut(this._visits, this._clock);

  final VisitRepository _visits;
  final VisitClock _clock;

  Future<Visit> call({
    required String storeId,
    required String technicianId,
    required UserRole role,
  }) async {
    if (!role.canCheckIn) throw const VisitFailure(VisitFailureType.notAllowed);
    final open = await _visits.findOpen(technicianId);
    if (open == null || open.storeId != storeId) {
      throw const VisitFailure(VisitFailureType.noOpenVisit);
    }
    return _visits.checkOut(open, _clock.now());
  }
}

/// Visita aberta do técnico, para o selo "Em atendimento".
class WatchCurrentVisit {
  WatchCurrentVisit(this._visits);

  final VisitRepository _visits;

  Stream<Visit?> call(String technicianId) => _visits.watchOpen(technicianId);
}
