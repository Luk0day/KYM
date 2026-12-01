import 'package:flutter_test/flutter_test.dart';
import 'package:kym/modules/auth/domain/entities/user_role.dart';
import 'package:kym/modules/dashboard/domain/entities/dashboard_permissions.dart';
import 'package:kym/modules/dashboard/domain/entities/weekly_done.dart';
import 'package:kym/modules/dashboard/domain/usecases/build_done_by_week.dart';
import 'package:kym/modules/orders/domain/entities/agenda_item.dart';
import 'package:kym/modules/orders/domain/entities/maintenance_order.dart';

final _wednesday = DateTime(2026, 11, 18, 10);

AgendaItem _item(
  String name, {
  DateTime? date,
  DateTime? completedAt,
  OrderType type = OrderType.preventiva,
  OrderStatus status = OrderStatus.concluida,
}) => AgendaItem(
  equipmentName: name,
  storeName: 'Loja Centro',
  order: MaintenanceOrder(
    id: name,
    equipmentId: 'eq-$name',
    storeId: 'loja',
    type: type,
    status: status,
    scheduledFor: date,
    completedAt: completedAt,
    createdAt: DateTime(2026, 9, 1),
    updatedAt: DateTime(2026, 9, 1),
  ),
);

void main() {
  final build = BuildDoneByWeek();

  group('semanas', () {
    test('sempre 8, de segunda a domingo, da mais antiga para a atual', () {
      final weeks = build(items: const [], today: _wednesday);

      expect(weeks, hasLength(BuildDoneByWeek.weeks));
      expect(weeks.first.weekStart, DateTime(2026, 9, 28));
      expect(weeks.last.weekStart, DateTime(2026, 11, 16));
      expect(weeks.last.weekEnd, DateTime(2026, 11, 22));
      expect(weeks.every((w) => w.total == 0), isTrue);
    });

    test('no domingo a semana atual ainda é a que começou na segunda', () {
      final weeks = build(items: const [], today: DateTime(2026, 11, 22, 20));

      expect(weeks.last.weekStart, DateTime(2026, 11, 16));
    });

    test('atravessa a virada do ano', () {
      final weeks = build(items: const [], today: DateTime(2027, 1, 4, 8));

      expect(weeks.last.weekStart, DateTime(2027, 1, 4));
      expect(weeks[6].weekStart, DateTime(2026, 12, 28));
    });
  });

  group('contagem', () {
    final weeks = build(
      today: _wednesday,
      items: [
        _item('Segunda atual', date: DateTime(2026, 11, 16, 8)),
        _item(
          'Domingo atual',
          date: DateTime(2026, 11, 22, 18),
          type: OrderType.corretiva,
        ),
        _item('Primeira semana', date: DateTime(2026, 9, 28)),
        _item(
          'Primeira semana corretiva',
          date: DateTime(2026, 10, 4, 23),
          type: OrderType.corretiva,
        ),
        _item('Só conclusão', completedAt: DateTime(2026, 11, 10)),
        _item('Antes da primeira', date: DateTime(2026, 9, 27)),
        _item('Três dias antes', date: DateTime(2026, 9, 25)),
        _item('Semana que vem', date: DateTime(2026, 11, 23)),
        _item('Sem data'),
        _item(
          'Pendente',
          date: DateTime(2026, 11, 17),
          status: OrderStatus.agendada,
        ),
        _item(
          'Cancelada',
          date: DateTime(2026, 11, 17),
          status: OrderStatus.cancelada,
        ),
      ],
    );

    test('separa preventivas e corretivas na semana atual', () {
      expect(weeks.last.preventive, 1);
      expect(weeks.last.corrective, 1);
      expect(weeks.last.total, 2);
    });

    test('conta a primeira semana inteira, até o domingo à noite', () {
      expect(weeks.first.preventive, 1);
      expect(weeks.first.corrective, 1);
    });

    test('sem data agendada usa a da conclusão', () {
      final week = weeks.firstWhere(
        (w) => w.weekStart == DateTime(2026, 11, 9),
      );

      expect(week.preventive, 1);
    });

    test('fora das 8 semanas, pendentes, canceladas e sem data ficam fora', () {
      final total = weeks.fold<int>(0, (sum, w) => sum + w.total);

      expect(total, 5);
    });
  });

  test('a semana termina no domingo', () {
    final week = WeeklyDone(weekStart: DateTime(2026, 12, 28));

    expect(week.weekEnd, DateTime(2027, 1, 3));
  });

  test('só o gestor vê os gráficos', () {
    expect(UserRole.gestor.seesDashboardCharts, isTrue);
    expect(UserRole.tecnico.seesDashboardCharts, isFalse);
    expect(UserRole.lojista.seesDashboardCharts, isFalse);
  });
}
