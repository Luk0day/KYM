import '../../../home/home_routes.dart';
import '../../domain/entities/reminder.dart';

/// Para onde o toque no lembrete leva.
///
/// Ainda não há tela de detalhe da ordem: o lembrete de uma ordem abre o
/// detalhe do equipamento, que lista as ordens dele. O resumo do gestor abre
/// a agenda.
String reminderRoute(ReminderTarget target) => switch (target) {
  OrderReminderTarget(:final equipmentId) => HomeRoutes.equipamento(
    equipmentId,
  ),
  OverdueOrdersTarget() => HomeRoutes.agenda,
};
