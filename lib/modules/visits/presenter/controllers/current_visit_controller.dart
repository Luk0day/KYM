import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../domain/entities/visit.dart';
import '../../domain/usecases/visit_usecases.dart';

/// Visita aberta do técnico logado, para o selo e o botão dos detalhes da loja.
class CurrentVisitController extends ChangeNotifier {
  CurrentVisitController(this._watch, {required String? technicianId}) {
    if (technicianId == null) return;
    _subscription = _watch(technicianId).listen((visit) {
      _visit = visit;
      if (!_disposed) notifyListeners();
    }, onError: (Object _) {});
  }

  final WatchCurrentVisit _watch;
  StreamSubscription<Visit?>? _subscription;
  Visit? _visit;
  bool _disposed = false;

  Visit? get visit => _visit;

  /// Visita aberta nesta loja, ou nulo.
  Visit? openAt(String storeId) {
    final visit = _visit;
    return visit != null && visit.isOpen && visit.storeId == storeId
        ? visit
        : null;
  }

  @override
  void dispose() {
    _disposed = true;
    _subscription?.cancel();
    super.dispose();
  }
}
