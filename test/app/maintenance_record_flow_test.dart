import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/app.dart';
import 'package:kym/app/app_module.dart';
import 'package:kym/app/database/app_database.dart';
import 'package:kym/app/database/seed/fake_data_seeder.dart';
import 'package:kym/modules/agenda/presenter/pages/agenda_page.dart';
import 'package:kym/modules/auth/infra/datasources/fake_auth_datasource.dart';
import 'package:kym/modules/home/home_routes.dart';
import 'package:kym/modules/orders/domain/rules/maintenance_record_rules.dart';
import 'package:kym/modules/orders/domain/services/checklist_templates.dart';
import 'package:kym/modules/orders/presenter/pages/maintenance_record_page.dart';

/// Ordens do seed: a próxima vistoria do técnico (a agendada mais antiga), a
/// de outro dia e uma concluída.
const _next = '00000000-0000-4000-8000-0000000000f4';
const _other = '00000000-0000-4000-8000-0000000000f2';
const _done = '00000000-0000-4000-8000-0000000000f3';

Future<void> _startApp(
  WidgetTester tester,
  AppDatabase db,
  String email,
) async {
  await tester.pumpWidget(
    ModularApp(
      module: AppModule(
        authDataSourceFactory: () => FakeAuthDataSource(latency: Duration.zero),
        databaseFactory: () => db,
      ),
      child: const KymApp(),
    ),
  );
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextFormField).at(0), email);
  await tester.enterText(find.byType(TextFormField).at(1), 'kym12345');
  await tester.tap(find.byType(FilledButton));
  await tester.pumpAndSettle();
}

Future<AppDatabase> _openApp(WidgetTester tester, String email) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  await tester.runAsync(() => FakeDataSeeder(db).seedIfEmpty());
  await _startApp(tester, db, email);
  return db;
}

Future<void> _closeApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(Duration.zero);
}

/// Agenda → botão de próxima vistoria → registro.
Future<void> _openNextVisit(WidgetTester tester) async {
  await tester.tap(find.text('Agenda'));
  await tester.pumpAndSettle();
  final button = find.textContaining('vistoria');
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
  expect(find.byType(MaintenanceRecordPage), findsOneWidget);
}

Future<void> _pushRecord(WidgetTester tester, String orderId) async {
  tester
      .element(find.byType(Scaffold).first)
      .pushNamed(HomeRoutes.registro(orderId))
      .ignore();
  await tester.pumpAndSettle();
}

Future<void> _back(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel(RegExp('^Voltar para ')).last);
  await tester.pumpAndSettle();
}

Finder _item(String description) =>
    find.widgetWithText(CheckboxListTile, description);

Future<List<OutboxEntry>> _queue(WidgetTester tester, AppDatabase db) async =>
    (await tester.runAsync(db.outboxDao.listPending))!;

