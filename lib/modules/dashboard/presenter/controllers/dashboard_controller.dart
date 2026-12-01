import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../agenda/domain/entities/agenda_filter.dart';
import '../../../agenda/domain/usecases/watch_agenda.dart';
import '../../../auth/domain/entities/authenticated_user.dart';
import '../../../orders/domain/entities/agenda_item.dart';
import '../../domain/entities/dashboard_permissions.dart';
import '../../domain/entities/dashboard_summary.dart';
import '../../domain/entities/weekly_done.dart';
import '../../domain/usecases/build_dashboard.dart';
import '../../domain/usecases/build_done_by_week.dart';

enum DashboardStatus { loading, ready, error }

class DashboardController extends ChangeNotifier {
  DashboardController(
    this._watchAgenda,
    this._buildDashboard,
    this._buildDoneByWeek,
    this.user, {
    this._clock = DateTime.now,
  });

  final WatchAgenda _watchAgenda;
  final BuildDashboard _buildDashboard;
  final BuildDoneByWeek _buildDoneByWeek;
  final AuthenticatedUser user;
  final DateTime Function() _clock;

  StreamSubscription<List<AgendaItem>>? _subscription;
  List<AgendaItem> _items = const [];
  DashboardStatus _status = DashboardStatus.loading;
  bool _disposed = false;

  DashboardStatus get status => _status;
  DateTime get now => _clock();

  /// Recalculado a cada leitura com o relógio, para que uma ordem vire
  /// atrasada na virada do dia sem precisar de novos dados.
  DashboardSummary get summary =>
      _buildDashboard(items: _items, today: _clock());

  bool get showsCharts => user.role.seesDashboardCharts;

  List<WeeklyDone> get doneByWeek =>
      _buildDoneByWeek(items: _items, today: _clock());

  AgendaFilter agendaFilterFor(DashboardCounter counter) =>
      _buildDashboard.agendaFilter(counter, summary: summary, today: _clock());

  void start() {
    if (_status != DashboardStatus.loading) {
      _status = DashboardStatus.loading;
      _notify();
    }
    _listen();
  }

  /// Recarrega mantendo os números na tela; só mostra o carregando se ainda
  /// não havia dados.
  void refresh() {
    if (_status != DashboardStatus.ready) {
      start();
      return;
    }
    _listen();
  }

  void _listen() {
    _subscription?.cancel();
    _subscription = _watchAgenda(userId: user.id, role: user.role).listen(
      (items) {
        _items = items;
        _status = DashboardStatus.ready;
        _notify();
      },
      onError: (Object _) {
        _status = DashboardStatus.error;
        _notify();
      },
    );
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _subscription?.cancel();
    super.dispose();
  }
}
