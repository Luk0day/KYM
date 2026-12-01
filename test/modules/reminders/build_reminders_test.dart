import 'package:flutter_test/flutter_test.dart';
import 'package:kym/modules/auth/domain/entities/authenticated_user.dart';
import 'package:kym/modules/auth/domain/entities/user_role.dart';
import 'package:kym/modules/orders/domain/entities/maintenance_order.dart';
import 'package:kym/modules/reminders/domain/entities/reminder.dart';
import 'package:kym/modules/reminders/domain/usecases/build_reminders.dart';

import '../../support/reminder_fakes.dart';

const _tecnico = AuthenticatedUser(
  id: 'tec',
  email: 'tecnico@kym.test',
  role: UserRole.tecnico,
);
const _gestor = AuthenticatedUser(
  id: 'ges',
  email: 'gestor@kym.test',
  role: UserRole.gestor,
);
const _lojista = AuthenticatedUser(
  id: 'loj',
  email: 'lojista@kym.test',
  role: UserRole.lojista,
);

void main() {
  const build = BuildReminders();
  // Domingo, 29/11/2026, 10h.
  final now = DateTime(2026, 11, 29, 10);

  group('técnico', () {
    test('lembra às 8h da véspera e do dia', () {
      final reminders = build(
        user: _tecnico,
        items: [agendaItem(id: 'o1', date: DateTime(2026, 12, 1, 14))],
        now: now,
      );

      expect(reminders, [
        Reminder(
          id: ReminderIds.orderDayBefore('o1'),
          title: 'Manutenção amanhã',
          body: 'Preventiva: Freezer 3 · Loja Centro',
          at: DateTime(2026, 11, 30, 8),
          target: const OrderReminderTarget(
            orderId: 'o1',
            equipmentId: 'eq-o1',
          ),
          userId: 'tec',
        ),
        Reminder(
          id: ReminderIds.orderDayOf('o1'),
          title: 'Manutenção hoje',
          body: 'Preventiva: Freezer 3 · Loja Centro',
          at: DateTime(2026, 12, 1, 8),
          target: const OrderReminderTarget(
            orderId: 'o1',
            equipmentId: 'eq-o1',
          ),
          userId: 'tec',
        ),
      ]);
    });

    test('pula os horários que já passaram', () {
      final tomorrow = build(
        user: _tecnico,
        items: [agendaItem(id: 'o1', date: DateTime(2026, 11, 30))],
        now: now,
      );
      expect(tomorrow.map((r) => r.at), [DateTime(2026, 11, 30, 8)]);

      final today = build(
        user: _tecnico,
        items: [agendaItem(id: 'o1', date: DateTime(2026, 11, 29, 15))],
        now: now,
      );
      expect(today, isEmpty);

      final earlyToday = build(
        user: _tecnico,
        items: [agendaItem(id: 'o1', date: DateTime(2026, 11, 29, 15))],
        now: DateTime(2026, 11, 29, 7, 59),
      );
      expect(earlyToday.single.title, 'Manutenção hoje');
    });

    test('só as ordens dele, com data e ainda abertas', () {
      final date = DateTime(2026, 12, 3);
      final reminders = build(
        user: _tecnico,
        items: [
          agendaItem(id: 'outro', date: date, assignedTo: 'tec2'),
          agendaItem(id: 'sem-tecnico', date: date, assignedTo: null),
          agendaItem(id: 'sem-data'),
          agendaItem(id: 'feita', date: date, status: OrderStatus.concluida),
          agendaItem(
            id: 'cancelada',
            date: date,
            status: OrderStatus.cancelada,
          ),
          agendaItem(id: 'atrasada', date: DateTime(2026, 11, 20)),
          agendaItem(id: 'aberta', date: date, status: OrderStatus.aberta),
          agendaItem(
            id: 'andamento',
            date: date,
            status: OrderStatus.emAndamento,
          ),
        ],
        now: now,
      );

      expect(
        reminders.map((r) => (r.target as OrderReminderTarget).orderId).toSet(),
        {'aberta', 'andamento'},
      );
    });

    test('corretiva aparece no texto', () {
      final reminders = build(
        user: _tecnico,
        items: [
          agendaItem(
            id: 'o1',
            date: DateTime(2026, 11, 30),
            type: OrderType.corretiva,
            equipment: 'Câmara fria',
            store: 'Loja Boa Viagem',
          ),
        ],
        now: now,
      );
      expect(reminders.single.body, 'Corretiva: Câmara fria · Loja Boa Viagem');
    });

    test('ordena pelo horário e respeita o limite', () {
      const limited = BuildReminders(maxReminders: 3);
      final reminders = limited(
        user: _tecnico,
        items: [
          agendaItem(id: 'c', date: DateTime(2026, 12, 10)),
          agendaItem(id: 'a', date: DateTime(2026, 12, 2)),
          agendaItem(id: 'b', date: DateTime(2026, 12, 5)),
        ],
        now: now,
      );

      expect(reminders.map((r) => r.at), [
        DateTime(2026, 12, 1, 8),
        DateTime(2026, 12, 2, 8),
        DateTime(2026, 12, 4, 8),
      ]);
    });

    test('a hora é configurável', () {
      const at7 = BuildReminders(hour: 7);
      final reminders = at7(
        user: _tecnico,
        items: [agendaItem(id: 'o1', date: DateTime(2026, 12, 1))],
        now: now,
      );
      expect(reminders.first.at, DateTime(2026, 11, 30, 7));
    });
  });

  group('gestor', () {
    test('o resumo leva o id do gestor como dono', () {
      final reminders = build(
        user: _gestor,
        items: [agendaItem(id: 'atrasada', date: DateTime(2026, 11, 27))],
        now: now,
      );
      expect(reminders, isNotEmpty);
      expect(reminders.map((r) => r.userId).toSet(), {'ges'});
    });
    test('resumo diário nos dias com ordens atrasadas', () {
      final reminders = build(
        user: _gestor,
        items: [
          agendaItem(id: 'atrasada', date: DateTime(2026, 11, 27)),
          agendaItem(id: 'futura', date: DateTime(2026, 12, 1)),
          agendaItem(
            id: 'feita',
            date: DateTime(2026, 11, 20),
            status: OrderStatus.concluida,
          ),
        ],
        now: now,
      );

      // De amanhã (hoje às 8h já passou) até sete dias.
      expect(reminders.map((r) => r.at), [
        for (var day = 30; day < 37; day++) DateTime(2026, 11, day, 8),
      ]);
      expect(reminders.first.body, overdueMessage(1));
      expect(reminders[1].body, overdueMessage(1));
      // A partir de 02/12, a ordem de 01/12 também está atrasada.
      expect(reminders[2].body, overdueMessage(2));
      expect(
        reminders.every((r) => r.target == const OverdueOrdersTarget()),
        isTrue,
      );
      expect(reminders.first.title, 'Ordens atrasadas');
      expect(reminders.map((r) => r.id).toSet(), hasLength(7));
    });

    test('antes das 8h, o primeiro resumo é hoje', () {
      final reminders = build(
        user: _gestor,
        items: [agendaItem(id: 'atrasada', date: DateTime(2026, 11, 27))],
        now: DateTime(2026, 11, 29, 6),
      );
      expect(reminders.first.at, DateTime(2026, 11, 29, 8));
      expect(reminders, hasLength(7));
    });

    test('sem atrasadas, nenhum resumo', () {
      final reminders = build(
        user: _gestor,
        items: [agendaItem(id: 'longe', date: DateTime(2027, 1, 10))],
        now: now,
      );
      expect(reminders, isEmpty);
    });
  });

  test('lojista não recebe lembretes', () {
    final reminders = build(
      user: _lojista,
      items: [agendaItem(id: 'o1', date: DateTime(2026, 12, 1))],
      now: now,
    );
    expect(reminders, isEmpty);
  });

  test('mensagem do resumo no singular e no plural', () {
    expect(overdueMessage(1), startsWith('Há 1 ordem atrasada.'));
    expect(overdueMessage(4), startsWith('Há 4 ordens atrasadas.'));
  });

  group('ids', () {
    test('FNV-1a de 32 bits', () {
      expect(ReminderIds.fnv1a32(''), 0x811C9DC5);
      expect(ReminderIds.fnv1a32('a'), 0xE40C292C);
    });

    test('estáveis, distintos e dentro do inteiro de 32 bits', () {
      const order = '6f1c2d3e-0000-4000-8000-000000000001';
      final before = ReminderIds.orderDayBefore(order);
      final dayOf = ReminderIds.orderDayOf(order);

      expect(ReminderIds.orderDayBefore(order), before);
      expect(dayOf, before + 1);
      expect(before.isEven, isTrue);
      expect(dayOf, lessThan(1 << 30));
      expect(ReminderIds.orderDayBefore('outra'), isNot(before));

      final summary = ReminderIds.overdueSummary(DateTime(2026, 11, 29, 8));
      expect(summary, greaterThanOrEqualTo(1 << 30));
      expect(ReminderIds.overdueSummary(DateTime(2026, 11, 30)), summary + 1);
      expect(ReminderIds.test, greaterThan(summary));
      expect(ReminderIds.test, lessThanOrEqualTo(0x7FFFFFFF));
    });
  });

  group('colisão de ids entre ordens', () {
    // Força as ordens no mesmo par de ids.
    int sameBase(String _) => 100;
    const separate = BuildReminders();
    final colliding = BuildReminders(orderBase: sameBase);
    final day = DateTime(2026, 12, 1, 14);

    Map<String, List<int>> idsByOrder(List<Reminder> reminders) {
      final result = <String, List<int>>{};
      for (final r in reminders) {
        final target = r.target as OrderReminderTarget;
        result.putIfAbsent(target.orderId, () => []).add(r.id);
      }
      return result;
    }

    test('duas ordens com o mesmo hash ficam com pares distintos', () {
      final reminders = colliding(
        user: _tecnico,
        items: [agendaItem(id: 'a', date: day), agendaItem(id: 'b', date: day)],
        now: now,
      );

      expect(idsByOrder(reminders), {
        'a': [100, 101],
        'b': [102, 103],
      });
      expect(reminders.map((r) => r.id).toSet(), hasLength(4));
    });

    test('o resultado não depende da ordem da lista', () {
      final forward = colliding(
        user: _tecnico,
        items: [agendaItem(id: 'a', date: day), agendaItem(id: 'b', date: day)],
        now: now,
      );
      final backward = colliding(
        user: _tecnico,
        items: [agendaItem(id: 'b', date: day), agendaItem(id: 'a', date: day)],
        now: now,
      );

      expect(idsByOrder(backward), idsByOrder(forward));
    });

    test('a sondagem dá a volta na faixa das ordens', () {
      final wrapping = BuildReminders(orderBase: (_) => (1 << 30) - 2);
      final reminders = wrapping(
        user: _tecnico,
        items: [agendaItem(id: 'a', date: day), agendaItem(id: 'b', date: day)],
        now: now,
      );

      expect(idsByOrder(reminders), {
        'a': [(1 << 30) - 2, (1 << 30) - 1],
        'b': [0, 1],
      });
    });

    test('ordens sem colisão mantêm os ids de sempre', () {
      final reminders = separate(
        user: _tecnico,
        items: [agendaItem(id: 'a', date: day), agendaItem(id: 'b', date: day)],
        now: now,
      );

      expect(idsByOrder(reminders), {
        'a': [ReminderIds.orderDayBefore('a'), ReminderIds.orderDayOf('a')],
        'b': [ReminderIds.orderDayBefore('b'), ReminderIds.orderDayOf('b')],
      });
    });
  });

  test('igualdade dos alvos e dos lembretes', () {
    const a = OrderReminderTarget(orderId: 'o', equipmentId: 'e');
    expect(a, const OrderReminderTarget(orderId: 'o', equipmentId: 'e'));
    expect(
      a.hashCode,
      const OrderReminderTarget(orderId: 'o', equipmentId: 'e').hashCode,
    );
    expect(a, isNot(const OverdueOrdersTarget()));
    expect(
      const OverdueOrdersTarget().hashCode,
      const OverdueOrdersTarget().hashCode,
    );
    expect(a.toString(), contains('o'));
    expect(const OverdueOrdersTarget().toString(), 'OverdueOrdersTarget()');

    final reminder = Reminder(
      id: 1,
      title: 't',
      body: 'b',
      at: DateTime(2026),
      target: a,
      userId: 'u1',
    );
    expect(
      reminder,
      Reminder(
        id: 1,
        title: 't',
        body: 'b',
        at: DateTime(2026),
        target: a,
        userId: 'u1',
      ),
    );
    expect(reminder.hashCode, isA<int>());
    expect(reminder.toString(), contains('Reminder(1'));
  });
}