void main() {
  final items = GenericChecklistTemplates.preventive;

  testWidgets('abrir a ordem a inicia e cria o checklist do modelo', (
    tester,
  ) async {
    final db = await _openApp(tester, 'tecnico@kym.test');
    await _openNextVisit(tester);

    expect(find.text('Balcão Refrigerado'), findsOneWidget);
    expect(find.text('Loja Centro'), findsOneWidget);
    expect(find.text('0 de ${items.length}'), findsOneWidget);
    for (final description in items) {
      expect(_item(description), findsOneWidget);
    }

    final order = (await tester.runAsync(
      () => db.maintenanceOrdersDao.findById(_next),
    ))!;
    expect(order.status, OrderStatus.emAndamento);
    expect(order.startedAt, isNotNull);
    final queue = await _queue(tester, db);
    expect(queue.first.entity, OutboxEntity.maintenanceOrder);
    expect(jsonDecode(queue.first.payload)['status'], 'em_andamento');
    expect(
      queue.where((e) => e.entity == OutboxEntity.checklistItem),
      hasLength(items.length),
    );

    // Botão de concluir desabilitado, explicando o que falta.
    final conclude = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, concludeLabel),
    );
    expect(conclude.onPressed, isNull);
    expect(find.text('Adicione ao menos uma foto do serviço.'), findsOneWidget);
    await _closeApp(tester);
  });

  testWidgets(
    'marcar e escrever salvam no aparelho; a fila só recebe ao sair',
    (tester) async {
      final db = await _openApp(tester, 'tecnico@kym.test');
      await _openNextVisit(tester);
      final started = (await _queue(tester, db)).length;

      await tester.tap(_item(items[0]));
      await tester.pumpAndSettle();
      await tester.tap(_item(items[2]));
      await tester.pumpAndSettle();
      expect(find.text('2 de ${items.length}'), findsOneWidget);

      await tester.enterText(
        find.byType(TextFormField),
        'Dreno sem acesso, não se aplica.',
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      // Observação conta no lugar do checklist incompleto.
      expect(
        find.textContaining('Marque todos os itens do checklist'),
        findsNothing,
      );
      final draft = (await tester.runAsync(
        () => db.maintenanceOrdersDao.findById(_next),
      ))!;
      expect(draft.notes, 'Dreno sem acesso, não se aplica.');
      expect((await _queue(tester, db)).length, started);

      await _back(tester);
      expect(find.byType(AgendaPage), findsOneWidget);

      final sent = (await _queue(tester, db)).skip(started).toList();
      expect(sent.map((e) => e.entity), [
        OutboxEntity.checklistItem,
        OutboxEntity.checklistItem,
        OutboxEntity.maintenanceOrder,
      ]);
      expect(jsonDecode(sent.last.payload), {
        'notes': 'Dreno sem acesso, não se aplica.',
      });
      await _closeApp(tester);
    },
  );

  testWidgets('fechar e abrir de novo mantém o estado', (tester) async {
    final db = await _openApp(tester, 'tecnico@kym.test');
    await _openNextVisit(tester);

    await tester.tap(_item(items[1]));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Filtro trocado.');
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    final before = (await _queue(tester, db)).length;

    // O app fecha no meio do registro e abre de novo com o mesmo banco.
    await _closeApp(tester);
    await _startApp(tester, db, 'tecnico@kym.test');
    await _openNextVisit(tester);

    expect(find.text('Continuar vistoria'), findsNothing); // já na tela
    expect(tester.widget<CheckboxListTile>(_item(items[1])).value, isTrue);
    expect(tester.widget<CheckboxListTile>(_item(items[0])).value, isFalse);
    expect(find.text('Filtro trocado.'), findsOneWidget);
    expect(find.text('1 de ${items.length}'), findsOneWidget);

    // Reabrir não duplica o checklist nem o início.
    final checklist = (await _queue(tester, db))
        .where(
          (e) =>
              e.entity == OutboxEntity.checklistItem &&
              e.operation == OutboxOperation.insert,
        )
        .length;
    expect(checklist, items.length);
    expect((await _queue(tester, db)).length, greaterThanOrEqualTo(before));
    await _closeApp(tester);
  });

  testWidgets('a próxima vistoria em andamento vira "Continuar vistoria"', (
    tester,
  ) async {
    await _openApp(tester, 'tecnico@kym.test');
    await _openNextVisit(tester);
    await _back(tester);

    expect(find.text('Continuar vistoria'), findsOneWidget);
    await _closeApp(tester);
  });

  testWidgets(
    'ordem iniciada em outro aparelho não ganha outro checklist',
    (tester) async {
      final db = await _openApp(tester, 'tecnico@kym.test');
      // O servidor já tem a ordem em andamento; o checklist dela ainda não
      // chegou a este aparelho.
      await tester.runAsync(
        () => (db.update(db.maintenanceOrders)
              ..where((o) => o.id.equals(_next)))
            .write(
              const MaintenanceOrdersCompanion(
                status: Value(OrderStatus.emAndamento),
              ),
            ),
      );
      await _pushRecord(tester, _next);

      expect(find.text(checklistFromServerMessage), findsOneWidget);
      expect(find.byType(CheckboxListTile), findsNothing);
      expect(await _queue(tester, db), isEmpty);
      await _closeApp(tester);
    },
  );

  testWidgets('ordem concluída abre só para leitura', (tester) async {
    final db = await _openApp(tester, 'tecnico@kym.test');
    await _pushRecord(tester, _done);

    expect(find.text(readOnlyMessage(ReadOnlyReason.closed)), findsOneWidget);
    expect(find.text(concludeLabel), findsNothing);
    final order = (await tester.runAsync(
      () => db.maintenanceOrdersDao.findById(_done),
    ))!;
    expect(order.status, OrderStatus.concluida);
    await _closeApp(tester);
  });

  testWidgets('gestor vê o registro sem editar nem iniciar a ordem', (
    tester,
  ) async {
    final db = await _openApp(tester, 'gestor@kym.test');
    final before = (await _queue(tester, db)).length;
    await _pushRecord(tester, _other);

    expect(
      find.text(readOnlyMessage(ReadOnlyReason.notTechnician)),
      findsOneWidget,
    );
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(find.text(concludeLabel), findsNothing);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.enabled, isFalse);

    await _back(tester);
    final order = (await tester.runAsync(
      () => db.maintenanceOrdersDao.findById(_other),
    ))!;
    expect(order.status, OrderStatus.agendada);
    expect((await _queue(tester, db)).length, before);
    await _closeApp(tester);
  });

  testWidgets('ordem inexistente mostra o aviso', (tester) async {
    await _openApp(tester, 'tecnico@kym.test');
    await _pushRecord(tester, 'nope');

    expect(find.text(recordNotFoundMessage), findsOneWidget);
    await _closeApp(tester);
  });

  group('acessibilidade e layout', () {
    testWidgets('segue as diretrizes de toque, rótulo e contraste', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _openApp(tester, 'tecnico@kym.test');
      await _openNextVisit(tester);

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
      await _closeApp(tester);
    });

    for (final (name, size) in [
      ('tela pequena', const Size(320, 568)),
      ('paisagem', const Size(844, 390)),
    ]) {
      testWidgets('$name com fonte em 200% não quebra', (tester) async {
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await _openApp(tester, 'tecnico@kym.test');
        await _openNextVisit(tester);

        tester.view.physicalSize = size;
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        // O botão de concluir continua no rodapé, ao alcance.
        expect(find.text(concludeLabel), findsOneWidget);
        await _closeApp(tester);
      });
    }
  });
}
