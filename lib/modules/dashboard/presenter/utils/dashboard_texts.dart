import '../../../agenda/presenter/utils/agenda_dates.dart';
import '../../../orders/domain/entities/order_situation.dart';
import '../../domain/entities/dashboard_summary.dart';

abstract final class DashboardTexts {
  static String visitsToday(int count) =>
      count == 1 ? '1 visita hoje' : '$count visitas hoje';

  static String counterLabel(DashboardCounter counter) => switch (counter) {
    DashboardCounter.pendentes => 'Pendentes',
    DashboardCounter.atrasadas => 'Atrasadas',
    DashboardCounter.concluidas => 'Concluídas',
  };

  static String counterSemantics(DashboardCounter counter, int count) {
    final plural = counterLabel(counter).toLowerCase();
    final label = count == 1 ? plural.substring(0, plural.length - 1) : plural;
    final period = counter == DashboardCounter.concluidas ? ' no mês' : '';
    return '$count $label$period. Abrir na agenda';
  }

  /// "Hoje, 14:00", "Amanhã, 09:00", "Qui, 10:30" na mesma semana e
  /// "19 Nov, 10:30" depois dela. Sem horário quando agendada para 00:00.
  static String visitWhen(DateTime date, DateTime today) {
    final local = date.toLocal();
    final diff = dateOnly(local).difference(dateOnly(today)).inDays;
    final day = switch (diff) {
      0 => 'Hoje',
      1 => 'Amanhã',
      < 7 => AgendaDates.weekdayShort(local),
      _ => AgendaDates.dayMonth(local),
    };
    if (local.hour == 0 && local.minute == 0) return day;
    return '$day, ${_twoDigits(local.hour)}:${_twoDigits(local.minute)}';
  }

  static String _twoDigits(int value) => value.toString().padLeft(2, '0');
}
