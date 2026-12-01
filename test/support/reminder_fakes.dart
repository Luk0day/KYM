import 'dart:async';

import 'package:kym/modules/orders/domain/entities/agenda_item.dart';
import 'package:kym/modules/orders/domain/entities/maintenance_order.dart';
import 'package:kym/modules/orders/domain/repositories/order_repository.dart';
import 'package:kym/modules/reminders/domain/entities/reminder.dart';
import 'package:kym/modules/reminders/domain/services/reminder_scheduler.dart';

AgendaItem agendaItem({
  required String id,
  DateTime? date,
  String? assignedTo = 'tec',
  OrderStatus status = OrderStatus.agendada,
  OrderType type = OrderType.preventiva,
  String equipment = 'Freezer 3',
  String store = 'Loja Centro',
}) {
  final created = DateTime(2026, 11, 1);
  return AgendaItem(
    order: MaintenanceOrder(
      id: id,
      equipmentId: 'eq-$id',
      storeId: 'st-$id',
      type: type,
      status: status,
      scheduledFor: date,
      assignedTo: assignedTo,
      createdAt: created,
      updatedAt: created,
    ),
    equipmentName: equipment,
    storeName: store,
  );
}

/// Agenda controlável: [emit] publica uma lista nova para quem escuta.
class FakeAgendaRepository implements OrderRepository {
  FakeAgendaRepository([List<AgendaItem> items = const []]) : _items = items;

  List<AgendaItem> _items;
  final _changes = StreamController<void>.broadcast();
  final List<String?> requestedAssignees = [];
  Object? error;

  void emit(List<AgendaItem> items) {
    _items = items;
    _changes.add(null);
  }

  @override
  Stream<List<AgendaItem>> watchAgenda({String? assignedTo}) {
    requestedAssignees.add(assignedTo);
    if (error case final e?) return Stream.error(e);
    List<AgendaItem> visible() => [
      for (final item in _items)
        if (assignedTo == null || item.order.assignedTo == assignedTo) item,
    ];
    StreamSubscription<void>? changes;
    late final StreamController<List<AgendaItem>> controller;
    controller = StreamController<List<AgendaItem>>(
      onListen: () {
        controller.add(visible());
        changes = _changes.stream.listen((_) => controller.add(visible()));
      },
      onCancel: () => changes?.cancel(),
    );
    return controller.stream;
  }

  Future<void> close() => _changes.close();

  @override
  Stream<List<MaintenanceOrder>> watchAll() => throw UnimplementedError();

  @override
  Stream<List<MaintenanceOrder>> watchByStore(String storeId) =>
      throw UnimplementedError();

  @override
  Stream<List<MaintenanceOrder>> watchByEquipment(String equipmentId) =>
      throw UnimplementedError();

  @override
  Stream<MaintenanceOrder?> watchById(String id) => throw UnimplementedError();

  @override
  Future<MaintenanceOrder?> findById(String id) => throw UnimplementedError();

  @override
  Future<MaintenanceOrder> create(NewOrder order) => throw UnimplementedError();
}

/// Registra o que foi agendado e simula a permissão e os toques.
class FakeReminderNotifications implements ReminderNotifications {
  List<Reminder>? scheduled;
  int replaceCalls = 0;
  int cancelAllCalls = 0;
  final List<Reminder> tests = [];
  bool granted = true;
  bool grantOnRequest = true;
  int requestCalls = 0;
  Object? error;
  Object? permissionError;
  ReminderTarget? launchTarget;

  /// Dono do [launchTarget]; nulo imita um payload antigo, sem usuário.
  String? launchUserId;
  Completer<void>? gate;

  /// O "agora" do agendador; sem valor, usa o relógio do aparelho.
  DateTime? nowValue;

  final _opened = StreamController<OpenedReminder>.broadcast();

  void tap(ReminderTarget target, {String? userId}) =>
      _opened.add(OpenedReminder(target: target, userId: userId));

  @override
  Future<void> replaceAll(List<Reminder> reminders) async {
    replaceCalls++;
    if (gate case final g?) await g.future;
    if (error case final e?) throw e;
    scheduled = reminders;
  }

  @override
  Future<void> cancelAll() async {
    cancelAllCalls++;
    if (error case final e?) throw e;
    scheduled = const [];
  }

  @override
  Future<void> scheduleTest(Reminder reminder) async {
    if (error case final e?) throw e;
    tests.add(reminder);
  }

  @override
  Future<DateTime> now() async => nowValue ?? DateTime.now();

  @override
  Stream<OpenedReminder> get opened => _opened.stream;

  @override
  Future<OpenedReminder?> takeLaunchTarget() async {
    if (error case final e?) throw e;
    final target = launchTarget;
    launchTarget = null;
    return target == null
        ? null
        : OpenedReminder(target: target, userId: launchUserId);
  }

  @override
  Future<bool> isGranted() async {
    if (permissionError case final e?) throw e;
    return granted;
  }

  @override
  Future<bool> request() async {
    requestCalls++;
    if (permissionError case final e?) throw e;
    granted = grantOnRequest;
    return granted;
  }

  Future<void> close() => _opened.close();
}
