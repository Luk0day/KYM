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
import 'package:kym/modules/auth/infra/datasources/fake_auth_datasource.dart';
import 'package:kym/modules/equipment/domain/entities/equipment_category.dart';
import 'package:kym/modules/equipment/presenter/pages/equipment_form_page.dart';
import 'package:kym/modules/home/home_routes.dart';
import 'package:kym/modules/stores/presenter/pages/store_assignments_page.dart';
import 'package:kym/modules/stores/presenter/pages/store_detail_page.dart';
import 'package:kym/modules/stores/presenter/pages/store_form_page.dart';
import 'package:kym/modules/stores/presenter/pages/stores_page.dart';
import 'package:kym/modules/stores/presenter/utils/store_form_messages.dart';

/// Fluxo real do gestor (B29): login, aba Lojas e as telas de cadastro, com o
/// banco do seed em memória.
Future<AppDatabase> _openStores(
  WidgetTester tester,
  String email, {
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  await tester.runAsync(() => FakeDataSeeder(db).seedIfEmpty());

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

  await tester.tap(find.text('Lojas'));
  await tester.pumpAndSettle();
  return db;
}

Future<void> _closeApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(Duration.zero);
}

Finder _field(int index) => find.byType(TextFormField).at(index);

Future<void> _tapText(WidgetTester tester, String text) async {
  final target = find.text(text).last;
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

/// O aviso de sucesso flutua sobre o rodapé por 4 s; espera ele sumir antes
/// do próximo toque nos botões de baixo.
Future<void> _waitSnackBar(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

Future<void> _openStore(WidgetTester tester, String name) async {
  await tester.tap(find.text(name));
  await tester.pumpAndSettle();
  expect(find.byType(StoreDetailPage), findsOneWidget);
}

Future<List<Map<String, dynamic>>> _payloads(
  WidgetTester tester,
  AppDatabase db,
  OutboxEntity entity,
) async {
  final entries = (await tester.runAsync(db.outboxDao.listPending))!;
  return [
    for (final e in entries)
      if (e.entity == entity) jsonDecode(e.payload) as Map<String, dynamic>,
  ];
}

/// Marca o item da fila como recusado até esgotar as tentativas. Sem
/// transação (como o `markFailed`), que travaria com as consultas que a tela
/// observa no relógio falso do teste.
Future<void> _exhaust(
  WidgetTester tester,
  AppDatabase db,
  int id,
  String error,
) async {
  await tester.runAsync(
    () => (db.update(db.outbox)..where((o) => o.id.equals(id))).write(
      OutboxCompanion(
        status: const Value(OutboxStatus.failed),
        attempts: const Value(5),
        lastError: Value(error),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('técnico não vê os botões de cadastro', (tester) async {
    await _openStores(tester, 'tecnico@kym.test');

    expect(find.text('Nova loja'), findsNothing);
    await _openStore(tester, 'Loja Shopping');
    expect(find.text('Editar loja'), findsNothing);
    expect(find.text('Novo equipamento'), findsNothing);
    expect(find.text('Técnicos e lojistas'), findsNothing);
    await _closeApp(tester);
  });

  testWidgets('técnico que abre a rota de cadastro volta ao início', (
    tester,
  ) async {
    await _openStores(tester, 'tecnico@kym.test');

    tester
        .element(find.byType(StoresPage))
        .pushNamed(HomeRoutes.novaLoja)
        .ignore();
    await tester.pumpAndSettle();

    expect(find.byType(StoreFormPage), findsNothing);
    await _closeApp(tester);
  });

  testWidgets('gestor cria loja: valida, grava no Drift e enfileira', (
    tester,
  ) async {
    final db = await _openStores(tester, 'gestor@kym.test');

    await tester.tap(find.text('Nova loja'));
    await tester.pumpAndSettle();
    expect(find.byType(StoreFormPage), findsOneWidget);

    // Nome vazio, código repetido e latitude fora da faixa.
    await tester.enterText(_field(1), 'lj-001');
    await tester.enterText(_field(4), '95');
    await tester.enterText(_field(5), '-34,9');
    await _tapText(tester, 'Salvar loja');
    expect(find.text('Informe o nome da loja.'), findsOneWidget);
    expect(find.text('Este código já é de outra loja.'), findsOneWidget);
    expect(find.text('A latitude vai de -90 a 90.'), findsOneWidget);

    await tester.enterText(_field(0), 'Loja Nova');
    await tester.enterText(_field(1), 'LJ-010');
    await tester.enterText(_field(2), 'Rua Nova, 1');
    await tester.enterText(_field(3), 'Recife');
    // Sem coordenadas: o mapa do OpenStreetMap não roda no teste.
    await tester.enterText(_field(4), '');
    await tester.enterText(_field(5), '');
    await _tapText(tester, 'Salvar loja');

    // Abre os detalhes da loja nova.
    expect(find.byType(StoreDetailPage), findsOneWidget);
    expect(find.text('Loja Nova'), findsWidgets);

    final payload = (await _payloads(tester, db, OutboxEntity.store)).single;
    expect(payload['name'], 'Loja Nova');
    expect(payload['code'], 'LJ-010');
    expect(payload['address'], 'Rua Nova, 1');
    expect(payload['latitude'], isNull);
    expect(payload['qr_token'], isA<String>());
    final row = (await tester.runAsync(
      () => db.storesDao.findById(payload['id'] as String),
    ))!;
    expect(row.qrToken, payload['qr_token']);
    await _closeApp(tester);
  });

  testWidgets('sair com alterações pede confirmação', (tester) async {
    await _openStores(tester, 'gestor@kym.test');
    await tester.tap(find.text('Nova loja'));
    await tester.pumpAndSettle();

    await tester.enterText(_field(0), 'Rascunho');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Voltar para Lojas'));
    await tester.pumpAndSettle();
    expect(find.text('Descartar alterações?'), findsOneWidget);

    await _tapText(tester, 'Continuar editando');
    expect(find.byType(StoreFormPage), findsOneWidget);
    expect(find.text('Rascunho'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Voltar para Lojas'));
    await tester.pumpAndSettle();
    await _tapText(tester, 'Descartar');
    expect(find.byType(StoreFormPage), findsNothing);
    expect(find.byType(StoresPage), findsOneWidget);
    await _closeApp(tester);
  });

  testWidgets('sem alterações sai direto, sem perguntar', (tester) async {
    await _openStores(tester, 'gestor@kym.test');
    await tester.tap(find.text('Nova loja'));
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('Voltar para Lojas'));
    await tester.pumpAndSettle();

    expect(find.text('Descartar alterações?'), findsNothing);
    expect(find.byType(StoresPage), findsOneWidget);
    await _closeApp(tester);
  });

  testWidgets('gestor edita e desativa a loja com confirmação', (tester) async {
    final db = await _openStores(tester, 'gestor@kym.test');
    await _openStore(tester, 'Loja Shopping');

    await _tapText(tester, 'Editar loja');
    expect(find.text('Editar loja'), findsWidgets);
    await tester.enterText(_field(0), 'Loja Shopping Recife');
    await _tapText(tester, 'Salvar loja');
    await _waitSnackBar(tester);

    expect(find.byType(StoreDetailPage), findsOneWidget);
    expect(find.text('Loja Shopping Recife'), findsWidgets);

    await _tapText(tester, 'Editar loja');
    await _tapText(tester, 'Desativar loja');
    expect(
      find.textContaining(
        'A loja deixará de aparecer para técnicos e lojistas',
      ),
      findsOneWidget,
    );
    // Cancelar não muda nada.
    await _tapText(tester, 'Cancelar');
    await _tapText(tester, 'Desativar loja');
    await _tapText(tester, 'Desativar loja');
    await _waitSnackBar(tester);

    expect(find.text('Reativar loja'), findsOneWidget);
    final payloads = await _payloads(tester, db, OutboxEntity.store);
    expect(payloads.first['name'], 'Loja Shopping Recife');
    expect(payloads.last, {'active': false});
    await _closeApp(tester);
  });

  testWidgets('gestor cadastra e edita equipamento', (tester) async {
    final db = await _openStores(tester, 'gestor@kym.test');
    await _openStore(tester, 'Loja Shopping');

    await _tapText(tester, 'Novo equipamento');
    expect(find.byType(EquipmentFormPage), findsOneWidget);

    await _tapText(tester, 'Salvar equipamento');
    expect(find.text('Informe o nome do equipamento.'), findsOneWidget);

    await tester.enterText(_field(0), 'Freezer Vertical');
    await tester.enterText(_field(1), 'Metalfrio');
    await tester.tap(find.byType(DropdownButtonFormField<EquipmentCategory>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Refrigeração').last);
    await tester.pumpAndSettle();
    await _tapText(tester, 'Salvar equipamento');
    await _waitSnackBar(tester);

    expect(find.byType(StoreDetailPage), findsOneWidget);
    expect(find.text('Freezer Vertical'), findsOneWidget);
    final created = (await _payloads(
      tester,
      db,
      OutboxEntity.equipment,
    )).single;
    expect(created['category'], 'refrigeracao');
    expect(created['brand'], 'Metalfrio');
    expect(created['status'], 'operando');

    // Edição pelo detalhe do equipamento.
    await _tapText(tester, 'Freezer Vertical');
    await _tapText(tester, 'Editar');
    expect(find.text('Editar equipamento'), findsOneWidget);
    await tester.enterText(_field(3), 'FV-01');
    await _tapText(tester, 'Salvar equipamento');

    expect(find.textContaining('Série FV-01'), findsOneWidget);
    final updated = (await _payloads(tester, db, OutboxEntity.equipment)).last;
    expect(updated['serial_number'], 'FV-01');
    await _closeApp(tester);
  });

  testWidgets('gestor atribui técnicos e lojistas à loja', (tester) async {
    final db = await _openStores(tester, 'gestor@kym.test');
    await _openStore(tester, 'Loja Shopping');

    await _tapText(tester, 'Técnicos e lojistas');
    expect(find.byType(StoreAssignmentsPage), findsOneWidget);
    expect(find.text('Técnico Teste'), findsOneWidget);
    expect(find.text('Lojista Teste'), findsOneWidget);
    expect(find.text('Gestor Teste'), findsNothing);

    await tester.tap(find.text('Técnico Teste'));
    await tester.pumpAndSettle();
    await _tapText(tester, 'Salvar atribuições');
    await _waitSnackBar(tester);

    expect(find.byType(StoreDetailPage), findsOneWidget);
    final payload = (await _payloads(
      tester,
      db,
      OutboxEntity.storeAssignment,
    )).single;
    expect(payload['user_id'], 'fake-tecnico-id');

    // Reabrir antes da sincronização mostra a atribuição salva.
    await _tapText(tester, 'Técnicos e lojistas');
    final tile = tester.widget<CheckboxListTile>(
      find.widgetWithText(CheckboxListTile, 'Técnico Teste'),
    );
    expect(tile.value, isTrue);
    await _closeApp(tester);
  });

  testWidgets(
    'atribuição que não subiu aparece como não enviada e pode ser refeita',
    (tester) async {
      final db = await _openStores(tester, 'gestor@kym.test');
      await _openStore(tester, 'Loja Shopping');

      await _tapText(tester, 'Técnicos e lojistas');
      await tester.tap(find.text('Técnico Teste'));
      await tester.pumpAndSettle();
      await _tapText(tester, 'Salvar atribuições');
      await _waitSnackBar(tester);

      // O servidor recusa a inclusão até esgotar as tentativas.
      final entry = (await tester.runAsync(db.outboxDao.listPending))!.single;
      await _exhaust(tester, db, entry.id, '[42501] RLS');

      await _tapText(tester, 'Técnicos e lojistas');
      final tile = tester.widget<CheckboxListTile>(
        find.widgetWithText(CheckboxListTile, 'Técnico Teste'),
      );
      expect(tile.value, isFalse, reason: 'vale o que está no servidor');
      expect(find.text(assignmentsFailedRowLabel), findsOneWidget);
      expect(
        find.text(assignmentsFailedMessage(['Técnico Teste'])),
        findsOneWidget,
      );

      // Refaz: marca de novo e salva. O item esgotado sai da fila.
      await tester.tap(find.text('Técnico Teste'));
      await tester.pumpAndSettle();
      await _tapText(tester, 'Salvar atribuições');
      await _waitSnackBar(tester);

      final queue = (await tester.runAsync(
        () => db.outboxDao.listUnsent(OutboxEntity.storeAssignment),
      ))!;
      expect(queue.single.status, OutboxStatus.pending);
      expect(queue.single.attempts, 0);
      await _closeApp(tester);
    },
  );

  testWidgets(
    'loja recusada por código repetido avisa no detalhe e no formulário',
    (tester) async {
      final db = await _openStores(tester, 'gestor@kym.test');
      const shopping = '00000000-0000-4000-8000-0000000000a3';
      final id = (await tester.runAsync(
        () => db.outboxDao.enqueue(
          operation: OutboxOperation.insert,
          entity: OutboxEntity.store,
          entityId: shopping,
          userId: 'fake-gestor-id',
          payload: {'id': shopping, 'code': 'LJ-003'},
        ),
      ))!;
      await _exhaust(
        tester,
        db,
        id,
        '[23505] duplicate key value violates unique constraint',
      );

      await _openStore(tester, 'Loja Shopping');
      expect(find.text(storeCodeRejectedBanner('LJ-003')), findsOneWidget);

      await _tapText(tester, 'Editar loja');
      expect(find.text(storeCodeRejectedByServer), findsOneWidget);
      await _closeApp(tester);
    },
  );

  testWidgets('equipamento instalado antes de 1990 abre o seletor de data', (
    tester,
  ) async {
    final db = await _openStores(tester, 'gestor@kym.test');
    await tester.runAsync(
      () =>
          (db.update(
            db.equipments,
          )..where((e) => e.name.equals('Ar-condicionado Salão'))).write(
            EquipmentsCompanion(installedAt: Value(DateTime(1985, 3, 10))),
          ),
    );
    await _openStore(tester, 'Loja Centro');
    await _tapText(tester, 'Ar-condicionado Salão');
    await _tapText(tester, 'Editar');

    await _tapText(tester, '10/03/1985');

    // Antes da correção, o seletor nem abria: o assert do `initialDate`
    // anterior ao `firstDate` estourava no toque.
    expect(find.byType(DatePickerDialog), findsOneWidget);
    // Na fonte dos testes (cada letra é um quadrado largo), a data por
    // extenso estoura o cabeçalho do seletor do Material; no aparelho, não.
    expect(
      tester.takeException(),
      anyOf(isNull, predicate((e) => '$e'.contains('overflowed'))),
    );
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    await _closeApp(tester);
  });

  group('acessibilidade e layout', () {
    Future<void> checkGuidelines(WidgetTester tester) async {
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    }

    testWidgets('formulário de loja segue as diretrizes', (tester) async {
      final handle = tester.ensureSemantics();
      await _openStores(tester, 'gestor@kym.test');
      await _openStore(tester, 'Loja Shopping');
      await _tapText(tester, 'Editar loja');

      await checkGuidelines(tester);
      handle.dispose();
      await _closeApp(tester);
    });

    testWidgets('formulário de equipamento segue as diretrizes', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _openStores(tester, 'gestor@kym.test');
      await _openStore(tester, 'Loja Shopping');
      await _tapText(tester, 'Novo equipamento');

      await checkGuidelines(tester);
      handle.dispose();
      await _closeApp(tester);
    });

    testWidgets('atribuições seguem as diretrizes', (tester) async {
      final handle = tester.ensureSemantics();
      await _openStores(tester, 'gestor@kym.test');
      await _openStore(tester, 'Loja Shopping');
      await _tapText(tester, 'Técnicos e lojistas');

      await checkGuidelines(tester);
      handle.dispose();
      await _closeApp(tester);
    });

    for (final (name, size) in [
      ('tela pequena', const Size(320, 568)),
      ('paisagem', const Size(844, 390)),
    ]) {
      testWidgets('$name com fonte em 200% não quebra os formulários', (
        tester,
      ) async {
        // Navega no tamanho padrão; só o formulário aberto é medido no
        // tamanho e na fonte do teste.
        Future<void> check(String button) async {
          await _tapText(tester, button);
          tester.view.physicalSize = size;
          tester.platformDispatcher.textScaleFactorTestValue = 2.0;
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: button);
          tester.view.physicalSize = const Size(390, 844);
          tester.platformDispatcher.clearTextScaleFactorTestValue();
          await tester.pumpAndSettle();
          await tester.tap(find.bySemanticsLabel('Voltar para Loja Shopping'));
          await tester.pumpAndSettle();
        }

        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await _openStores(tester, 'gestor@kym.test');
        await _openStore(tester, 'Loja Shopping');

        await check('Editar loja');
        await check('Novo equipamento');
        await check('Técnicos e lojistas');
        await _closeApp(tester);
      });
    }
  });
}
