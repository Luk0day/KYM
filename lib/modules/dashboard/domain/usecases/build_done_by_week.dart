import '../../../orders/domain/entities/agenda_item.dart';
import '../../../orders/domain/entities/maintenance_order.dart';
import '../../../orders/domain/entities/order_situation.dart';
import '../entities/weekly_done.dart';

class BuildDoneByWeek {
  static const int weeks = 8;

  /// Concluídas por semana nas [weeks] semanas até a de [today], da mais
  /// antiga para a atual, sempre com [weeks] itens (zerados quando não há
  /// ordens). A semana de cada ordem vem da [agendaDate], a mesma data que
  /// conta as concluídas no mês do painel.
  List<WeeklyDone> call({
    required List<AgendaItem> items,
    required DateTime today,
  }) {
    final day = dateOnly(today);
    final first = DateTime(
      day.year,
      day.month,
      day.day - (day.weekday - 1) - 7 * (weeks - 1),
    );
    final preventive = List.filled(weeks, 0);
    final corrective = List.filled(weeks, 0);

    for (final item in items) {
      final order = item.order;
      final date = order.agendaDate;
      if (date == null || order.status != OrderStatus.concluida) continue;
      final days = _daysBetween(first, dateOnly(date));
      if (days < 0 || days >= 7 * weeks) continue;
      final week = days ~/ 7;
      switch (order.type) {
        case OrderType.preventiva:
          preventive[week]++;
        case OrderType.corretiva:
          corrective[week]++;
      }
    }

    return [
      for (var i = 0; i < weeks; i++)
        WeeklyDone(
          weekStart: DateTime(first.year, first.month, first.day + 7 * i),
          preventive: preventive[i],
          corrective: corrective[i],
        ),
    ];
  }

  /// Em UTC para que o horário de verão não encurte um dia.
  static int _daysBetween(DateTime from, DateTime to) => DateTime.utc(
    to.year,
    to.month,
    to.day,
  ).difference(DateTime.utc(from.year, from.month, from.day)).inDays;
}
