import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/app.dart';
import 'package:kym/app/app_module.dart';
import 'package:kym/app/database/app_database.dart';
import 'package:kym/app/database/seed/fake_data_seeder.dart';
import 'package:kym/modules/auth/infra/datasources/fake_auth_datasource.dart';
import 'package:kym/modules/orders/presenter/pages/maintenance_record_page.dart';

import '../modules/photos/photo_fakes.dart';

/// Próxima vistoria do técnico no seed.
const _next = '00000000-0000-4000-8000-0000000000f4';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('técnico tira uma foto no registro e ela fica pendente de envio', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();

    final dir = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('kym_flow_photos_'),
    ))!;
    final capture = FakePhotoCaptureService(dir);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.runAsync(() => FakeDataSeeder(db).seedIfEmpty());

    await tester.pumpWidget(
      ModularApp(
        module: AppModule(
          authDataSourceFactory: () =>
              FakeAuthDataSource(latency: Duration.zero),
          databaseFactory: () => db,
          photoCaptureFactory: () => capture,
        ),
        child: const KymApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'tecnico@kym.test');
    await tester.enterText(find.byType(TextFormField).at(1), 'kym12345');
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Agenda'));
    await tester.pumpAndSettle();
    final visit = find.textContaining('vistoria');
    await tester.ensureVisible(visit);
    await tester.tap(visit);
    await _settle(tester);
    expect(find.byType(MaintenanceRecordPage), findsOneWidget);

    final add = find.bySemanticsLabel('Adicionar foto');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await _settle(tester);

    expect(find.text('1 foto guardada no aparelho.'), findsOneWidget);
    final photos = (await tester.runAsync(
      () => db.photosDao.listByOrder(_next),
    ))!;
    expect(photos, hasLength(1));
    expect(photos.single.uploadStatus, PhotoUploadStatus.pending);
    expect(photos.single.kind, PhotoKind.depois);
    expect(photos.single.storagePath, 'orders/$_next/${photos.single.id}.jpg');
    expect(photos.single.createdBy, FakeDataSeeder.tecnicoId);
    expect(capture.requests.single.orderId, _next);
    final queued = (await tester.runAsync(db.outboxDao.listPending))!;
    expect(
      queued.where((e) => e.entity == OutboxEntity.photo).single.entityId,
      photos.single.id,
    );

    semantics.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  });
}
