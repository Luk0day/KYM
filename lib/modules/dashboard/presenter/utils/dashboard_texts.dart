import '../../../agenda/presenter/utils/agenda_dates.dart';
import '../../../orders/domain/entities/order_situation.dart';
import '../../domain/entities/dashboard_summary.dart';
import '../../domain/entities/weekly_done.dart';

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

  /// Início da semana no eixo do gráfico: "28/09".
  static String weekLabel(DateTime weekStart) =>
      '${_twoDigits(weekStart.day)}/${_twoDigits(weekStart.month)}';

  static String preventives(int count) =>
      count == 1 ? '1 preventiva' : '$count preventivas';

  static String correctives(int count) =>
      count == 1 ? '1 corretiva' : '$count corretivas';

  /// O que o leitor de tela lê no lugar das barras: só as semanas com
  /// ordens concluídas, da mais antiga para a atual.
  static String weeklySemantics(List<WeeklyDone> weeks) {
    final parts = [
      for (final week in weeks)
        if (week.total > 0)
          'semana de ${weekLabel(week.weekStart)}: '
              '${preventives(week.preventive)} e '
              '${correctives(week.corrective)}',
    ];
    return 'Gráfico de concluídas por semana nas últimas ${weeks.length} '
        'semanas. ${parts.join('; ')}.';
  }

  static String _twoDigits(int value) => value.toString().padLeft(2, '0');
}
