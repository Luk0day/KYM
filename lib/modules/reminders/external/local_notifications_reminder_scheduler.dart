import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_10y.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../domain/entities/reminder.dart';
import '../domain/services/reminder_scheduler.dart';

/// Lembretes com o `flutter_local_notifications` (B49).
///
/// Os alarmes são inexatos (`inexactAllowWhileIdle`): o Android pode atrasar
/// alguns minutos, mas o app não precisa da permissão `SCHEDULE_EXACT_ALARM`.
/// O receiver de boot do plugin (no `AndroidManifest.xml`) reagenda depois de
/// reiniciar o aparelho.
class LocalNotificationsReminderScheduler implements ReminderNotifications {
  LocalNotificationsReminderScheduler({
    FlutterLocalNotificationsPlugin? plugin,
    TargetPlatform? platform,
    this.timeZone = 'America/Recife',
    DateTime Function()? clock,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
       _platform = platform ?? defaultTargetPlatform,
       _clock = clock ?? DateTime.now;

  /// Ícone monocromático em `android/app/src/main/res/drawable`.
  static const String androidIcon = 'ic_stat_kym';
  static const String channelId = 'kym_reminders';
  static const String channelName = 'Lembretes de manutenção';

  final FlutterLocalNotificationsPlugin _plugin;
  final TargetPlatform _platform;
  final String timeZone;
  final DateTime Function() _clock;

  final _opened = StreamController<OpenedReminder>.broadcast();
  Future<void>? _ready;
  late tz.Location _location;
  bool _launchTaken = false;

  /// Leitura do alvo de abertura em andamento.
  Future<OpenedReminder?>? _launchRead;

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription:
          'Avisos de manutenções próximas e de ordens atrasadas.',
      icon: androidIcon,
      importance: Importance.high,
      priority: Priority.high,
    ),
    iOS: DarwinNotificationDetails(),
  );

  Future<void> _init() => _ready ??= _initialize().catchError((Object error) {
    // Deixa tentar de novo na próxima chamada.
    _ready = null;
    throw error;
  });

  Future<void> _initialize() async {
    tzdata.initializeTimeZones();
    _location = tz.getLocation(timeZone);
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings(androidIcon),
        // A permissão é pedida pelo app, depois da explicação.
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestSoundPermission: false,
          requestBadgePermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: _onResponse,
    );
  }

  void _onResponse(NotificationResponse response) {
    final opened = ReminderPayload.decode(response.payload);
    if (opened != null) _opened.add(opened);
  }

  @override
  Stream<OpenedReminder> get opened => _opened.stream;

  @override
  Future<void> replaceAll(List<Reminder> reminders) async {
    await _init();
    final keep = {for (final r in reminders) r.id, ReminderIds.test};
    final pending = await _plugin.pendingNotificationRequests();
    for (final request in pending) {
      if (!keep.contains(request.id)) await _plugin.cancel(id: request.id);
    }
    final now = tz.TZDateTime.from(_clock(), _location);
    for (final reminder in reminders) {
      // A lista é montada com a hora local do aparelho, mas o horário vale no
      // fuso do app: num aparelho em outro fuso (ou se o horário virou no
      // meio), ele pode já ter passado, e o plugin recusa data no passado.
      if (!toZoned(reminder.at).isAfter(now)) {
        developer.log(
          'lembrete ${reminder.id} no passado, não agendado',
          name: 'kym.reminders',
        );
        continue;
      }
      // Um lembrete que falha não impede os seguintes: os antigos já foram
      // cancelados, e parar aqui deixaria o técnico sem nenhum.
      try {
        await _schedule(reminder);
      } catch (error, stack) {
        developer.log(
          'falha ao agendar o lembrete ${reminder.id}',
          name: 'kym.reminders',
          error: error,
          stackTrace: stack,
        );
      }
    }
  }

  @override
  Future<void> cancelAll() async {
    await _init();
    await _plugin.cancelAll();
  }

  @override
  Future<void> scheduleTest(Reminder reminder) async {
    await _init();
    await _schedule(reminder);
  }

  Future<void> _schedule(Reminder reminder) => _plugin.zonedSchedule(
    id: reminder.id,
    title: reminder.title,
    body: reminder.body,
    scheduledDate: toZoned(reminder.at),
    notificationDetails: _details,
    androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    payload: ReminderPayload.encode(reminder.target, reminder.userId),
  );

  /// A hora atual de Recife como `DateTime` simples (mesmos campos, sem
  /// fuso): o inverso de [toZoned]. Assim as regras e o agendamento usam o
  /// mesmo relógio de parede, qualquer que seja o fuso do aparelho.
  @override
  Future<DateTime> now() async {
    await _init();
    final now = tz.TZDateTime.from(_clock(), _location);
    return DateTime(
      now.year,
      now.month,
      now.day,
      now.hour,
      now.minute,
      now.second,
      now.millisecond,
    );
  }

  /// O horário do lembrete no fuso do app. Precisa de `_init()` antes.
  @visibleForTesting
  tz.TZDateTime toZoned(DateTime at) => tz.TZDateTime(
    _location,
    at.year,
    at.month,
    at.day,
    at.hour,
    at.minute,
    at.second,
  );

  @override
  Future<OpenedReminder?> takeLaunchTarget() async {
    if (_launchTaken) return null;
    if (_launchRead case final running?) {
      // Chamada durante a leitura: só quem começou recebe o alvo (assim o
      // detalhe não abre duas vezes). Se a leitura falhar, tenta de novo.
      try {
        await running;
      } catch (_) {}
      return takeLaunchTarget();
    }
    return _launchRead = _readLaunchTarget();
  }

  Future<OpenedReminder?> _readLaunchTarget() async {
    try {
      await _init();
      final details = await _plugin.getNotificationAppLaunchDetails();
      // Só marca depois de ler: se a leitura falhar, a próxima chamada tenta
      // de novo, e o toque que abriu o app não se perde.
      _launchTaken = true;
      if (details == null || !details.didNotificationLaunchApp) return null;
      return ReminderPayload.decode(details.notificationResponse?.payload);
    } finally {
      _launchRead = null;
    }
  }

  @override
  Future<bool> isGranted() async {
    await _init();
    switch (_platform) {
      case TargetPlatform.android:
        return await _android?.areNotificationsEnabled() ?? true;
      case TargetPlatform.iOS:
        final options = await _ios?.checkPermissions();
        return options?.isEnabled ?? true;
      default:
        return true;
    }
  }

  @override
  Future<bool> request() async {
    await _init();
    switch (_platform) {
      case TargetPlatform.android:
        return await _android?.requestNotificationsPermission() ?? false;
      case TargetPlatform.iOS:
        return await _ios?.requestPermissions(alert: true, sound: true) ??
            false;
      default:
        return true;
    }
  }

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  IOSFlutterLocalNotificationsPlugin? get _ios => _plugin
      .resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();

  Future<void> dispose() => _opened.close();
}

