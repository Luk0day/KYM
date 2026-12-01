import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/storage/key_value_store.dart';
import 'package:kym/modules/auth/domain/entities/authenticated_user.dart';
import 'package:kym/modules/auth/domain/entities/user_role.dart';
import 'package:kym/modules/auth/domain/usecases/get_current_user.dart';
import 'package:kym/modules/auth/domain/usecases/sign_out.dart';
import 'package:kym/modules/auth/infra/datasources/fake_auth_datasource.dart';
import 'package:kym/modules/auth/infra/repositories/auth_repository_impl.dart';
import 'package:kym/modules/auth/presenter/controllers/session_controller.dart';
import 'package:kym/modules/profile/domain/usecases/notification_preference.dart';
import 'package:kym/modules/profile/infra/services/key_value_notification_settings.dart';
import 'package:kym/modules/reminders/domain/entities/reminder.dart';
import 'package:kym/modules/reminders/domain/usecases/reminder_usecases.dart';
import 'package:kym/modules/reminders/presenter/controllers/reminders_coordinator.dart';

import '../../support/reminder_fakes.dart';

const _tecnico = AuthenticatedUser(
  id: 'tec',
  email: 'tecnico@kym.test',
  role: UserRole.tecnico,
);
const _outro = AuthenticatedUser(
  id: 'tec2',
  email: 'outro@kym.test',
  role: UserRole.tecnico,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeAgendaRepository orders;
  late FakeReminderNotifications notifications;
  late SessionController session;
  late RemindersCoordinator coordinator;
  late List<ReminderTarget> opened;

  void opener(ReminderTarget target) => opened.add(target);

  setUp(() {
    orders = FakeAgendaRepository([
      agendaItem(id: 'minha', date: DateTime(2099, 1, 10)),
      agendaItem(id: 'dele', date: DateTime(2099, 1, 10), assignedTo: 'tec2'),
    ]);
    notifications = FakeReminderNotifications();
    final repository = AuthRepositoryImpl(
      FakeAuthDataSource(latency: Duration.zero),
    );
    session = SessionController(
      GetCurrentUser(repository),
      SignOut(repository),
    );
    coordinator = RemindersCoordinator(
      session,
      RefreshReminders(
        orders,
        GetNotificationsEnabled(
          KeyValueNotificationSettings(InMemoryKeyValueStore()),
        ),
        notifications,
      ),
      notifications,
    );
    opened = [];
  });

  tearDown(() async {
    coordinator.dispose();
    await orders.close();
    await notifications.close();
  });

  Set<String> scheduledOrders() => {
    for (final r in notifications.scheduled ?? const <Reminder>[])
      (r.target as OrderReminderTarget).orderId,
  };

  test('com sessão: agenda ao ligar e a cada mudança das ordens', () async {
    session.start(_tecnico);
    coordinator
      ..start()
      ..start();
    await pumpEventQueue();

    expect(scheduledOrders(), {'minha'});
    final calls = notifications.replaceCalls;

    orders.emit([agendaItem(id: 'nova', date: DateTime(2099, 2, 1))]);
    await pumpEventQueue();

    expect(notifications.replaceCalls, greaterThan(calls));
    expect(scheduledOrders(), {'nova'});
  });

  test('logout cancela tudo; outro login agenda as ordens dele', () async {
    session.start(_tecnico);
    coordinator.start();
    await pumpEventQueue();

    await session.signOut();
    await pumpEventQueue();
    expect(notifications.cancelAllCalls, greaterThan(0));
    expect(notifications.scheduled, isEmpty);

    session.start(_outro);
    await pumpEventQueue();
    expect(scheduledOrders(), {'dele'});
  });

  test('reagendamentos pedidos durante um em andamento viram um só', () async {
    session.start(_tecnico);
    coordinator.start();
    await pumpEventQueue();
    final before = notifications.replaceCalls;

    notifications.gate = Completer<void>();
    final first = coordinator.refresh();
    await pumpEventQueue();
    final second = coordinator.refresh();
    final third = coordinator.refresh();
    expect(identical(second, third), isTrue);

    notifications.gate!.complete();
    notifications.gate = null;
    await Future.wait([first, second, third]);

    expect(notifications.replaceCalls, before + 2);
  });

  test('erro ao reagendar não escapa', () async {
    session.start(_tecnico);
    notifications.error = StateError('plugin');
    coordinator.start();
    await expectLater(coordinator.refresh(), completes);
  });

  test('voltar ao primeiro plano reagenda', () async {
    session.start(_tecnico);
    coordinator.start();
    await pumpEventQueue();
    final before = notifications.replaceCalls;

    coordinator.didChangeAppLifecycleState(AppLifecycleState.paused);
    coordinator.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await pumpEventQueue();

    expect(notifications.replaceCalls, before + 1);
  });

  group('toques', () {
    const target = OrderReminderTarget(orderId: 'o1', equipmentId: 'e1');

    test('com a casca aberta, navega na hora', () async {
      session.start(_tecnico);
      coordinator
        ..start()
        ..attach(opener);

      notifications.tap(target, userId: 'tec');
      await pumpEventQueue();

      expect(opened, [target]);
    });

    test('sem a casca, guarda até ela aparecer', () async {
      session.start(_tecnico);
      coordinator.start();

      notifications.tap(target, userId: 'tec');
      await pumpEventQueue();
      expect(opened, isEmpty);

      coordinator.attach(opener);
      expect(opened, [target]);

      coordinator.detach(opener);
      notifications.tap(const OverdueOrdersTarget(), userId: 'tec');
      await pumpEventQueue();
      expect(opened, [target]);
    });

    test('sem sessão, o toque guardado é descartado no logout', () async {
      session.start(_tecnico);
      coordinator.start();
      notifications.tap(target, userId: 'tec');
      await pumpEventQueue();

      await session.signOut();
      session.start(_outro);
      coordinator.attach(opener);

      expect(opened, isEmpty);
    });

    test('abre o lembrete que iniciou o app', () async {
      session.start(_tecnico);
      notifications.launchTarget = const OverdueOrdersTarget();
      notifications.launchUserId = 'tec';
      coordinator
        ..start()
        ..attach(opener);

      await coordinator.openLaunchTarget();
      await coordinator.openLaunchTarget();

      expect(opened, [const OverdueOrdersTarget()]);
    });

    test('toque de lembrete de outro usuário é descartado', () async {
      session.start(_tecnico);
      coordinator
        ..start()
        ..attach(opener);

      notifications.tap(target, userId: 'tec2');
      await pumpEventQueue();

      expect(opened, isEmpty);
    });

    test('toque de payload sem id de usuário é descartado', () async {
      session.start(_tecnico);
      coordinator
        ..start()
        ..attach(opener);

      notifications.tap(target);
      await pumpEventQueue();

      expect(opened, isEmpty);
    });

    test('toque adiado só abre se o dono for quem logou', () async {
      // Sem sessão ainda: o toque fica guardado; a checagem é na hora de abrir.
      coordinator.start();
      notifications.tap(target, userId: 'tec2');
      await pumpEventQueue();
      session.start(_tecnico);
      coordinator.attach(opener);
      await pumpEventQueue();

      expect(opened, isEmpty);
    });

    test('toque adiado do dono abre quando a casca aparece', () async {
      coordinator.start();
      notifications.tap(target, userId: 'tec');
      await pumpEventQueue();
      session.start(_tecnico);
      coordinator.attach(opener);

      expect(opened, [target]);
    });

    test('lembrete de abertura de outro usuário é descartado', () async {
      session.start(_tecnico);
      notifications
        ..launchTarget = const OverdueOrdersTarget()
        ..launchUserId = 'tec2';
      coordinator
        ..start()
        ..attach(opener);

      await coordinator.openLaunchTarget();

      expect(opened, isEmpty);
    });

    test('lembrete de abertura sem id de usuário é descartado', () async {
      session.start(_tecnico);
      notifications.launchTarget = const OverdueOrdersTarget();
      coordinator
        ..start()
        ..attach(opener);

      await coordinator.openLaunchTarget();

      expect(opened, isEmpty);
    });

    test('erro ao ler o lembrete de abertura não escapa', () async {
      notifications.error = StateError('plugin');
      await expectLater(coordinator.openLaunchTarget(), completes);
      expect(opened, isEmpty);
    });
  });

  test('dispose sem start não faz nada', () {
    expect(coordinator.dispose, returnsNormally);
  });
}
