import 'dart:async';

import 'package:kym/modules/stores/domain/entities/store.dart';
import 'package:kym/modules/visits/domain/entities/visit.dart';
import 'package:kym/modules/visits/domain/repositories/visit_repository.dart';
import 'package:kym/modules/visits/domain/services/visit_clock.dart';

/// Repositório em memória, com no máximo uma visita aberta por técnico.
class FakeVisitRepository implements VisitRepository {
  final visits = <Visit>[];
  final _changes = StreamController<void>.broadcast();
  var _next = 0;

  /// Quando definido, gravar falha com ele.
  Object? writeError;

  @override
  Future<Visit?> findOpen(String technicianId) async => _openOf(technicianId);

  Visit? _openOf(String technicianId) => visits
      .where((v) => v.technicianId == technicianId && v.isOpen)
      .lastOrNull;

  /// Sem async*: cancelar um async* parado em `await for` travaria o teste.
  @override
  Stream<Visit?> watchOpen(String technicianId) {
    late StreamController<Visit?> controller;
    StreamSubscription<void>? sub;
    controller = StreamController<Visit?>(
      onListen: () {
        controller.add(_openOf(technicianId));
        sub = _changes.stream.listen(
          (_) => controller.add(_openOf(technicianId)),
        );
      },
      onCancel: () => sub?.cancel(),
    );
    return controller.stream;
  }

  @override
  Future<Visit> checkIn({
    required String storeId,
    required String technicianId,
    required DateTime at,
  }) async {
    if (writeError != null) throw writeError!;
    final open = _openOf(technicianId);
    if (open != null && open.storeId == storeId) return open;
    if (open != null) await checkOut(open, at);
    final visit = Visit(
      id: 'v${++_next}',
      storeId: storeId,
      technicianId: technicianId,
      checkedInAt: at,
    );
    visits.add(visit);
    _changes.add(null);
    return visit;
  }

  @override
  Future<Visit> checkOut(Visit visit, DateTime at) async {
    if (writeError != null) throw writeError!;
    final closed = Visit(
      id: visit.id,
      storeId: visit.storeId,
      technicianId: visit.technicianId,
      checkedInAt: visit.checkedInAt,
      checkedOutAt: at,
    );
    visits[visits.indexWhere((v) => v.id == visit.id)] = closed;
    _changes.add(null);
    return closed;
  }

  Future<void> close() => _changes.close();
}

class FixedVisitClock extends VisitClock {
  FixedVisitClock(this.value);

  DateTime value;

  @override
  DateTime now() => value;
}

Store visitStore(String id, String name) => Store(
  id: id,
  name: name,
  qrToken: '00000000-0000-4000-8000-00000000000$id',
  active: true,
  createdAt: DateTime(2026),
);