/// Texto guardado na notificação para saber o que abrir no toque e de quem
/// é o lembrete.
///
/// Formato: `user|<id do usuário>|<alvo>`. Payload sem o prefixo `user|` é de
/// um lembrete agendado antes de ele levar o dono: decodifica o alvo, mas sem
/// usuário.
abstract final class ReminderPayload {
  static const String _user = 'user';
  static const String _order = 'order';
  static const String _overdue = 'overdue';

  static String encode(ReminderTarget target, String userId) {
    final owner = '$_user|${Uri.encodeComponent(userId)}';
    return switch (target) {
      OrderReminderTarget(:final orderId, :final equipmentId) =>
        '$owner|$_order|$orderId|$equipmentId',
      OverdueOrdersTarget() => '$owner|$_overdue',
    };
  }

  /// Nulo se o texto não for de um lembrete conhecido.
  static OpenedReminder? decode(String? payload) {
    if (payload == null) return null;
    final parts = payload.split('|');
    if (parts.first != _user) {
      final target = _target(parts);
      return target == null
          ? _unknown(payload)
          : OpenedReminder(target: target, userId: null);
    }
    final userId = parts.length > 2 ? _userId(parts[1]) : '';
    final target = userId.isEmpty ? null : _target(parts.sublist(2));
    if (target == null) return _unknown(payload);
    return OpenedReminder(target: target, userId: userId);
  }

  static ReminderTarget? _target(List<String> parts) {
    if (parts.length == 1 && parts[0] == _overdue) {
      return const OverdueOrdersTarget();
    }
    if (parts.length == 3 &&
        parts[0] == _order &&
        parts[1].isNotEmpty &&
        parts[2].isNotEmpty) {
      return OrderReminderTarget(orderId: parts[1], equipmentId: parts[2]);
    }
    return null;
  }

  /// Vazio se o id não for um texto codificado válido.
  static String _userId(String encoded) {
    try {
      return Uri.decodeComponent(encoded);
    } catch (_) {
      // `%` solto lança `ArgumentError`, não `FormatException`.
      return '';
    }
  }

  static OpenedReminder? _unknown(String payload) {
    developer.log('payload desconhecido: $payload', name: 'kym.reminders');
    return null;
  }
}
