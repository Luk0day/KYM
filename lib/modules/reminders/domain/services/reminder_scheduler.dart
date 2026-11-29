import '../entities/reminder.dart';

/// Agenda as notificações locais no aparelho (B49). Não depende de internet.
abstract interface class ReminderScheduler {
  /// Deixa agendados exatamente [reminders]: cancela os que não estão na
  /// lista e agenda (ou substitui, pelo id) os demais.
  Future<void> replaceAll(List<Reminder> reminders);

  /// Cancela todos os lembretes (logout, preferência desligada, lojista).
  Future<void> cancelAll();

  /// Agenda um lembrete avulso que o reagendamento não cancela. Só para o
  /// teste manual em modo debug.
  Future<void> scheduleTest(Reminder reminder);

  /// Toques nos lembretes com o app aberto ou em segundo plano.
  Stream<ReminderTarget> get opened;

  /// O lembrete que abriu o app, se foi isso. Devolve um valor uma vez só.
  Future<ReminderTarget?> takeLaunchTarget();
}

/// Permissão de notificações do sistema (Android 13+ e iOS).
abstract interface class NotificationPermissions {
  Future<bool> isGranted();

  /// Mostra o diálogo do sistema. Devolve se ficou liberada.
  Future<bool> request();
}

/// Os dois contratos numa implementação só (o plugin faz as duas coisas).
abstract interface class ReminderNotifications
    implements ReminderScheduler, NotificationPermissions {}
