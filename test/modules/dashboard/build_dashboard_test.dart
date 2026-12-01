import 'package:flutter_test/flutter_test.dart';
import 'package:kym/modules/agenda/domain/entities/agenda_filter.dart';
import 'package:kym/modules/agenda/domain/usecases/build_agenda.dart';
import 'package:kym/modules/dashboard/domain/entities/dashboard_summary.dart';
import 'package:kym/modules/dashboard/domain/usecases/build_dashboard.dart';
import 'package:kym/modules/orders/domain/entities/agenda_item.dart';
import 'package:kym/modules/orders/domain/entities/maintenance_order.dart';

final _today = DateTime(2026, 11, 15, 10);

AgendaItem _item(
  String name, {
  DateTime? date,
  OrderStatus status = OrderStatus.agendada,
  DateTime? completedAt,
}) => AgendaItem(
  equipmentName: name,
  storeName: 'Loja Centro',
  order: MaintenanceOrder(
    id: name,
    equipmentId: 'eq-$name',
    storeId: 'loja',
    type: OrderType.preventiva,
    status: status,
    scheduledFor: date,
    completedAt: completedAt,
    createdAt: DateTime(2026, 10, 1),
    updatedAt: DateTime(2026, 10, 1),
  ),
);

DateTime _day(int offset, [int hour = 9]) =>
    DateTime(2026, 11, 15 + offset, hour);

void main() {
  final build = BuildDashboard(BuildAgenda());

  final items = [
    _item('Ar-condicionado', date: _day(0, 14)),
    _item('Freezer', date: _day(0, 16)),
    _item('Câmara fria', date: _day(1)),
    _item('Iluminação', date: _day(3)),
    _item('Balança', date: _day(20)),
    _item('Forno', date: _day(40)),
    _item('Chamado sem data', status: OrderStatus.aberta),
    _item('Esteira', date: _day(-1)),
    _item('Exaustor', date: _day(-10), status: OrderStatus.emAndamento),
    _item('Gerador', date: _day(-5), status: OrderStatus.concluida),
    _item('Elevador', date: _day(0, 8), status: OrderStatus.concluida),
    _item(
      'Bomba',
      status: OrderStatus.concluida,
      completedAt: DateTime(2026, 11, 2),
    ),
    _item(
      'Mês passado',
      date: DateTime(2026, 10, 30),
      status: OrderStatus.concluida,
    ),
    _item('Cancelada', date: _day(0), status: OrderStatus.cancelada),
    _item('Cancelada antiga', date: _day(-3), status: OrderStatus.cancelada),
  ];

  group('contadores', () {
    final summary = build(items: items, today: _today);

    test('pendentes contam as de hoje em diante e as sem data', () {
      expect(summary.pending, 7);
    });

    test('atrasadas contam as pendentes de antes de hoje', () {
      expect(summary.overdue, 2);
    });

    test('concluídas contam só o mês atual', () {
      expect(summary.doneThisMonth, 3);
    });

    test('visitas de hoje seguem o resumo da agenda', () {
      expect(summary.visitsToday, 3);
    });

    test('canceladas não entram em nenhum contador', () {
      final onlyCancelled = build(
        items: [
          _item('Cancelada', date: _day(0), status: OrderStatus.cancelada),
        ],
        today: _today,
      );

      expect(onlyCancelled.pending, 0);
      expect(onlyCancelled.overdue, 0);
      expect(onlyCancelled.doneThisMonth, 0);
      expect(onlyCancelled.visitsToday, 0);
    });

    test('count devolve o número de cada cartão', () {
      expect(summary.count(DashboardCounter.pendentes), summary.pending);
      expect(summary.count(DashboardCounter.atrasadas), summary.overdue);
      expect(summary.count(DashboardCounter.concluidas), summary.doneThisMonth);
    });

    test('sem ordens fica tudo zerado', () {
      final empty = build(items: const [], today: _today);

      expect(empty.pending, 0);
      expect(empty.upcoming, isEmpty);
      expect(empty.lastPendingDay, isNull);
    });
  });

  group('próximas visitas', () {
    test('são as 5 pendentes agendadas mais próximas, em ordem de horário', () {
      final summary = build(items: items, today: _today);

      expect(summary.upcoming.map((i) => i.equipmentName), [
        'Ar-condicionado',
        'Freezer',
        'Câmara fria',
        'Iluminação',
        'Balança',
      ]);
    });

    test('no mesmo horário, ordena pelo nome do equipamento', () {
      final summary = build(
        items: [
          _item('Freezer', date: _day(1)),
          _item('Câmara fria', date: _day(1)),
        ],
        today: _today,
      );

      expect(summary.upcoming.map((i) => i.equipmentName), [
        'Câmara fria',
        'Freezer',
      ]);
    });

    test('deixam de fora atrasadas, sem data e concluídas', () {
      final summary = build(items: items, today: _today);
      final names = summary.upcoming.map((i) => i.equipmentName);

      expect(names, isNot(contains('Esteira')));
      expect(names, isNot(contains('Chamado sem data')));
      expect(names, isNot(contains('Elevador')));
    });
  });

  group('filtro da agenda de cada cartão', () {
    final agenda = BuildAgenda();
    final summary = build(items: items, today: _today);

    int countInAgenda(DashboardCounter counter) {
      final filter = build.agendaFilter(
        counter,
        summary: summary,
        today: _today,
      );
      final sections = agenda(items: items, filter: filter, today: _today);
      return sections.fold(0, (total, s) => total + s.items.length);
    }

    for (final counter in DashboardCounter.values) {
      test('${counter.name} abre a agenda com o mesmo número', () {
        expect(countInAgenda(counter), summary.count(counter));
      });
    }

    test('pendentes vai de hoje até o último dia com pendente', () {
      final filter = build.agendaFilter(
        DashboardCounter.pendentes,
        summary: summary,
        today: _today,
      );

      expect(filter.situation, AgendaSituationFilter.pendentes);
      expect(filter.period, AgendaPeriod.personalizado);
      expect(filter.start, DateTime(2026, 11, 15));
      expect(filter.end, DateTime(2026, 12, 25));
    });

    test('pendentes sem nenhuma data agendada abre só hoje', () {
      final filter = build.agendaFilter(
        DashboardCounter.pendentes,
        summary: DashboardSummary.empty,
        today: _today,
      );

      expect(filter.end, DateTime(2026, 11, 15));
    });

    test('concluídas cobre o mês inteiro', () {
      final filter = build.agendaFilter(
        DashboardCounter.concluidas,
        summary: summary,
        today: _today,
      );

      expect(filter.situation, AgendaSituationFilter.concluidas);
      expect(filter.start, DateTime(2026, 11, 1));
      expect(filter.end, DateTime(2026, 11, 30));
    });

    test('concluídas em dezembro termina no dia 31', () {
      final filter = build.agendaFilter(
        DashboardCounter.concluidas,
        summary: summary,
        today: DateTime(2026, 12, 3),
      );

      expect(filter.start, DateTime(2026, 12, 1));
      expect(filter.end, DateTime(2026, 12, 31));
    });

    test('atrasadas usa o filtro de situação', () {
      final filter = build.agendaFilter(
        DashboardCounter.atrasadas,
        summary: summary,
        today: _today,
      );

      expect(filter.situation, AgendaSituationFilter.atrasadas);
    });
  });
}
