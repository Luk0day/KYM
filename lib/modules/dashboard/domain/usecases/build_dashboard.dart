import '../../../agenda/domain/entities/agenda_filter.dart';
import '../../../agenda/domain/usecases/build_agenda.dart';
import '../../../orders/domain/entities/agenda_item.dart';
import '../../../orders/domain/entities/order_situation.dart';
import '../entities/dashboard_summary.dart';

class BuildDashboard {
  BuildDashboard(this._agenda);

  static const int upcomingLimit = 5;

  final BuildAgenda _agenda;

  /// Conta as ordens com a mesma regra da agenda ([situationOn] e
  /// [agendaDate]). Pendentes inclui as sem data; concluídas conta só o mês de
  /// [today]; as próximas visitas são as pendentes agendadas, da mais cedo
  /// para a mais tarde. Quem vê quais ordens é decidido pelo [WatchAgenda].
  DashboardSummary call({
    required List<AgendaItem> items,
    required DateTime today,
  }) {
    final day = dateOnly(today);
    var pending = 0;
    var overdue = 0;
    var done = 0;
    DateTime? lastPendingDay;
    final upcoming = <AgendaItem>[];

    for (final item in items) {
      final date = item.order.agendaDate;
      switch (item.order.situationOn(today)) {
        case OrderSituation.cancelada:
          continue;
        case OrderSituation.atrasada:
          overdue++;
        case OrderSituation.pendente:
          pending++;
          if (date == null) continue;
          upcoming.add(item);
          final pendingDay = dateOnly(date);
          if (lastPendingDay == null || pendingDay.isAfter(lastPendingDay)) {
            lastPendingDay = pendingDay;
          }
        case OrderSituation.concluida:
          if (date != null && _sameMonth(dateOnly(date), day)) done++;
      }
    }

    upcoming.sort(_byDateThenName);

    return DashboardSummary(
      pending: pending,
      overdue: overdue,
      doneThisMonth: done,
      visitsToday: _agenda.summary(items: items, today: today).scheduledToday,
      upcoming: upcoming.take(upcomingLimit).toList(),
      lastPendingDay: lastPendingDay,
    );
  }

  /// Filtro da agenda que mostra as mesmas ordens contadas em [counter].
  AgendaFilter agendaFilter(
    DashboardCounter counter, {
    required DashboardSummary summary,
    required DateTime today,
  }) {
    final day = dateOnly(today);
    return switch (counter) {
      DashboardCounter.pendentes => AgendaFilter(
        situation: AgendaSituationFilter.pendentes,
        period: AgendaPeriod.personalizado,
        start: day,
        customEnd: summary.lastPendingDay ?? day,
      ),
      DashboardCounter.atrasadas => AgendaFilter(
        situation: AgendaSituationFilter.atrasadas,
        start: day,
      ),
      DashboardCounter.concluidas => AgendaFilter(
        situation: AgendaSituationFilter.concluidas,
        period: AgendaPeriod.personalizado,
        start: DateTime(day.year, day.month),
        customEnd: DateTime(day.year, day.month + 1, 0),
      ),
    };
  }

  static bool _sameMonth(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month;

  static int _byDateThenName(AgendaItem a, AgendaItem b) {
    final byDate = a.order.agendaDate!.compareTo(b.order.agendaDate!);
    return byDate != 0 ? byDate : a.equipmentName.compareTo(b.equipmentName);
  }
}
