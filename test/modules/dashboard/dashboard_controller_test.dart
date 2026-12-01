import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kym/modules/agenda/domain/entities/agenda_filter.dart';
import 'package:kym/modules/agenda/domain/usecases/build_agenda.dart';
import 'package:kym/modules/agenda/domain/usecases/watch_agenda.dart';
import 'package:kym/modules/auth/domain/entities/authenticated_user.dart';
import 'package:kym/modules/auth/domain/entities/user_role.dart';
import 'package:kym/modules/dashboard/domain/entities/dashboard_summary.dart';
import 'package:kym/modules/dashboard/domain/usecases/build_dashboard.dart';
import 'package:kym/modules/dashboard/domain/usecases/build_done_by_week.dart';
import 'package:kym/modules/dashboard/presenter/controllers/dashboard_controller.dart';
import 'package:kym/modules/orders/domain/entities/agenda_item.dart';
import 'package:kym/modules/orders/domain/entities/maintenance_order.dart';
import 'package:kym/modules/orders/domain/repositories/order_repository.dart';
import 'package:mocktail/mocktail.dart';

class _MockOrderRepository extends Mock implements OrderRepository {}

final _now = DateTime(2026, 11, 15, 10);
var _clock = _now;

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

AgendaItem _item(String name, DateTime date) => AgendaItem(
  equipmentName: name,
  storeName: 'Loja Centro',
  order: MaintenanceOrder(
    id: name,
    equipmentId: 'eq',
    storeId: 'loja',
    type: OrderType.preventiva,
    status: OrderStatus.agendada,
    scheduledFor: date,
    assignedTo: 'tec',
    createdAt: _now,
    updatedAt: _now,
  ),
);

void main() {
  late _MockOrderRepository repository;
  late StreamController<List<AgendaItem>> items;

  DashboardController create({AuthenticatedUser user = _tecnico}) =>
      DashboardController(
        WatchAgenda(repository),
        BuildDashboard(BuildAgenda()),
        BuildDoneByWeek(),
        user,
        clock: () => _clock,
      );

  setUp(() {
    _clock = _now;
    repository = _MockOrderRepository();
    items = StreamController<List<AgendaItem>>.broadcast();
    when(() => repository.watchAgenda(assignedTo: any(named: 'assignedTo')))
        .thenAnswer((_) => items.stream);
  });

  tearDown(() => items.close());

  test('começa carregando e com tudo zerado', () {
    final controller = create();

    expect(controller.status, DashboardStatus.loading);
    expect(controller.summary.pending, 0);
    expect(controller.summary.upcoming, isEmpty);
    controller.dispose();
  });

  test('técnico conta só as ordens atribuídas a ele', () {
    create().start();

    verify(() => repository.watchAgenda(assignedTo: 'tec')).called(1);
  });

  test('gestor conta todas as ordens', () {
    create(user: _gestor).start();

    verify(() => repository.watchAgenda(assignedTo: null)).called(1);
  });

  test('os contadores mudam quando chegam novos dados', () async {
    final controller = create()..start();
    var notifications = 0;
    controller.addListener(() => notifications++);

    items.add([_item('Freezer', DateTime(2026, 11, 16))]);
    await pumpEventQueue();

    expect(controller.status, DashboardStatus.ready);
    expect(controller.summary.pending, 1);

    items.add([
      _item('Freezer', DateTime(2026, 11, 16)),
      _item('Câmara fria', DateTime(2026, 11, 10)),
    ]);
    await pumpEventQueue();

    expect(controller.summary.pending, 1);
    expect(controller.summary.overdue, 1);
    expect(notifications, 2);
    controller.dispose();
  });

  test('a pendente vira atrasada na virada do dia sem novos dados', () async {
    final controller = create()..start();
    items.add([_item('Freezer', DateTime(2026, 11, 15, 14))]);
    await pumpEventQueue();

    expect(controller.summary.pending, 1);

    _clock = DateTime(2026, 11, 16, 8);

    expect(controller.summary.pending, 0);
    expect(controller.summary.overdue, 1);
    controller.dispose();
  });

  test('erro na leitura mostra o estado de erro', () async {
    final controller = create()..start();

    items.addError(Exception('banco indisponível'));
    await pumpEventQueue();

    expect(controller.status, DashboardStatus.error);
    controller.dispose();
  });

  test('tentar de novo volta a carregar e assina outra vez', () async {
    final controller = create()..start();
    items.addError(Exception('banco indisponível'));
    await pumpEventQueue();

    controller.start();

    expect(controller.status, DashboardStatus.loading);
    verify(() => repository.watchAgenda(assignedTo: 'tec')).called(2);

    items.add(const []);
    await pumpEventQueue();

    expect(controller.status, DashboardStatus.ready);
    controller.dispose();
  });

  test('o filtro do cartão usa o dia do relógio', () async {
    final controller = create()..start();
    items.add([_item('Freezer', DateTime(2026, 11, 20))]);
    await pumpEventQueue();

    final filter = controller.agendaFilterFor(DashboardCounter.pendentes);

    expect(filter.situation, AgendaSituationFilter.pendentes);
    expect(filter.start, DateTime(2026, 11, 15));
    expect(filter.end, DateTime(2026, 11, 20));
    controller.dispose();
  });

  test('depois de descartado, novos dados não notificam', () async {
    final controller = create()..start();
    controller.dispose();

    items.add([_item('Freezer', DateTime(2026, 11, 16))]);
    await pumpEventQueue();

    expect(controller.status, DashboardStatus.loading);
  });

  test('recarregar com dados mantém os números na tela', () async {
    final controller = create()..start();
    items.add([_item('Freezer', DateTime(2026, 11, 16))]);
    await pumpEventQueue();

    controller.refresh();

    expect(controller.status, DashboardStatus.ready);
    expect(controller.summary.pending, 1);
    verify(() => repository.watchAgenda(assignedTo: 'tec')).called(2);
    controller.dispose();
  });

  test('recarregar depois de um erro volta a carregar', () async {
    final controller = create()..start();
    items.addError(Exception('banco indisponível'));
    await pumpEventQueue();

    controller.refresh();

    expect(controller.status, DashboardStatus.loading);
    controller.dispose();
  });

  test('now segue o relógio injetado', () {
    final controller = create();

    expect(controller.now, _now);
    controller.dispose();
  });

  test('gráficos aparecem para o gestor e não para o técnico', () {
    final gestor = create(user: _gestor);
    final tecnico = create();

    expect(gestor.showsCharts, isTrue);
    expect(tecnico.showsCharts, isFalse);
    gestor.dispose();
    tecnico.dispose();
  });

  test('concluídas por semana vêm dos dados recebidos', () async {
    final controller = create(user: _gestor)..start();
    items.add([
      _item('Freezer', DateTime(2026, 11, 10)),
      AgendaItem(
        equipmentName: 'Câmara fria',
        storeName: 'Loja Centro',
        order: MaintenanceOrder(
          id: 'camara',
          equipmentId: 'eq',
          storeId: 'loja',
          type: OrderType.corretiva,
          status: OrderStatus.concluida,
          scheduledFor: DateTime(2026, 11, 12),
          createdAt: _now,
          updatedAt: _now,
        ),
      ),
    ]);
    await pumpEventQueue();

    final weeks = controller.doneByWeek;

    expect(weeks, hasLength(8));
    expect(weeks.last.weekStart, DateTime(2026, 11, 9));
    expect(weeks.last.corrective, 1);
    expect(weeks.last.preventive, 0);
    controller.dispose();
  });
}
