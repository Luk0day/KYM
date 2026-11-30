import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/app.dart';
import 'package:kym/app/app_module.dart';
import 'package:kym/app/database/app_database.dart';
import 'package:kym/app/database/daos/outbox_dao.dart';
import 'package:kym/app/database/daos/stores_dao.dart';
import 'package:kym/app/database/seed/fake_data_seeder.dart';
import 'package:kym/app/sync/sync_service.dart';
import 'package:kym/modules/auth/infra/datasources/fake_auth_datasource.dart';
import 'package:kym/modules/equipment/domain/repositories/equipment_repository.dart';
import 'package:kym/modules/orders/domain/repositories/order_repository.dart';
import 'package:kym/modules/stores/domain/repositories/store_repository.dart';
import 'package:kym/modules/sync/domain/entities/sync_status.dart';
import 'package:kym/modules/sync/domain/services/connectivity_monitor.dart';
import 'package:kym/modules/sync/external/connectivity_plus_monitor.dart';
import 'package:kym/modules/sync/presenter/controllers/sync_status_controller.dart';

import '../support/sync_fakes.dart';
import 'sync/fake_remote_sync_datasource.dart';

void main() {
  testWidgets('o AppModule injeta banco, DAOs e repositórios', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await FakeDataSeeder(db).seedIfEmpty();

    await tester.pumpWidget(
      ModularApp(
        module: AppModule(
          authDataSourceFactory: () =>
              FakeAuthDataSource(latency: Duration.zero),
          databaseFactory: () => db,
        ),
        child: const KymApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(inject<AppDatabase>(), same(db));
    expect(inject<StoresDao>(), same(db.storesDao));
    expect(inject<OutboxDao>(), same(db.outboxDao));
    expect(inject<StoreRepository>(), isA<StoreRepository>());
    expect(inject<EquipmentRepository>(), isA<EquipmentRepository>());
    expect(inject<OrderRepository>(), isA<OrderRepository>());

    final stores = await tester.runAsync(
      () => inject<StoreRepository>().watchAll().first,
    );
    expect(stores, hasLength(3));
  });

  testWidgets('o AppModule registra o SyncService recebido do main', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final sync = SyncService(
      outbox: db.outboxDao,
      remote: FakeRemoteSyncDataSource(),
    );

    await tester.pumpWidget(
      ModularApp(
        module: AppModule(
          authDataSourceFactory: () =>
              FakeAuthDataSource(latency: Duration.zero),
          databaseFactory: () => db,
          syncService: sync,
        ),
        child: const KymApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(inject<SyncService>(), same(sync));
  });

  testWidgets('sem monitor injetado, o AppModule usa o connectivity_plus', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final sync = SyncService(
      outbox: db.outboxDao,
      remote: FakeRemoteSyncDataSource(),
    );

    // Caminho de produção: sem `connectivityMonitorFactory`. Criar o
    // `Connectivity()` não toca o canal da plataforma, só consultá-lo.
    await tester.pumpWidget(
      ModularApp(
        module: AppModule(
          authDataSourceFactory: () =>
              FakeAuthDataSource(latency: Duration.zero),
          databaseFactory: () => db,
          syncService: sync,
        ),
        child: const KymApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(inject<ConnectivityMonitor>(), isA<ConnectivityPlusMonitor>());
  });

  testWidgets('com sincronização, o indicador acompanha a rede e a fila', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final remote = FakeRemoteSyncDataSource();
    final sync = SyncService(outbox: db.outboxDao, remote: remote);
    final monitor = FakeConnectivityMonitor(online: false);
    addTearDown(monitor.close);

    await tester.pumpWidget(
      ModularApp(
        module: AppModule(
          authDataSourceFactory: () =>
              FakeAuthDataSource(latency: Duration.zero),
          databaseFactory: () => db,
          syncService: sync,
          connectivityMonitorFactory: () => monitor,
        ),
        child: const KymApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Fora do relógio falso do teste, para as consultas do Drift rodarem.
    late SyncStatusController controller;
    await tester.runAsync(() async {
      controller = inject<SyncStatusController>();
      await db.outboxDao.enqueue(
        userId: 'u1',
        operation: OutboxOperation.update,
        entity: OutboxEntity.store,
        entityId: 's1',
        payload: {'name': 'Loja'},
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    expect(controller.status.phase, SyncPhase.offline);
    expect(controller.status.pendingCount, 1);

    // A rede volta: depois da espera, a fila sobe sozinha.
    await tester.runAsync(() async {
      monitor.set(true);
      await Future<void>.delayed(const Duration(seconds: 2, milliseconds: 200));
      await pumpEventQueue();
    });
    expect(remote.pushedIds, ['s1']);
    expect(controller.status.phase, SyncPhase.synced);
    expect(controller.status.pendingCount, 0);

    await tester.pumpWidget(const SizedBox());
  });
}
