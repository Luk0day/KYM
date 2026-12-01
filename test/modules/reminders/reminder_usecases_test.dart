import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/storage/key_value_store.dart';
import 'package:kym/modules/auth/domain/entities/authenticated_user.dart';
import 'package:kym/modules/auth/domain/entities/user_role.dart';
import 'package:kym/modules/profile/domain/usecases/notification_preference.dart';
import 'package:kym/modules/profile/infra/services/key_value_notification_settings.dart';
import 'package:kym/modules/reminders/domain/entities/reminder.dart';
import 'package:kym/modules/reminders/domain/usecases/reminder_usecases.dart';
import 'package:kym/modules/reminders/external/local_notifications_reminder_scheduler.dart';
import 'package:kym/modules/reminders/infra/services/disabled_reminder_scheduler.dart';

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

class _BrokenStore implements KeyValueStore {
  @override
  Future<String?> read(String key) async => throw StateError('disco');

  @override
  Future<void> write(String key, String value) async =>
      throw StateError('disco');

  @override
  Future<void> delete(String key) async => throw StateError('disco');
}

void main() {
  final now = DateTime(2026, 11, 29, 10);
  late FakeAgendaRepository orders;
  late FakeReminderNotifications notifications;
  late InMemoryKeyValueStore prefs;
  late KeyValueNotificationSettings settings;
  late RefreshReminders refresh;

  setUp(() {
    orders = FakeAgendaRepository([
      agendaItem(id: 'minha', date: DateTime(2026, 12, 1)),
      agendaItem(id: 'outra', date: DateTime(2026, 12, 1), assignedTo: 'x'),
      agendaItem(id: 'atrasada', date: DateTime(2026, 11, 20), assignedTo: 'x'),
    ]);
    notifications = FakeReminderNotifications();
    prefs = InMemoryKeyValueStore();
    settings = KeyValueNotificationSettings(prefs);
    refresh = RefreshReminders(
      orders,
      GetNotificationsEnabled(settings),
      notifications,
      clock: () => now,
    );
  });

  tearDown(() async {
    await orders.close();
    await notifications.close();
  });

  group('RefreshReminders', () {
    test('técnico: agenda só as ordens dele', () async {
      final count = await refresh(_tecnico);

      expect(count, 2);
      expect(orders.requestedAssignees, ['tec']);
      expect(notifications.scheduled!.map((r) => r.target).toSet(), {
        const OrderReminderTarget(orderId: 'minha', equipmentId: 'eq-minha'),
      });
    });

    test('gestor: olha todas as ordens e agenda o resumo', () async {
      final count = await refresh(_gestor);

      expect(orders.requestedAssignees, [null]);
      expect(count, 7);
      expect(
        notifications.scheduled!.every(
          (r) => r.target == const OverdueOrdersTarget(),
        ),
        isTrue,
      );
    });

    test(
      'sem sessão, lojista ou preferência desligada: cancela tudo',
      () async {
        expect(await refresh(null), 0);
        expect(await refresh(_lojista), 0);
        await settings.setEnabled(false);
        expect(await refresh(_tecnico), 0);

        expect(notifications.cancelAllCalls, 3);
        expect(notifications.replaceCalls, 0);
        expect(orders.requestedAssignees, isEmpty);
      },
    );

    test('erro ao ler a preferência: considera ligada', () async {
      refresh = RefreshReminders(
        orders,
        GetNotificationsEnabled(KeyValueNotificationSettings(_BrokenStore())),
        notifications,
        clock: () => now,
      );
      expect(await refresh(_tecnico), 2);
    });

    test('erro do agendador chega a quem chamou', () async {
      notifications.error = StateError('plugin');
      await expectLater(refresh(_tecnico), throwsStateError);
    });

    test('changes avisa a cada mudança das ordens', () async {
      final events = <void>[];
      final sub = refresh.changes(_tecnico).listen(events.add);
      await pumpEventQueue();
      orders.emit([]);
      await pumpEventQueue();

      expect(events, hasLength(2));
      expect(orders.requestedAssignees, ['tec']);
      await sub.cancel();
    });

    test('changes do lojista não emite nada', () async {
      expect(await refresh.changes(_lojista).isEmpty, isTrue);
    });
  });

  group('AskReminderPermission', () {
    late AskReminderPermission ask;

    setUp(() {
      notifications.granted = false;
      ask = AskReminderPermission(settings, notifications);
    });

    test(
      'explica uma vez, para quem recebe lembretes sem a permissão',
      () async {
        expect(await ask.shouldExplain(_tecnico), isTrue);
        expect(await ask.shouldExplain(_gestor), isTrue);
        expect(await ask.shouldExplain(_lojista), isFalse);

        expect(await ask(), isTrue);
        expect(notifications.requestCalls, 1);
        expect(await settings.wasPermissionAsked(), isTrue);
        expect(await ask.shouldExplain(_tecnico), isFalse);
      },
    );

    test(
      'com a permissão ou com a preferência desligada, não explica',
      () async {
        notifications.granted = true;
        expect(await ask.shouldExplain(_tecnico), isFalse);

        notifications.granted = false;
        await settings.setEnabled(false);
        expect(await ask.shouldExplain(_tecnico), isFalse);
      },
    );

    test('"agora não" também marca como perguntado', () async {
      await ask.decline();
      expect(await ask.shouldExplain(_tecnico), isFalse);
      expect(notifications.requestCalls, 0);
    });

    test('negada no sistema devolve false', () async {
      notifications.grantOnRequest = false;
      expect(await ask(), isFalse);
      expect(await ask.isGranted(), isFalse);
    });

    test('erros: não explica, não libera e não acusa negada', () async {
      notifications.permissionError = StateError('plugin');
      expect(await ask.shouldExplain(_tecnico), isFalse);
      expect(await ask(), isFalse);
      expect(await ask.isGranted(), isTrue);

      final broken = AskReminderPermission(
        KeyValueNotificationSettings(_BrokenStore()),
        notifications,
      );
      expect(await broken.shouldExplain(_tecnico), isFalse);
      // Mesmo sem salvar a marca, ainda pede ao sistema.
      notifications.permissionError = null;
      expect(await broken(), isTrue);
    });
  });

  group('relógio do agendador', () {
    final day = DateTime(2026, 12, 1);

    RefreshReminders withoutClock() => RefreshReminders(
      orders,
      GetNotificationsEnabled(settings),
      notifications,
    );

    setUp(() {
      orders = FakeAgendaRepository([agendaItem(id: 'minha', date: day)]);
    });

    test('às 7h30 do dia da ordem, o lembrete das 8h é montado', () async {
      notifications.nowValue = DateTime(2026, 12, 1, 7, 30);

      await withoutClock()(_tecnico);

      expect(
        notifications.scheduled!.map((r) => r.at),
        contains(DateTime(2026, 12, 1, 8)),
      );
    });

    test('às 8h30 do dia da ordem, o lembrete das 8h não é montado', () async {
      notifications.nowValue = DateTime(2026, 12, 1, 8, 30);

      await withoutClock()(_tecnico);

      expect(notifications.scheduled, isEmpty);
    });

    test(
      'o lembrete de teste fica `delay` depois do now() do agendador',
      () async {
        notifications.nowValue = DateTime(2026, 12, 1, 7, 30);

        final at = await ScheduleTestReminder(notifications)(
          'tec',
          delay: const Duration(seconds: 30),
        );

        expect(at, DateTime(2026, 12, 1, 7, 30, 30));
        expect(notifications.tests.single.at, at);
      },
    );
  });

  test('ScheduleTestReminder agenda daqui a 10 s, com id próprio', () async {
    final at = await ScheduleTestReminder(notifications, clock: () => now)(
      'tec',
    );

    expect(at, now.add(const Duration(seconds: 10)));
    expect(notifications.tests.single.id, ReminderIds.test);
    expect(notifications.tests.single.userId, 'tec');
    expect(notifications.tests.single.at, at);
  });

  test('receivesReminders', () {
    expect(receivesReminders(UserRole.tecnico), isTrue);
    expect(receivesReminders(UserRole.gestor), isTrue);
    expect(receivesReminders(UserRole.lojista), isFalse);
  });

  group('ReminderPayload', () {
    const order = OrderReminderTarget(orderId: 'o1', equipmentId: 'e1');

    test('ida e volta levam o id do usuário', () {
      expect(
        ReminderPayload.decode(ReminderPayload.encode(order, 'tec')),
        const OpenedReminder(target: order, userId: 'tec'),
      );
      expect(
        ReminderPayload.decode(
          ReminderPayload.encode(const OverdueOrdersTarget(), 'ges'),
        ),
        const OpenedReminder(target: OverdueOrdersTarget(), userId: 'ges'),
      );
    });

    test('id de usuário com separador sobrevive à ida e volta', () {
      final decoded = ReminderPayload.decode(
        ReminderPayload.encode(order, 'a|b/c'),
      );
      expect(decoded?.userId, 'a|b/c');
      expect(decoded?.target, order);
    });

    test('id de usuário com codificação inválida descarta o payload', () {
      expect(ReminderPayload.decode('user|%|overdue'), isNull);
      expect(ReminderPayload.decode('user|%zz|overdue'), isNull);
      expect(ReminderPayload.decode('user|%zz|order|o1|e1'), isNull);
    });

    test('payload antigo, sem id de usuário, vem sem dono', () {
      expect(
        ReminderPayload.decode('order|o1|e1'),
        const OpenedReminder(target: order, userId: null),
      );
      expect(
        ReminderPayload.decode('overdue'),
        const OpenedReminder(target: OverdueOrdersTarget(), userId: null),
      );
    });

    test('texto desconhecido vira nulo', () {
      expect(ReminderPayload.decode(null), isNull);
      expect(ReminderPayload.decode(''), isNull);
      expect(ReminderPayload.decode('order|o1'), isNull);
      expect(ReminderPayload.decode('order||e1'), isNull);
      expect(ReminderPayload.decode('outra|a|b'), isNull);
      expect(ReminderPayload.decode('user||overdue'), isNull);
      expect(ReminderPayload.decode('user|tec|outra'), isNull);
    });
  });

  test('DisabledReminderScheduler não faz nada e não pede permissão', () async {
    const disabled = DisabledReminderScheduler();
    await disabled.replaceAll(const []);
    await disabled.cancelAll();
    await disabled.scheduleTest(
      Reminder(
        id: 1,
        title: 't',
        body: 'b',
        at: now,
        target: const OverdueOrdersTarget(),
        userId: 'tec',
      ),
    );
    expect(await disabled.opened.isEmpty, isTrue);
    expect(await disabled.takeLaunchTarget(), isNull);
    expect(await disabled.isGranted(), isTrue);
    expect(await disabled.request(), isTrue);
  });
}
