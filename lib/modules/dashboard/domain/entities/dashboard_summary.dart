import '../../../orders/domain/entities/agenda_item.dart';

enum DashboardCounter { pendentes, atrasadas, concluidas }

class DashboardSummary {
  const DashboardSummary({
    required this.pending,
    required this.overdue,
    required this.doneThisMonth,
    required this.visitsToday,
    required this.upcoming,
    this.lastPendingDay,
  });

  static const DashboardSummary empty = DashboardSummary(
    pending: 0,
    overdue: 0,
    doneThisMonth: 0,
    visitsToday: 0,
    upcoming: [],
  );

  final int pending;
  final int overdue;
  final int doneThisMonth;
  final int visitsToday;
  final List<AgendaItem> upcoming;

  /// Último dia com ordem pendente agendada. O cartão Pendentes abre a agenda
  /// de hoje até esse dia, para mostrar o mesmo número de ordens.
  final DateTime? lastPendingDay;

  int count(DashboardCounter counter) => switch (counter) {
    DashboardCounter.pendentes => pending,
    DashboardCounter.atrasadas => overdue,
    DashboardCounter.concluidas => doneThisMonth,
  };
}
