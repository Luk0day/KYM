import 'package:flutter_test/flutter_test.dart';
import 'package:kym/modules/dashboard/domain/entities/dashboard_summary.dart';
import 'package:kym/modules/dashboard/domain/entities/weekly_done.dart';
import 'package:kym/modules/dashboard/presenter/utils/dashboard_texts.dart';

final _today = DateTime(2026, 11, 15, 10);

void main() {
  group('visitWhen', () {
    test('hoje com horário', () {
      expect(
        DashboardTexts.visitWhen(DateTime(2026, 11, 15, 14), _today),
        'Hoje, 14:00',
      );
    });

    test('amanhã com minutos de dois dígitos', () {
      expect(
        DashboardTexts.visitWhen(DateTime(2026, 11, 16, 9, 5), _today),
        'Amanhã, 09:05',
      );
    });

    test('na mesma semana usa o dia da semana', () {
      expect(
        DashboardTexts.visitWhen(DateTime(2026, 11, 19, 10, 30), _today),
        'Qui, 10:30',
      );
    });

    test('depois de uma semana usa dia e mês', () {
      expect(
        DashboardTexts.visitWhen(DateTime(2026, 11, 22, 10, 30), _today),
        '22 Nov, 10:30',
      );
    });

    test('agendada sem horário mostra só o dia', () {
      expect(
        DashboardTexts.visitWhen(DateTime(2026, 11, 16), _today),
        'Amanhã',
      );
    });

    test('horário em UTC é mostrado no fuso do aparelho', () {
      final utc = DateTime.utc(2026, 11, 15, 17);
      final local = utc.toLocal();
      final expected =
          '${local.hour.toString().padLeft(2, '0')}:'
          '${local.minute.toString().padLeft(2, '0')}';

      expect(DashboardTexts.visitWhen(utc, _today), endsWith(expected));
    });
  });

  test('rótulo da semana com dia e mês de dois dígitos', () {
    expect(DashboardTexts.weekLabel(DateTime(2026, 9, 28)), '28/09');
    expect(DashboardTexts.weekLabel(DateTime(2027, 1, 4)), '04/01');
  });

  test('preventivas e corretivas no singular e no plural', () {
    expect(DashboardTexts.preventives(1), '1 preventiva');
    expect(DashboardTexts.preventives(0), '0 preventivas');
    expect(DashboardTexts.correctives(1), '1 corretiva');
    expect(DashboardTexts.correctives(3), '3 corretivas');
  });

  test('leitor de tela lê só as semanas com ordens concluídas', () {
    final text = DashboardTexts.weeklySemantics([
      WeeklyDone(weekStart: DateTime(2026, 11, 2)),
      WeeklyDone(weekStart: DateTime(2026, 11, 9), preventive: 2),
      WeeklyDone(weekStart: DateTime(2026, 11, 16), corrective: 1),
    ]);

    expect(
      text,
      'Gráfico de concluídas por semana nas últimas 3 semanas. '
      'semana de 09/11: 2 preventivas e 0 corretivas; '
      'semana de 16/11: 0 preventivas e 1 corretiva.',
    );
  });

  test('visitas de hoje no singular e no plural', () {
    expect(DashboardTexts.visitsToday(0), '0 visitas hoje');
    expect(DashboardTexts.visitsToday(1), '1 visita hoje');
    expect(DashboardTexts.visitsToday(3), '3 visitas hoje');
  });

  test('leitor de tela lê o número, a situação e a ação', () {
    expect(
      DashboardTexts.counterSemantics(DashboardCounter.pendentes, 8),
      '8 pendentes. Abrir na agenda',
    );
    expect(
      DashboardTexts.counterSemantics(DashboardCounter.concluidas, 14),
      '14 concluídas no mês. Abrir na agenda',
    );
  });

  test('leitor de tela usa o singular para uma ordem', () {
    expect(
      DashboardTexts.counterSemantics(DashboardCounter.pendentes, 1),
      '1 pendente. Abrir na agenda',
    );
    expect(
      DashboardTexts.counterSemantics(DashboardCounter.atrasadas, 1),
      '1 atrasada. Abrir na agenda',
    );
    expect(
      DashboardTexts.counterSemantics(DashboardCounter.concluidas, 1),
      '1 concluída no mês. Abrir na agenda',
    );
  });
}
