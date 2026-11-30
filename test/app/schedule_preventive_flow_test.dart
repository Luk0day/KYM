import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/app.dart';
import 'package:kym/app/app_module.dart';
import 'package:kym/app/database/app_database.dart';
import 'package:kym/app/database/seed/fake_data_seeder.dart';
import 'package:kym/modules/agenda/presenter/utils/agenda_clock.dart';
import 'package:kym/modules/auth/infra/datasources/fake_auth_datasource.dart';
import 'package:kym/modules/orders/presenter/widgets/schedule_preventive_sheet.dart';

final _now = DateTime(2026, 11, 4, 10);

Future<AppDatabase> _open(WidgetTester tester, String email) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final db = await tester.runAsync(() async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await FakeDataSeeder(db).seedIfEmpty();
    return db;
  });
  await tester.pumpWidget(
    ModularApp(
      module: AppModule(
        authDataSourceFactory: () => FakeAuthDataSource(latency: Duration.zero),
        databaseFactory: () => db!,
        agendaClock: AgendaClock(() => _now),
      ),
      child: const KymApp(),
    ),
  );
  await tester.pumpAndSettle();

  await tester.enterText(find.byType(TextFormField).at(0), email);
  await tester.enterText(find.byType(TextFormField).at(1), 'kym12345');
  await tester.ensureVisible(find.byType(FilledButton));
  await tester.tap(find.byType(FilledButton));
  await tester.pumpAndSettle();

  await tester.tap(find.text('Agenda').last);
  await tester.pumpAndSettle();
  return db!;
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 10));
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('gestor agenda uma preventiva pela agenda', (tester) async {
    final db = await _open(tester, 'gestor@kym.test');

    await tester.tap(find.widgetWithText(FilledButton, 'Agendar preventiva'));
    await _settle(tester);
    expect(find.byType(SchedulePreventiveSheet), findsOneWidget);

    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Loja Centro').last);
    await _settle(tester);
    await tester.tap(find.byType(DropdownButtonFormField<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nobreak · SN-2026-0004').last);
    await _settle(tester);

    expect(find.text('Técnico Teste'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel(RegExp('^Data:')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(DatePickerDialog),
        matching: find.text('6'),
      ),
    );
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    final save = find.descendant(
      of: find.byType(SchedulePreventiveSheet),
      matching: find.widgetWithText(FilledButton, 'Agendar preventiva'),
    );
    await tester.ensureVisible(save);
    await tester.tap(save);
    await _settle(tester);

    expect(find.byType(SchedulePreventiveSheet), findsNothing);
    expect(find.text('Preventiva agendada para 06/11, 08:00.'), findsOneWidget);

    final queued = await tester.runAsync(() => db.outboxDao.listPending());
    final payload = jsonDecode(queued!.single.payload) as Map<String, dynamic>;
    expect(queued.single.userId, 'fake-gestor-id');
    expect(payload['type'], 'preventiva');
    expect(payload['status'], 'agendada');
    expect(payload['assigned_to'], FakeDataSeeder.tecnicoId);

    await _unmount(tester);
  });

  testWidgets('técnico não vê o botão de agendar', (tester) async {
    await _open(tester, 'tecnico@kym.test');

    expect(find.text('Agendar preventiva'), findsNothing);

    await _unmount(tester);
  });
}
