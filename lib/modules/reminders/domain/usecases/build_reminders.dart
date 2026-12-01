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
  });

  final int hour;
  final int summaryDays;
  final int maxReminders;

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
    for (final item in items) {
      final order = item.order;
      final scheduled = order.scheduledFor;
      if (order.assignedTo != userId || scheduled == null) continue;
      if (!_isOpen(order)) continue;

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
            id: ReminderIds.orderDayBefore(order.id),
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
            id: ReminderIds.orderDayOf(order.id),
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
