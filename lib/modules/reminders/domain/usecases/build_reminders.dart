import '../../../auth/domain/entities/authenticated_user.dart';
import '../../../auth/domain/entities/user_role.dart';
import '../../../orders/domain/entities/agenda_item.dart';
import '../../../orders/domain/entities/maintenance_order.dart';
import '../../../orders/domain/entities/order_situation.dart';
import '../entities/reminder.dart';

/// Regra dos lembretes (B49), sem plugin nem banco:
///
/// - Técnico: às [hour] da véspera e do dia de cada ordem atribuída a ele que
///   ainda não foi concluída nem cancelada. Ordem sem data não gera lembrete.
/// - Gestor: um resumo às [hour] de cada um dos próximos [summaryDays] dias
///   em que houver ordens atrasadas.
/// - Lojista: nenhum.
///
/// Só entram horários depois de `now`, em ordem, até [maxReminders] (o iOS
/// guarda no máximo 64 notificações agendadas por app).
class BuildReminders {
  const BuildReminders({
    this.hour = 8,
    this.summaryDays = 7,
    this.maxReminders = 60,
    this.orderBase = ReminderIds.orderDayBefore,
  });

  final int hour;
  final int summaryDays;
  final int maxReminders;

  /// Id inicial (par) do par de lembretes de uma ordem. Só os testes trocam,
  /// para forçar colisões.
  final int Function(String orderId) orderBase;

  /// Cada ordem usa um par de ids vizinhos (base e base + 1). O hash de 29
  /// bits pode repetir entre ordens, e aí uma sobrescreveria o lembrete da
  /// outra. Por isso, quando o par já é de outra ordem desta montagem, sonda
  /// o próximo (base + 2, dando a volta em 2^30) até achar um livre.
  ///
  /// É determinístico: as ordens entram em ordem de id, não da lista, então o
  /// mesmo conjunto de ordens sempre gera os mesmos ids. Quem não colide
  /// fica com o id de [ReminderIds]. A faixa de ordens fica abaixo de 2^30,
  /// longe dos resumos do gestor e de [ReminderIds.test].
  Map<String, int> _assignBases(Iterable<String> orderIds) {
    const range = 1 << 30;
    final sorted = orderIds.toSet().toList()..sort();
    final taken = <int>{};
    final bases = <String, int>{};
    for (final id in sorted) {
      var base = orderBase(id);
      while (!taken.add(base)) {
        base = (base + 2) % range;
      }
      bases[id] = base;
    }
    return bases;
  }

  List<Reminder> call({
    required AuthenticatedUser user,
    required List<AgendaItem> items,
    required DateTime now,
  }) {
    final reminders = switch (user.role) {
      UserRole.tecnico => _forTechnician(user.id, items, now),
      UserRole.gestor => _forManager(user.id, items, now),
      UserRole.lojista => <Reminder>[],
    }..sort((a, b) => a.at.compareTo(b.at));
    return reminders.take(maxReminders).toList();
  }

  List<Reminder> _forTechnician(
    String userId,
    List<AgendaItem> items,
    DateTime now,
  ) {
    final reminders = <Reminder>[];
    final bases = _assignBases(
      items
          .map((item) => item.order)
          .where(
            (order) =>
                order.assignedTo == userId &&
                order.scheduledFor != null &&
                _isOpen(order),
          )
          .map((order) => order.id),
    );
    for (final item in items) {
      final order = item.order;
      final scheduled = order.scheduledFor;
      if (order.assignedTo != userId || scheduled == null) continue;
      if (!_isOpen(order)) continue;
      final base = bases[order.id]!;

      final day = dateOnly(scheduled);
      final target = OrderReminderTarget(
        orderId: order.id,
        equipmentId: order.equipmentId,
      );
      final subject = _subject(item);

      final dayBefore = DateTime(day.year, day.month, day.day - 1, hour);
      if (dayBefore.isAfter(now)) {
        reminders.add(
          Reminder(
            id: base,
            title: 'Manutenção amanhã',
            body: subject,
            at: dayBefore,
            target: target,
            userId: userId,
          ),
        );
      }
      final dayOf = DateTime(day.year, day.month, day.day, hour);
      if (dayOf.isAfter(now)) {
        reminders.add(
          Reminder(
            id: base + 1,
            title: 'Manutenção hoje',
            body: subject,
            at: dayOf,
            target: target,
            userId: userId,
          ),
        );
      }
    }
    return reminders;
  }

  List<Reminder> _forManager(
    String userId,
    List<AgendaItem> items,
    DateTime now,
  ) {
    final today = dateOnly(now);
    // Começa hoje, se ainda não passou da hora; senão, amanhã.
    final first =
        DateTime(today.year, today.month, today.day, hour).isAfter(now)
        ? today
        : DateTime(today.year, today.month, today.day + 1);
    final reminders = <Reminder>[];
    for (var offset = 0; offset < summaryDays; offset++) {
      final at = DateTime(first.year, first.month, first.day + offset, hour);
      final overdue = items
          .where(
            (item) => item.order.situationOn(at) == OrderSituation.atrasada,
          )
          .length;
      if (overdue > 0) {
        reminders.add(
          Reminder(
            id: ReminderIds.overdueSummary(at),
            title: 'Ordens atrasadas',
            body: overdueMessage(overdue),
            at: at,
            target: const OverdueOrdersTarget(),
            userId: userId,
          ),
        );
      }
    }
    return reminders;
  }

  static bool _isOpen(MaintenanceOrder order) =>
      order.status != OrderStatus.concluida &&
      order.status != OrderStatus.cancelada;

  static String _subject(AgendaItem item) {
    final type = switch (item.order.type) {
      OrderType.preventiva => 'Preventiva',
      OrderType.corretiva => 'Corretiva',
    };
    return '$type: ${item.equipmentName} · ${item.storeName}';
  }
}

String overdueMessage(int count) => count == 1
    ? 'Há 1 ordem atrasada. Toque para ver a agenda.'
    : 'Há $count ordens atrasadas. Toque para ver a agenda.';
