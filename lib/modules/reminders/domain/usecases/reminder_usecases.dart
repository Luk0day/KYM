import '../../../auth/domain/entities/authenticated_user.dart';
import '../../../auth/domain/entities/user_role.dart';
import '../../../orders/domain/repositories/order_repository.dart';
import '../../../profile/domain/services/notification_settings.dart';
import '../../../profile/domain/usecases/notification_preference.dart';
import '../entities/reminder.dart';
import '../services/reminder_scheduler.dart';
import 'build_reminders.dart';

/// Técnico e gestor recebem lembretes; o lojista, não.
bool receivesReminders(UserRole role) =>
    role == UserRole.tecnico || role == UserRole.gestor;

/// Reagenda os lembretes a partir das ordens no banco local (B49). Roda ao
/// abrir o app, quando as ordens mudam (inclusive depois de cada baixada da
/// sincronização) e quando a preferência muda.
class RefreshReminders {
  RefreshReminders(
    this._orders,
    this._enabled,
    this._scheduler, {
    this._build = const BuildReminders(),
    this._clock,
  });

  final OrderRepository _orders;
  final GetNotificationsEnabled _enabled;
  final ReminderScheduler _scheduler;
  final BuildReminders _build;

  /// Só os testes injetam; sem ele vale o relógio do agendador, o mesmo
  /// relógio de parede de Recife em que os lembretes são agendados.
  final DateTime Function()? _clock;

  /// Sem sessão, lojista ou preferência desligada: cancela tudo. Devolve
  /// quantos lembretes ficaram agendados.
  Future<int> call(AuthenticatedUser? user) async {
    if (user == null || !receivesReminders(user.role) || !await _enabled()) {
      await _scheduler.cancelAll();
      return 0;
    }
    final items = await _orders.watchAgenda(assignedTo: _assignee(user)).first;
    final now = _clock?.call() ?? await _scheduler.now();
    final reminders = _build(user: user, items: items, now: now);
    await _scheduler.replaceAll(reminders);
    return reminders.length;
  }

  /// Avisa quando as ordens que geram lembretes para [user] mudam.
  Stream<void> changes(AuthenticatedUser user) {
    if (!receivesReminders(user.role)) return const Stream.empty();
    return _orders.watchAgenda(assignedTo: _assignee(user)).map((_) {});
  }

  /// O técnico só recebe as ordens dele; o gestor olha todas.
  static String? _assignee(AuthenticatedUser user) =>
      user.role == UserRole.tecnico ? user.id : null;
}

/// Pedido da permissão de notificações (Android 13+ e iOS), com uma
/// explicação antes do diálogo do sistema.
class AskReminderPermission {
  AskReminderPermission(this._settings, this._permissions);

  final NotificationSettings _settings;
  final NotificationPermissions _permissions;

  /// Mostra a explicação só uma vez, para quem recebe lembretes, com a
  /// preferência ligada e sem a permissão. Na dúvida (erro), não mostra.
  Future<bool> shouldExplain(AuthenticatedUser user) async {
    if (!receivesReminders(user.role)) return false;
    try {
      if (await _settings.wasPermissionAsked()) return false;
      if (!await _settings.isEnabled()) return false;
      return !await _permissions.isGranted();
    } catch (_) {
      return false;
    }
  }

  /// O app já pediu a permissão neste aparelho. Sem pedido, "não concedida"
  /// ainda não é "negada". Na dúvida (erro), considera que não pediu.
  Future<bool> wasAsked() async {
    try {
      return await _settings.wasPermissionAsked();
    } catch (_) {
      return false;
    }
  }

  /// Pede ao sistema. Devolve se ficou liberada.
  Future<bool> call() async {
    await _markAsked();
    try {
      return await _permissions.request();
    } catch (_) {
      return false;
    }
  }

  /// "Agora não" na explicação: não pergunta de novo; o switch do perfil
  /// continua podendo pedir.
  Future<void> decline() => _markAsked();

  /// Na dúvida (erro), considera liberada, para não acusar "permissão negada"
  /// sem motivo.
  Future<bool> isGranted() async {
    try {
      return await _permissions.isGranted();
    } catch (_) {
      return true;
    }
  }

  Future<void> _markAsked() async {
    try {
      await _settings.markPermissionAsked();
    } catch (_) {
      // Pior caso: a explicação aparece de novo na próxima abertura.
    }
  }
}

/// Lembrete de teste em alguns segundos, para a validação manual em modo
/// debug (a regra real só dispara às 8h).
class ScheduleTestReminder {
  ScheduleTestReminder(this._scheduler, {this._clock});

  final ReminderScheduler _scheduler;

  /// Só os testes injetam; sem ele vale o relógio do agendador, o mesmo
  /// relógio de parede de Recife em que os lembretes são agendados.
  final DateTime Function()? _clock;

  /// [userId] é o dono: só ele abre o lembrete no toque.
  Future<DateTime> call(
    String userId, {
    Duration delay = const Duration(seconds: 10),
  }) async {
    final at = (_clock?.call() ?? await _scheduler.now()).add(delay);
    await _scheduler.scheduleTest(
      Reminder(
        id: ReminderIds.test,
        title: 'Lembrete de teste',
        body: 'Os lembretes de manutenção do KYM estão funcionando.',
        at: at,
        target: const OverdueOrdersTarget(),
        userId: userId,
      ),
    );
    return at;
  }
}
