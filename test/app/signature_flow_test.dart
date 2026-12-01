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
import 'package:kym/modules/orders/presenter/pages/maintenance_record_page.dart';
import 'package:kym/modules/orders/presenter/pages/signature_capture_page.dart';
import 'package:signature/signature.dart';

import '../modules/orders/signature_test.dart' show MemorySignatureImageStore;

/// Próxima vistoria do técnico no seed.
const _next = '00000000-0000-4000-8000-0000000000f4';

void main() {
  testWidgets(
    'técnico conclui o registro, o responsável assina e o registro mostra',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final images = MemorySignatureImageStore();
      await tester.runAsync(() => FakeDataSeeder(db).seedIfEmpty());
      await tester.runAsync(
        () => db.photosDao.upsert(
          PhotosCompanion.insert(
            id: 'p1',
            orderId: _next,
            storagePath: 'orders/$_next/p1.jpg',
            localPath: const Value('/fotos/p1.jpg'),
          ),
        ),
      );

      await tester.pumpWidget(
        ModularApp(
          module: AppModule(
            authDataSourceFactory: () =>
                FakeAuthDataSource(latency: Duration.zero),
            databaseFactory: () => db,
            signatureImageStoreFactory: () => images,
          ),
          child: const KymApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).at(0),
        'tecnico@kym.test',
      );
      await tester.enterText(find.byType(TextFormField).at(1), 'kym12345');
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Agenda'));
      await tester.pumpAndSettle();
      final visit = find.textContaining('vistoria');
      await tester.ensureVisible(visit);
      await tester.tap(visit);
      await tester.pumpAndSettle();
      expect(find.byType(MaintenanceRecordPage), findsOneWidget);

      await tester.enterText(
        find.byType(TextFormField),
        'Itens restantes não se aplicam.',
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      await tester.tap(find.text(concludeLabel));
      await tester.pumpAndSettle();
      expect(find.byType(SignatureCapturePage), findsOneWidget);
      expect(find.text('1 foto'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField), 'Carlos Menezes');
      final pad = find.byType(Signature);
      await tester.ensureVisible(pad);
      await tester.pumpAndSettle();
      await tester.drag(pad, const Offset(120, 20));
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await tester.tap(find.text(confirmSignatureLabel));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pumpAndSettle();

      expect(find.byType(MaintenanceRecordPage), findsOneWidget);
      expect(
        find.text(signatureCollectedMessage('Carlos Menezes')),
        findsOneWidget,
      );

      final signature = (await tester.runAsync(
        () => db.signaturesDao.findByOrder(_next),
      ))!;
      expect(signature.signerName, 'Carlos Menezes');
      expect(images.files[signature.localPath], isNotEmpty);
      final queued = (await tester.runAsync(
        () => db.outboxDao.listUnsent(OutboxEntity.signature),
      ))!;
      expect(
        jsonDecode(queued.single.payload)['storage_path'],
        'signatures/$_next.png',
      );

      await tester.pumpWidget(const SizedBox());
      await tester.pump(Duration.zero);
    },
  );
}
