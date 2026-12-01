import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/modules/reminders/domain/entities/reminder.dart';
import 'package:kym/modules/reminders/external/local_notifications_reminder_scheduler.dart';
import 'package:mocktail/mocktail.dart';
import 'package:timezone/timezone.dart' as tz;

class _Plugin extends Mock implements FlutterLocalNotificationsPlugin {}

class _Android extends Mock implements AndroidFlutterLocalNotificationsPlugin {}

class _Ios extends Mock implements IOSFlutterLocalNotificationsPlugin {}

Reminder _reminder(int id, DateTime at, {ReminderTarget? target}) => Reminder(
  id: id,
  title: 'Manutenção amanhã',
  body: 'Preventiva: Freezer 3 · Loja Centro',
  at: at,
  target: target ?? const OrderReminderTarget(orderId: 'o1', equipmentId: 'e1'),
  userId: 'tec',
);

NotificationsEnabledOptions _iosOptions(bool enabled) =>
    NotificationsEnabledOptions(
      isEnabled: enabled,
      isSoundEnabled: enabled,
      isAlertEnabled: enabled,
      isBadgeEnabled: false,
      isProvisionalEnabled: false,
      isCriticalEnabled: false,
      isProvidesAppNotificationSettingsEnabled: false,
    );

void main() {
  late _Plugin plugin;
  late LocalNotificationsReminderScheduler scheduler;
  DidReceiveNotificationResponseCallback? onTap;

  setUpAll(() {
    registerFallbackValue(const InitializationSettings());
    registerFallbackValue(const NotificationDetails());
    registerFallbackValue(AndroidScheduleMode.inexactAllowWhileIdle);
    registerFallbackValue(tz.TZDateTime.utc(2026));
  });

  void stubPlugin() {
    when(
      () => plugin.initialize(
        settings: any(named: 'settings'),
        onDidReceiveNotificationResponse: any(
          named: 'onDidReceiveNotificationResponse',
        ),
      ),
    ).thenAnswer((invocation) async {
      onTap =
          invocation.namedArguments[#onDidReceiveNotificationResponse]
              as DidReceiveNotificationResponseCallback?;
      return true;
    });
    when(() => plugin.pendingNotificationRequests())
        .thenAnswer((_) async => const []);
    when(() => plugin.cancel(id: any(named: 'id'))).thenAnswer((_) async {});
    when(() => plugin.cancelAll()).thenAnswer((_) async {});
    when(
      () => plugin.zonedSchedule(
        id: any(named: 'id'),
        title: any(named: 'title'),
        body: any(named: 'body'),
        scheduledDate: any(named: 'scheduledDate'),
        notificationDetails: any(named: 'notificationDetails'),
        androidScheduleMode: any(named: 'androidScheduleMode'),
        payload: any(named: 'payload'),
      ),
    ).thenAnswer((_) async {});
  }

  setUp(() {
    plugin = _Plugin();
    onTap = null;
    stubPlugin();
    scheduler = LocalNotificationsReminderScheduler(
      plugin: plugin,
      platform: TargetPlatform.android,
      // 29/11, 9h em Recife: os lembretes dos testes ficam no futuro.
      clock: () => DateTime.utc(2026, 11, 29, 12),
    );
  });

  tearDown(() => scheduler.dispose());

  test('now devolve o relógio de parede de Recife, sem fuso', () async {
    final now = await scheduler.now();

    // O relógio do teste marca 12h UTC: em Recife (UTC−3), 9h.
    expect(now, DateTime(2026, 11, 29, 9));
    expect(now.isUtc, isFalse);
  });

  group('replaceAll', () {
    test('cancela o que sobrou e agenda às 8h no fuso de Recife', () async {
      when(() => plugin.pendingNotificationRequests()).thenAnswer(
        (_) async => const [
          PendingNotificationRequest(1, null, null, null),
          PendingNotificationRequest(2, null, null, null),
          PendingNotificationRequest(ReminderIds.test, null, null, null),
        ],
      );

      await scheduler.replaceAll([
        _reminder(1, DateTime(2026, 11, 30, 8)),
        _reminder(3, DateTime(2026, 12, 1, 8)),
      ]);

      verify(() => plugin.cancel(id: 2)).called(1);
      verifyNever(() => plugin.cancel(id: 1));
      verifyNever(() => plugin.cancel(id: ReminderIds.test));

      final captured = verify(
        () => plugin.zonedSchedule(
          id: captureAny(named: 'id'),
          title: 'Manutenção amanhã',
          body: 'Preventiva: Freezer 3 · Loja Centro',
          scheduledDate: captureAny(named: 'scheduledDate'),
          notificationDetails: any(named: 'notificationDetails'),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: 'user|tec|order|o1|e1',
        ),
      ).captured;
      expect(captured[0], 1);
      final first = captured[1] as tz.TZDateTime;
      expect(first.location.name, 'America/Recife');
      expect(
        (first.year, first.month, first.day, first.hour),
        (2026, 11, 30, 8),
      );
      // Recife é UTC-3 o ano todo.
      expect(first.toUtc().hour, 11);
      expect(captured[2], 3);
    });

    test('lembrete que já passou no fuso do app não é agendado', () async {
      // Aparelho em UTC-4 às 7h30: o lembrete das 8h passou no filtro local,
      // mas em Recife já são 8h30.
      await scheduler.dispose();
      scheduler = LocalNotificationsReminderScheduler(
        plugin: plugin,
        platform: TargetPlatform.android,
        clock: () => DateTime.utc(2026, 11, 30, 11, 30),
      );

      await scheduler.replaceAll([
        _reminder(1, DateTime(2026, 11, 30, 8)),
        _reminder(2, DateTime(2026, 12, 1, 8)),
      ]);

      final ids = verify(
        () => plugin.zonedSchedule(
          id: captureAny(named: 'id'),
          title: any(named: 'title'),
          body: any(named: 'body'),
          scheduledDate: any(named: 'scheduledDate'),
          notificationDetails: any(named: 'notificationDetails'),
          androidScheduleMode: any(named: 'androidScheduleMode'),
          payload: any(named: 'payload'),
        ),
      ).captured;
      expect(ids, [2]);
    });

    test('um lembrete que falha não impede os seguintes', () async {
      when(
        () => plugin.zonedSchedule(
          id: 1,
          title: any(named: 'title'),
          body: any(named: 'body'),
          scheduledDate: any(named: 'scheduledDate'),
          notificationDetails: any(named: 'notificationDetails'),
          androidScheduleMode: any(named: 'androidScheduleMode'),
          payload: any(named: 'payload'),
        ),
      ).thenThrow(ArgumentError('data no passado'));

      await scheduler.replaceAll([
        _reminder(1, DateTime(2026, 11, 30, 8)),
        _reminder(2, DateTime(2026, 12, 1, 8)),
      ]);

      verify(
        () => plugin.zonedSchedule(
          id: 2,
          title: any(named: 'title'),
          body: any(named: 'body'),
          scheduledDate: any(named: 'scheduledDate'),
          notificationDetails: any(named: 'notificationDetails'),
          androidScheduleMode: any(named: 'androidScheduleMode'),
          payload: any(named: 'payload'),
        ),
      ).called(1);
    });

    test('inicializa o plugin uma vez só, com o ícone do app', () async {
      await scheduler.replaceAll(const []);
      await scheduler.cancelAll();

      final settings =
          verify(
                () => plugin.initialize(
                  settings: captureAny(named: 'settings'),
                  onDidReceiveNotificationResponse: any(
                    named: 'onDidReceiveNotificationResponse',
                  ),
                ),
              ).captured.single
              as InitializationSettings;
      expect(settings.android?.defaultIcon, 'ic_stat_kym');
      expect(settings.iOS?.requestAlertPermission, isFalse);
      verify(() => plugin.cancelAll()).called(1);
    });

    test('se a inicialização falhar, tenta de novo na próxima', () async {
      var attempts = 0;
      when(
        () => plugin.initialize(
          settings: any(named: 'settings'),
          onDidReceiveNotificationResponse: any(
            named: 'onDidReceiveNotificationResponse',
          ),
        ),
      ).thenAnswer((_) async {
        attempts++;
        if (attempts == 1) throw StateError('canal');
        return true;
      });

      await expectLater(scheduler.replaceAll(const []), throwsStateError);
      await scheduler.replaceAll(const []);
      expect(attempts, 2);
    });
  });

  test('scheduleTest agenda sem cancelar nada', () async {
    await scheduler.scheduleTest(
      _reminder(
        ReminderIds.test,
        DateTime(2026, 11, 29, 10, 0, 10),
        target: const OverdueOrdersTarget(),
      ),
    );

    verifyNever(() => plugin.pendingNotificationRequests());
    final date =
        verify(
              () => plugin.zonedSchedule(
                id: ReminderIds.test,
                title: any(named: 'title'),
                body: any(named: 'body'),
                scheduledDate: captureAny(named: 'scheduledDate'),
                notificationDetails: any(named: 'notificationDetails'),
                androidScheduleMode: any(named: 'androidScheduleMode'),
                payload: 'user|tec|overdue',
              ),
            ).captured.single
            as tz.TZDateTime;
    expect(date.second, 10);
  });

  group('toques', () {
    NotificationResponse response(String payload) => NotificationResponse(
      notificationResponseType: NotificationResponseType.selectedNotification,
      payload: payload,
    );

    NotificationAppLaunchDetails launchedBy(String payload) =>
        NotificationAppLaunchDetails(
          true,
          notificationResponse: response(payload),
        );

    test('o toque chega em opened com o dono; payload desconhecido é '
        'ignorado', () async {
      await scheduler.cancelAll();
      final taps = <OpenedReminder>[];
      final sub = scheduler.opened.listen(taps.add);

      onTap!(response('user|tec|order|o1|e1'));
      onTap!(response('lixo'));
      await pumpEventQueue();

      expect(taps, [
        const OpenedReminder(
          target: OrderReminderTarget(orderId: 'o1', equipmentId: 'e1'),
          userId: 'tec',
        ),
      ]);
      await sub.cancel();
    });

    test('toque de payload antigo chega sem dono', () async {
      await scheduler.cancelAll();
      final taps = <OpenedReminder>[];
      final sub = scheduler.opened.listen(taps.add);

      onTap!(response('overdue'));
      await pumpEventQueue();

      expect(taps, [
        const OpenedReminder(target: OverdueOrdersTarget(), userId: null),
      ]);
      await sub.cancel();
    });

    test(
      'takeLaunchTarget devolve o lembrete que abriu o app uma vez',
      () async {
        when(() => plugin.getNotificationAppLaunchDetails())
            .thenAnswer((_) async => launchedBy('user|tec|overdue'));

        expect(
          await scheduler.takeLaunchTarget(),
          const OpenedReminder(target: OverdueOrdersTarget(), userId: 'tec'),
        );
        expect(await scheduler.takeLaunchTarget(), isNull);
      },
    );

    test(
      'falha na primeira leitura: a chamada seguinte tenta de novo',
      () async {
        var reads = 0;
        when(() => plugin.getNotificationAppLaunchDetails())
            .thenAnswer((_) async {
              if (reads++ == 0) throw StateError('plugin');
              return launchedBy('user|tec|overdue');
            });

        await expectLater(scheduler.takeLaunchTarget(), throwsStateError);
        expect(
          await scheduler.takeLaunchTarget(),
          const OpenedReminder(target: OverdueOrdersTarget(), userId: 'tec'),
        );
        expect(await scheduler.takeLaunchTarget(), isNull);
        expect(reads, 2);
      },
    );

    test('duas chamadas ao mesmo tempo: lê uma vez e só a primeira recebe o '
        'alvo', () async {
      final gate = Completer<NotificationAppLaunchDetails?>();
      var reads = 0;
      when(() => plugin.getNotificationAppLaunchDetails()).thenAnswer((_) {
        reads++;
        return gate.future;
      });

      final first = scheduler.takeLaunchTarget();
      final second = scheduler.takeLaunchTarget();
      await pumpEventQueue();
      gate.complete(launchedBy('user|tec|overdue'));

      expect(
        await first,
        const OpenedReminder(target: OverdueOrdersTarget(), userId: 'tec'),
      );
      expect(await second, isNull);
      expect(reads, 1);
    });

    test('falha numa das chamadas simultâneas: a outra tenta de novo', () async {
      final gate = Completer<NotificationAppLaunchDetails?>();
      var reads = 0;
      when(() => plugin.getNotificationAppLaunchDetails()).thenAnswer((_) {
        if (reads++ == 0) return gate.future;
        return Future.value(launchedBy('user|tec|overdue'));
      });

      final first = scheduler.takeLaunchTarget();
      final second = scheduler.takeLaunchTarget();
      await pumpEventQueue();
      gate.completeError(StateError('plugin'));

      await expectLater(first, throwsStateError);
      expect(
        await second,
        const OpenedReminder(target: OverdueOrdersTarget(), userId: 'tec'),
      );
      expect(reads, 2);
    });

    test(
      'falha ao iniciar o plugin: a chamada seguinte tenta de novo',
      () async {
        var inits = 0;
        when(
          () => plugin.initialize(
            settings: any(named: 'settings'),
            onDidReceiveNotificationResponse: any(
              named: 'onDidReceiveNotificationResponse',
            ),
          ),
        ).thenAnswer((invocation) async {
          if (inits++ == 0) throw StateError('init');
          onTap =
              invocation.namedArguments[#onDidReceiveNotificationResponse]
                  as DidReceiveNotificationResponseCallback?;
          return true;
        });
        when(() => plugin.getNotificationAppLaunchDetails())
            .thenAnswer((_) async => launchedBy('user|tec|overdue'));

        await expectLater(scheduler.takeLaunchTarget(), throwsStateError);
        expect(
          await scheduler.takeLaunchTarget(),
          const OpenedReminder(target: OverdueOrdersTarget(), userId: 'tec'),
        );
      },
    );

    test('app aberto normalmente: sem alvo', () async {
      when(() => plugin.getNotificationAppLaunchDetails())
          .thenAnswer((_) async => const NotificationAppLaunchDetails(false));
      expect(await scheduler.takeLaunchTarget(), isNull);

      final other = LocalNotificationsReminderScheduler(
        plugin: plugin,
        platform: TargetPlatform.android,
      );
      when(() => plugin.getNotificationAppLaunchDetails())
          .thenAnswer((_) async => null);
      expect(await other.takeLaunchTarget(), isNull);
      await other.dispose();
    });
  });

  group('permissão', () {
    test('Android 13+: consulta e pede ao sistema', () async {
      final android = _Android();
      when(
        () => plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >(),
      ).thenReturn(android);
      when(() => android.areNotificationsEnabled())
          .thenAnswer((_) async => false);
      when(() => android.requestNotificationsPermission())
          .thenAnswer((_) async => true);

      expect(await scheduler.isGranted(), isFalse);
      expect(await scheduler.request(), isTrue);

      when(() => android.areNotificationsEnabled())
          .thenAnswer((_) async => null);
      when(() => android.requestNotificationsPermission())
          .thenAnswer((_) async => null);
      expect(await scheduler.isGranted(), isTrue);
      expect(await scheduler.request(), isFalse);
    });

    test('iOS: alertas e sons', () async {
      final ios = _Ios();
      scheduler = LocalNotificationsReminderScheduler(
        plugin: plugin,
        platform: TargetPlatform.iOS,
      );
      when(
        () => plugin
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >(),
      ).thenReturn(ios);
      when(() => ios.checkPermissions())
          .thenAnswer((_) async => _iosOptions(false));
      when(() => ios.requestPermissions(alert: true, sound: true))
          .thenAnswer((_) async => true);

      expect(await scheduler.isGranted(), isFalse);
      expect(await scheduler.request(), isTrue);
      verify(() => ios.requestPermissions(alert: true, sound: true)).called(1);

      when(() => ios.checkPermissions()).thenAnswer((_) async => null);
      when(() => ios.requestPermissions(alert: true, sound: true))
          .thenAnswer((_) async => null);
      expect(await scheduler.isGranted(), isTrue);
      expect(await scheduler.request(), isFalse);
    });

    test('outras plataformas: liberada', () async {
      scheduler = LocalNotificationsReminderScheduler(
        plugin: plugin,
        platform: TargetPlatform.linux,
      );
      expect(await scheduler.isGranted(), isTrue);
      expect(await scheduler.request(), isTrue);
    });
  });
}
