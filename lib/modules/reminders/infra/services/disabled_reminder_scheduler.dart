import '../../domain/entities/reminder.dart';
import '../../domain/services/reminder_scheduler.dart';

/// Sem lembretes: usado quando o app não recebe o plugin (testes de widget
/// que montam o `AppModule`). Nunca pede permissão.
class DisabledReminderScheduler implements ReminderNotifications {
  const DisabledReminderScheduler();

  @override
  Future<void> replaceAll(List<Reminder> reminders) async {}

  @override
  Future<void> cancelAll() async {}

  @override
  Future<void> scheduleTest(Reminder reminder) async {}

  @override
  Stream<ReminderTarget> get opened => const Stream.empty();

  @override
  Future<ReminderTarget?> takeLaunchTarget() async => null;

  @override
  Future<DateTime> now() async => DateTime.now();

  @override
  Future<bool> isGranted() async => true;

  @override
  Future<bool> request() async => true;
}
