import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/theme/app_theme.dart';
import 'package:kym/modules/auth/domain/entities/user_role.dart';
import 'package:kym/modules/equipment/domain/entities/equipment.dart';
import 'package:kym/modules/equipment/domain/usecases/watch_equipment_detail.dart';
import 'package:kym/modules/equipment/presenter/controllers/equipment_detail_controller.dart';
import 'package:kym/modules/equipment/presenter/pages/equipment_detail_page.dart';
import 'package:kym/modules/orders/domain/entities/maintenance_order.dart';
import 'package:kym/modules/orders/domain/usecases/duplicate_preventive.dart';
import 'package:kym/modules/orders/domain/usecases/schedule_preventive.dart';
import 'package:kym/modules/orders/presenter/controllers/schedule_preventive_controller.dart';
import 'package:kym/modules/orders/presenter/utils/schedule_messages.dart';
import 'package:kym/modules/orders/presenter/widgets/schedule_preventive_sheet.dart';
import 'package:kym/modules/technicians/domain/entities/technician.dart';
import 'package:kym/modules/technicians/domain/errors/technician_failure.dart';
import 'package:kym/modules/technicians/domain/usecases/list_store_technicians.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/equipment_fakes.dart';
import '../../support/schedule_fakes.dart';

void main() {
  setUpAll(registerScheduleFallbacks);

  late MockOrderRepository orders;
  late FakeEquipmentRepository equipment;
  late FakeStoreRepository stores;
  late QueuedTechnicianRepository technicians;
  MaintenanceOrder? result;

  setUp(() {
    orders = MockOrderRepository();
    stubCreate(orders);
    equipment = _ImmediateEquipmentRepository([
      equipmentFixture(name: 'Câmara fria', serialNumber: 'CF-01'),
    ]);
    stores = FakeStoreRepository([storeFixture()]);
    technicians = QueuedTechnicianRepository([
      [lucas, marina],
    ]);
    result = null;
  });

  SchedulePreventiveController controllerFor(ScheduleRequest request) {
    final schedule = SchedulePreventive(orders, equipment, clock: () => today);
    return SchedulePreventiveController(
      schedule: schedule,
      duplicate: DuplicatePreventive(orders, schedule),
      listTechnicians: ListStoreTechnicians(technicians),
      stores: stores,
      equipment: equipment,
      user: gestor,
      request: request,
      clock: () => today,
    );
  }

  Future<void> open(
    WidgetTester t, {
    ScheduleRequest request = const ScheduleFromEquipment('e1'),
    double textScale = 1,
  }) async {
    await t.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        locale: const Locale('pt', 'BR'),
        supportedLocales: const [Locale('pt', 'BR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async =>
                    result = await showSchedulePreventiveSheet(
                      context,
                      createController: () => controllerFor(request),
                    ),
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Abrir'));
    await t.pumpAndSettle();
  }

  Future<void> pickDecember3(WidgetTester t) async {
    await t.tap(find.bySemanticsLabel(RegExp('^Data:')));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Próximo mês'));
    await t.pumpAndSettle();
    await t.tap(find.text('3'));
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
  }

  testWidgets('agenda pelo equipamento e devolve a ordem', (t) async {
    await open(t);

    expect(find.text('Agendar preventiva'), findsNWidgets(2));
    expect(find.text('Câmara fria · CF-01'), findsOneWidget);
    expect(find.text('Atribuídos à Loja Centro'), findsOneWidget);
    expect(find.text('Escolher data'), findsOneWidget);
    expect(find.text('08:00'), findsOneWidget);

    await t.tap(find.text('Marina Souza'));
    await pickDecember3(t);
    expect(find.text('Qui, 03/12/2026'), findsOneWidget);
    await t.enterText(find.byType(TextFormField), 'Limpeza dos filtros');
    await t.tap(find.widgetWithText(FilledButton, 'Agendar preventiva'));
    await t.pumpAndSettle();

    expect(find.byType(SchedulePreventiveSheet), findsNothing);
    expect(result?.assignedTo, 'tec-2');
    expect(result?.scheduledFor, DateTime(2026, 12, 3, 8));
    expect(result?.description, 'Limpeza dos filtros');
  });

  testWidgets('sem técnico mostra o motivo e não fecha', (t) async {
    await open(t);
    await pickDecember3(t);
    await t.tap(find.widgetWithText(FilledButton, 'Agendar preventiva'));
    await t.pumpAndSettle();

    expect(find.text('Escolha o técnico.'), findsOneWidget);
    expect(find.byType(SchedulePreventiveSheet), findsOneWidget);
    verifyNever(() => orders.create(any()));
  });

  testWidgets('muda o horário pelo relógio', (t) async {
    await open(t);
    await t.tap(find.bySemanticsLabel(RegExp('^Horário:')));
    await t.pumpAndSettle();
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();

    expect(find.text('08:00'), findsOneWidget);
  });

  testWidgets('sem internet avisa e tenta de novo', (t) async {
    technicians.responses
      ..clear()
      ..addAll([
        const TechnicianFailure(TechnicianFailureType.network),
        [lucas],
      ]);
    await open(t);

    expect(find.text(techniciansOfflineTitle), findsOneWidget);
    expect(find.text(techniciansOfflineMessage), findsOneWidget);
    await t.tap(find.text('Tentar de novo'));
    await t.pumpAndSettle();

    expect(find.text('Lucas Gomes'), findsOneWidget);
  });

  testWidgets('erro do servidor e loja sem técnicos', (t) async {
    technicians.responses
      ..clear()
      ..addAll([
        const TechnicianFailure(TechnicianFailureType.server),
        <Technician>[],
      ]);
    await open(t);
    expect(find.text(techniciansErrorMessage), findsOneWidget);

    await t.tap(find.text('Tentar de novo'));
    await t.pumpAndSettle();
    expect(find.text(techniciansEmptyMessage), findsOneWidget);
  });

  testWidgets('equipamento fora do aparelho fecha pelo botão', (t) async {
    await open(t, request: const ScheduleFromEquipment('sumiu'));

    expect(find.text(scheduleEquipmentMissingMessage), findsOneWidget);
    await t.tap(find.widgetWithText(OutlinedButton, 'Fechar'));
    await t.pumpAndSettle();
    expect(find.byType(SchedulePreventiveSheet), findsNothing);
  });

  testWidgets('pela agenda escolhe loja e equipamento', (t) async {
    await open(t, request: const ScheduleFromAgenda());

    expect(find.text('Escolha a loja e o equipamento'), findsOneWidget);
    expect(find.text('Escolha a loja para ver os técnicos.'), findsOneWidget);
    expect(find.text('Escolha a loja primeiro'), findsOneWidget);

    await t.tap(find.byType(DropdownButtonFormField<String>).first);
    await t.pumpAndSettle();
    await t.tap(find.text('Loja Centro').last);
    await t.pumpAndSettle();
    await t.tap(find.byType(DropdownButtonFormField<String>).last);
    await t.pumpAndSettle();
    await t.tap(find.text('Câmara fria · CF-01').last);
    await t.pumpAndSettle();

    expect(find.text('Lucas Gomes'), findsOneWidget);
  });

  testWidgets('duplicar mostra o título e a descrição original', (t) async {
    final source = orderFixture(
      id: 'origem',
      description: 'Troca do filtro',
      assignedTo: 'tec-1',
      scheduledFor: DateTime(2026, 9, 1, 10),
    );
    when(() => orders.findById('origem')).thenAnswer((_) async => source);
    await open(t, request: DuplicateOrder(source));

    expect(find.text('Duplicar preventiva'), findsNWidgets(2));
    expect(find.text('Troca do filtro'), findsOneWidget);
    expect(find.text('10:00'), findsOneWidget);
  });

  testWidgets('fecha pelo X sem devolver nada', (t) async {
    await open(t);
    await t.tap(find.byTooltip('Fechar'));
    await t.pumpAndSettle();

    expect(find.byType(SchedulePreventiveSheet), findsNothing);
    expect(result, isNull);
  });

  testWidgets('fonte em 200% não quebra o layout', (t) async {
    await open(t, textScale: 2);

    expect(t.takeException(), isNull);
    expect(find.text('Lucas Gomes'), findsOneWidget);
  });

  testWidgets('acessibilidade: toque, rótulos e contraste', (t) async {
    final handle = t.ensureSemantics();
    await open(t);
    await t.tap(find.text('Lucas Gomes'));
    await t.pumpAndSettle();

    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(t, meetsGuideline(textContrastGuideline));
    expect(
      t.getSemantics(find.bySemanticsLabel('Lucas Gomes')),
      matchesSemantics(
        label: 'Lucas Gomes',
        isButton: true,
        hasSelectedState: true,
        isSelected: true,
        isInMutuallyExclusiveGroup: true,
        hasTapAction: true,
        isFocusable: true,
        hasFocusAction: true,
      ),
    );
    handle.dispose();
  });

  group('Detalhes do equipamento do gestor', () {
    Future<EquipmentDetailController> pumpDetail(
      WidgetTester t, {
      required UserRole role,
      VoidCallback? onSchedule,
      ValueChanged<MaintenanceOrder>? onDuplicate,
    }) async {
      await t.binding.setSurfaceSize(const Size(400, 1400));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final controller = EquipmentDetailController(
        WatchEquipmentDetail(
          FakeEquipmentRepository([equipmentFixture()]),
          FakeStoreRepository([storeFixture()]),
          FakeOrderRepository([
            orderFixture(
              id: 'prev',
              status: OrderStatus.concluida,
              completedAt: DateTime(2026, 10, 12),
            ),
            orderFixture(
              id: 'corr',
              type: OrderType.corretiva,
              status: OrderStatus.concluida,
              completedAt: DateTime(2026, 8, 28),
            ),
          ]),
        ),
      );
      addTearDown(controller.dispose);
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: EquipmentDetailPage(
            equipmentId: 'e1',
            controller: controller,
            role: role,
            onBack: () {},
            onSchedulePreventive: onSchedule,
            onDuplicatePreventive: onDuplicate,
          ),
        ),
      );
      await t.pumpAndSettle();
      return controller;
    }

    testWidgets('agenda e duplica só a preventiva', (t) async {
      var scheduled = 0;
      final duplicated = <String>[];
      await pumpDetail(
        t,
        role: UserRole.gestor,
        onSchedule: () => scheduled++,
        onDuplicate: (order) => duplicated.add(order.id),
      );

      expect(find.text('Duplicar'), findsOneWidget);
      await t.tap(find.text('Agendar preventiva'));
      await t.tap(find.text('Duplicar'));

      expect(scheduled, 1);
      expect(duplicated, ['prev']);
      expect(
        find.widgetWithText(OutlinedButton, 'Abrir chamado corretivo'),
        findsOneWidget,
      );
    });

    testWidgets('técnico não vê agendar nem duplicar', (t) async {
      await pumpDetail(
        t,
        role: UserRole.tecnico,
        onSchedule: () {},
        onDuplicate: (_) {},
      );

      expect(find.text('Agendar preventiva'), findsNothing);
      expect(
        find.widgetWithText(FilledButton, 'Abrir chamado corretivo'),
        findsOneWidget,
      );
    });

    testWidgets('acessibilidade do Duplicar', (t) async {
      final handle = t.ensureSemantics();
      await pumpDetail(
        t,
        role: UserRole.gestor,
        onSchedule: () {},
        onDuplicate: (_) {},
      );

      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      expect(
        find.bySemanticsLabel('Duplicar preventiva de 12/10/2026'),
        findsOneWidget,
      );
      handle.dispose();
    });
  });
}

/// O `FakeEquipmentRepository` cancela a stream por um Future que só termina
/// no laço de eventos real, que o teste de widget não roda; aqui a lista da
/// loja sai num `Stream.value`, como o Drift entrega a primeira leitura.
class _ImmediateEquipmentRepository extends FakeEquipmentRepository {
  _ImmediateEquipmentRepository(this.items) : super(items);

  final List<Equipment> items;

  @override
  Stream<List<Equipment>> watchByStore(String storeId) =>
      Stream.value(items.where((e) => e.storeId == storeId).toList());
}
