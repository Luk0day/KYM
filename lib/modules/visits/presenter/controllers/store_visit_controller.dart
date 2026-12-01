import 'package:flutter/foundation.dart';

import '../../../auth/domain/entities/user_role.dart';
import '../../../stores/domain/entities/store.dart';
import '../../domain/entities/visit.dart';
import '../../domain/entities/visit_action.dart';
import '../../domain/usecases/visit_usecases.dart';

/// Por onde a tela foi aberta.
enum StoreVisitEntry {
  /// Leitura do QR da loja: a prova de presença, única que permite check-in.
  qrCode,

  /// Botão de check-out: nunca faz check-in.
  checkOut,
}

enum StoreVisitStatus {
  loading,

  /// Gravando o check-in ou o check-out.
  saving,

  /// Check-in feito ([visit] aberta).
  checkedIn,

  /// Visita aberta nesta loja: pergunta se encerra.
  confirmCheckOut,

  /// Check-out feito ([visit] fechada).
  checkedOut,

  /// Visita aberta em outra loja: pergunta se encerra e faz o check-in aqui.
  confirmSwitch,

  /// Check-out pedido sem visita aberta nesta loja.
  noOpenVisit,

  notFound,
  error,
}

/// Pela leitura do QR da loja, faz o check-in na hora ou pergunta antes de
/// encerrar uma visita. Pelo botão de check-out, só encerra.
class StoreVisitController extends ChangeNotifier {
  StoreVisitController(
    this._resolve,
    this._checkIn,
    this._checkOut, {
    required this.technicianId,
    required this.role,
    required this._entry,
  });

  final ResolveStoreVisit _resolve;
  final CheckIn _checkIn;
  final CheckOut _checkOut;
  final String technicianId;
  final UserRole role;

  /// Deixa de ser [StoreVisitEntry.qrCode] quando a leitura vira check-out:
  /// tentar de novo depois disso não pode fazer check-in.
  StoreVisitEntry _entry;

  StoreVisitStatus _status = StoreVisitStatus.loading;
  String? _storeId;
  Store? _store;
  Visit? _visit;
  VisitAction? _action;
  bool _disposed = false;

  StoreVisitStatus get status => _status;
  Store? get store => _store;

  /// Visita gravada (check-in ou check-out) ou a aberta em questão.
  Visit? get visit => _visit;

  /// Nome da loja da visita aberta, quando [status] é `confirmSwitch`.
  String? get openStoreName => switch (_action) {
    VisitSwitchStore(:final openStoreName) => openStoreName,
    _ => null,
  };

  Future<void> start(String storeId) async {
    _storeId = storeId;
    // Na primeira chamada já está carregando: notificar aqui cairia no meio
    // do build da tela (initState).
    if (_status != StoreVisitStatus.loading) _set(StoreVisitStatus.loading);
    try {
      final action = await _resolve(
        storeId: storeId,
        technicianId: technicianId,
        role: role,
      );
      if (_disposed) return;
      _action = action;
      _store = action.store;
      switch (action) {
        case VisitCheckOut(:final visit):
          _entry = StoreVisitEntry.checkOut;
          _visit = visit;
          _set(StoreVisitStatus.confirmCheckOut);
        case VisitCheckIn() || VisitSwitchStore()
            when _entry == StoreVisitEntry.checkOut:
          _set(StoreVisitStatus.noOpenVisit);
        case VisitCheckIn():
          await _doCheckIn();
        case VisitSwitchStore(:final openVisit):
          _visit = openVisit;
          _set(StoreVisitStatus.confirmSwitch);
      }
    } on VisitFailure catch (failure) {
      _fail(failure);
    } catch (_) {
      _set(StoreVisitStatus.error);
    }
  }

  /// Encerra a visita desta loja.
  Future<void> confirmCheckOut() async {
    if (_status != StoreVisitStatus.confirmCheckOut) return;
    _set(StoreVisitStatus.saving);
    try {
      _visit = await _checkOut(
        storeId: _storeId!,
        technicianId: technicianId,
        role: role,
      );
      _set(StoreVisitStatus.checkedOut);
    } on VisitFailure catch (failure) {
      _fail(failure);
    } catch (_) {
      _set(StoreVisitStatus.error);
    }
  }

  /// Encerra a visita da outra loja e faz o check-in nesta.
  Future<void> confirmSwitch() async {
    if (_status != StoreVisitStatus.confirmSwitch) return;
    try {
      await _doCheckIn();
    } catch (_) {
      _set(StoreVisitStatus.error);
    }
  }

  void retry() {
    final id = _storeId;
    if (id != null) start(id);
  }

  Future<void> _doCheckIn() async {
    _set(StoreVisitStatus.saving);
    try {
      _visit = await _checkIn(
        storeId: _storeId!,
        technicianId: technicianId,
        role: role,
      );
      _set(StoreVisitStatus.checkedIn);
    } catch (_) {
      _set(StoreVisitStatus.error);
    }
  }

  void _fail(VisitFailure failure) => _set(switch (failure.type) {
    VisitFailureType.storeNotFound => StoreVisitStatus.notFound,
    VisitFailureType.noOpenVisit => StoreVisitStatus.noOpenVisit,
    VisitFailureType.notAllowed => StoreVisitStatus.error,
  });

  void _set(StoreVisitStatus status) {
    _status = status;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
