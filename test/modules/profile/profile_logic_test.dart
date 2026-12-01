import 'dart:async';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Table, TableInfo, Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/database/app_database.dart';
import 'package:kym/app/database/drift_local_data_cleaner.dart';
import 'package:kym/app/storage/key_value_store.dart';
import 'package:kym/app/storage/storage_keys.dart';
import 'package:kym/app/sync/incremental_puller.dart';
import 'package:kym/app/sync/infra/file_stores.dart';
import 'package:kym/app/sync/sync_service.dart';
import 'package:kym/modules/auth/domain/entities/authenticated_user.dart';
import 'package:kym/modules/auth/domain/entities/user_role.dart';
import 'package:kym/modules/auth/domain/services/local_data_cleaner.dart';
import 'package:kym/modules/auth/domain/usecases/clear_local_data.dart';
import 'package:kym/modules/auth/domain/usecases/get_current_user.dart';
import 'package:kym/modules/auth/domain/usecases/sign_out.dart';
import 'package:kym/modules/auth/infra/datasources/fake_auth_datasource.dart';
import 'package:kym/modules/auth/infra/repositories/auth_repository_impl.dart';
import 'package:kym/modules/auth/presenter/controllers/session_controller.dart';
import 'package:kym/modules/profile/domain/services/app_version_provider.dart';
import 'package:kym/modules/profile/domain/services/notification_settings.dart';
import 'package:kym/modules/profile/domain/usecases/notification_preference.dart';
import 'package:kym/modules/profile/domain/usecases/prepare_sign_out.dart';
import 'package:kym/modules/profile/domain/usecases/sync_now.dart';
import 'package:kym/modules/profile/infra/services/key_value_notification_settings.dart';
import 'package:kym/modules/profile/presenter/controllers/profile_controller.dart';
import 'package:kym/modules/reminders/domain/usecases/reminder_usecases.dart';
import 'package:kym/modules/sync/domain/entities/unsent_operations.dart';
import 'package:kym/modules/sync/infra/services/unavailable_sync_gateway.dart';

import '../../app/sync/fake_remote_sync_datasource.dart';
import '../../app/sync/server_rows.dart';
import '../../support/reminder_fakes.dart';
import '../../support/sync_fakes.dart';

class _Disk implements LocalFileStore {
  final Set<String> files = {};
  final List<String> deleted = [];
  bool fail = false;

  @override
  Future<Uint8List?> read(String path) async => null;

  @override
  Future<void> delete(String path) async {
    if (fail) throw StateError('disco');
    files.remove(path);
    deleted.add(path);
  }
}

class _Cleaner implements LocalDataCleaner {
  int calls = 0;
  Object? error;

  int pendingChecks = 0;

  @override
  Future<void> clearAll() async {
    calls++;
    if (error case final e?) throw e;
  }

  @override
  Future<void> clearIfPending() async => pendingChecks++;
}

class _Settings implements NotificationSettings {
  bool value = true;
  Object? readError;
  Object? writeError;

  @override
  Future<bool> isEnabled() async {
    if (readError case final e?) throw e;
    return value;
  }

  @override
  Future<void> setEnabled(bool enabled) async {
    if (writeError case final e?) throw e;
    value = enabled;
  }

  bool asked = false;

  @override
  Future<bool> wasPermissionAsked() async => asked;

  @override
  Future<void> markPermissionAsked() async {
    asked = true;
  }
}

/// Gravações que só terminam quando o teste manda.
class _GatedSettings extends _Settings {
  final List<Completer<void>> pending = [];

  @override
  Future<void> setEnabled(bool enabled) {
    final completer = Completer<void>();
    pending.add(completer);
    return completer.future;
  }
}

class _Version implements AppVersionProvider {
  _Version([this.error]);

  final Object? error;

  @override
  Future<String> version() async {
    if (error case final e?) throw e;
    return '1.0.0 (1)';
  }
}

SessionController _session({
  ClearLocalData? clear,
  UserRole role = UserRole.tecnico,
  String? displayName = 'Maria da Silva',
  String email = 'maria@kym.test',
}) {
  final repository = AuthRepositoryImpl(
    FakeAuthDataSource(latency: Duration.zero),
  );
  return SessionController(
    GetCurrentUser(repository),
    SignOut(repository),
    clearLocalData: clear,
  )..start(
      AuthenticatedUser(
        id: 'u1',
        email: email,
        role: role,
        displayName: displayName,
      ),
    );
}

void main() {
  group('DriftLocalDataCleaner', () {
    late AppDatabase db;
    late _Disk disk;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      disk = _Disk();
      await db.storesDao.upsert(
        StoresCompanion.insert(id: 's1', name: 'Loja', qrToken: 'q1'),
      );
      await db.equipmentsDao.upsert(
        EquipmentsCompanion.insert(
          id: 'e1',
          storeId: 's1',
          name: 'Freezer',
          qrToken: 'q2',
        ),
      );
      await db.maintenanceOrdersDao.upsert(
        MaintenanceOrdersCompanion.insert(
          id: 'o1',
          equipmentId: 'e1',
          storeId: 's1',
          type: OrderType.corretiva,
        ),
      );
      for (final (id, local) in [('p1', '/f/p1.jpg'), ('p2', null)]) {
        await db.photosDao.upsert(
          PhotosCompanion.insert(
            id: id,
            orderId: 'o1',
            storagePath: 'orders/o1/$id.jpg',
            localPath: Value(local),
          ),
        );
      }
      disk.files.add('/f/p1.jpg');
      await db.into(db.orphanFiles).insert(
            OrphanFilesCompanion.insert(path: '/f/orfa.jpg'),
          );
      disk.files.add('/f/orfa.jpg');
      await db.outboxDao.enqueue(
        operation: OutboxOperation.insert,
        entity: OutboxEntity.photo,
        entityId: 'p1',
        payload: {},
        userId: 'u1',
      );
      await db.pullDao.saveCursor('stores', '2026-11-29T10:00:00.000Z');
      await db.syncConflictsDao.record(
        entity: OutboxEntity.store,
        entityId: 's1',
        reason: 'x',
        at: DateTime(2026, 11, 29),
        userId: 'u1',
      );
    });

    tearDown(() => db.close());

    Future<int> rows(TableInfo<Table, dynamic> table) async =>
        (await db.select(table).get()).length;

    test('apaga todas as tabelas e os arquivos das fotos', () async {
      await DriftLocalDataCleaner(db, disk).clearAll();

      expect(disk.deleted, unorderedEquals(['/f/p1.jpg', '/f/orfa.jpg']));
      expect(disk.files, isEmpty);
      // Todas as tabelas do banco: uma tabela nova entra sem ninguém lembrar
      // de vir aqui.
      for (final table in db.allTables) {
        expect(await rows(table), 0, reason: table.actualTableName);
      }
    });

    test('limpeza fica marcada até terminar e é refeita se ficou pendente',
        () async {
      final markers = InMemoryKeyValueStore();
      final cleaner = DriftLocalDataCleaner(db, disk, markers: markers);

      // Sem pendência, não faz nada.
      await cleaner.clearIfPending();
      expect(await rows(db.stores), 1);

      // Uma limpeza anterior não terminou (app encerrado no meio).
      await markers.write(StorageKeys.localDataCleanupPending, 'true');
      await cleaner.clearIfPending();

      expect(await rows(db.stores), 0);
      expect(await markers.read(StorageKeys.localDataCleanupPending), isNull);
    });

    test('arquivo que não apaga não impede a limpeza do banco', () async {
      disk.fail = true;

      await DriftLocalDataCleaner(db, disk).clearAll();

      expect(await rows(db.photos), 0);
    });
  });

  group('DriftLocalDataCleaner com sincronização', () {
    test('espera a rodada em andamento e depois deixa o serviço livre',
        () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final remote = FakeRemoteSyncDataSource();
      addTearDown(remote.sessionController.close);
      final now = DateTime(2026, 11, 29, 10);
      await db.storesDao.upsert(
        StoresCompanion.insert(id: 's1', name: 'Loja', qrToken: 'q1'),
      );
      await db.equipmentsDao.upsert(
        EquipmentsCompanion.insert(
          id: 'e1',
          storeId: 's1',
          name: 'Freezer',
          qrToken: 'q2',
        ),
      );
      await db.maintenanceOrdersDao.upsert(
        MaintenanceOrdersCompanion.insert(
          id: 'o1',
          equipmentId: 'e1',
          storeId: 's1',
          type: OrderType.corretiva,
        ),
      );
      await db.outboxDao.enqueue(
        operation: OutboxOperation.insert,
        entity: OutboxEntity.maintenanceOrder,
        entityId: 'o1',
        userId: 'u1',
        payload: {
          'id': 'o1',
          'equipment_id': 'e1',
          'store_id': 's1',
          'type': 'corretiva',
        },
      );
      final service = SyncService(
        outbox: db.outboxDao,
        remote: remote,
        puller: IncrementalPuller(db: db, remote: remote, clock: () => now),
        clock: () => now,
      );
      addTearDown(service.dispose);
      final gate = Completer<void>();
      remote.onPush = (_) => gate.future;

      final round = service.sync();
      await pumpEventQueue();
      // O envio está preso no servidor; a limpeza não espera a resposta.
      await DriftLocalDataCleaner(db, _Disk(), sync: service).clearAll();
      await round;
      expect(await db.select(db.stores).get(), isEmpty);

      // A resposta atrasada chega e não grava nada.
      gate.complete();
      await pumpEventQueue();

      expect(await db.select(db.stores).get(), isEmpty);
      expect(await db.select(db.maintenanceOrders).get(), isEmpty);
      expect(await db.select(db.outbox).get(), isEmpty);
      expect(await db.select(db.syncState).get(), isEmpty);
      expect(service.isPaused, isFalse);
      // Quem entrar depois não vê o último envio nem a rodada pausada do
      // anterior.
      expect(service.progress.last, isNull);
      expect(service.progress.lastSuccessAt, isNull);
    });

    test('baixada parada no meio: limpar e liberar não traz nada de volta',
        () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final remote = FakeRemoteSyncDataSource();
      addTearDown(remote.sessionController.close);
      final now = DateTime(2026, 11, 29, 10);
      remote.serverUpsert('stores', serverStore('s1'));
      final service = SyncService(
        outbox: db.outboxDao,
        remote: remote,
        puller: IncrementalPuller(db: db, remote: remote, clock: () => now),
        clock: () => now,
      );
      addTearDown(service.dispose);
      final gate = Completer<void>();
      remote.onFetch = (_, _) => gate.future;

      final round = service.sync();
      await pumpEventQueue();
      expect(remote.fetches, isNotEmpty);
      await DriftLocalDataCleaner(db, _Disk(), sync: service).clearAll();
      await round;

      // A página de lojas chega depois da limpeza e é ignorada.
      gate.complete();
      await pumpEventQueue();

      expect(await db.select(db.stores).get(), isEmpty);
      expect(await db.select(db.syncState).get(), isEmpty);
    });
  });

  group('SessionController.signOut', () {
    test('limpa os dados locais depois de sair', () async {
      final cleaner = _Cleaner();
      final session = _session(clear: ClearLocalData(cleaner));

      await session.signOut();

      expect(cleaner.calls, 1);
      expect(session.isAuthenticated, isFalse);
    });

    test('erro na limpeza tenta de novo e não impede a saída', () async {
      final cleaner = _Cleaner()..error = StateError('banco');
      final session = _session(clear: ClearLocalData(cleaner));

      await session.signOut();

      expect(cleaner.calls, 2);
      expect(session.isAuthenticated, isFalse);
    });

    test('ao abrir o app, refaz a limpeza que ficou pendente', () async {
      final cleaner = _Cleaner();
      final session = _session(clear: ClearLocalData(cleaner));

      await session.restore();

      expect(cleaner.pendingChecks, 1);
    });
  });

  group('preferência de lembretes', () {
    test('ligada por padrão, guarda o que o usuário escolher', () async {
      final store = InMemoryKeyValueStore();
      final settings = KeyValueNotificationSettings(store);

      expect(await GetNotificationsEnabled(settings)(), isTrue);

      await SetNotificationsEnabled(settings)(false);
      expect(await store.read(StorageKeys.notificationsEnabled), 'false');
      expect(await GetNotificationsEnabled(settings)(), isFalse);
    });

    test('a preferência é por usuário', () async {
      final store = InMemoryKeyValueStore();
      String? current = 'u1';
      final settings = KeyValueNotificationSettings(
        store,
        userId: () => current,
      );

      await settings.setEnabled(false);
      current = 'u2';
      expect(await settings.isEnabled(), isTrue);
      await settings.setEnabled(true);
      current = 'u1';
      expect(await settings.isEnabled(), isFalse);

      expect(
        await store.read('${StorageKeys.notificationsEnabled}.u1'),
        'false',
      );
      expect(
        await store.read('${StorageKeys.notificationsEnabled}.u2'),
        'true',
      );
    });

    test('sem usuário usa a chave base', () async {
      final store = InMemoryKeyValueStore();
      final settings = KeyValueNotificationSettings(
        store,
        userId: () => null,
      );

      await settings.setEnabled(false);

      expect(await store.read(StorageKeys.notificationsEnabled), 'false');
      expect(await settings.isEnabled(), isFalse);
    });

    test('erro ao ler conta como ligada', () async {
      final settings = _Settings()..readError = StateError('x');
      expect(await GetNotificationsEnabled(settings)(), isTrue);
    });
  });

  group('casos de uso de sincronização', () {
    test('conta, sincroniza antes de sair e sincroniza tudo', () async {
      final gateway = FakeSyncGateway(pending: 2)..pendingAfterSync = 0;
      addTearDown(gateway.close);

      expect(
        await CountUnsentOperations(gateway, FakeDraftFlusher())(),
        const UnsentOperations(own: 2),
      );
      expect(
        await SyncBeforeSignOut(gateway, FakeDraftFlusher())(),
        const UnsentOperations(),
      );
      // "Sincronizar e sair" também faz a baixada completa.
      expect(gateway.fullSyncCalls, 1);
      await SyncNow(gateway)();
      expect(gateway.fullSyncCalls, 2);
    });

    test('contar e sincronizar e sair levam os rascunhos à fila antes',
        () async {
      final gateway = FakeSyncGateway(pending: 1)..pendingAfterSync = 0;
      addTearDown(gateway.close);
      final drafts = FakeDraftFlusher();

      await CountUnsentOperations(gateway, drafts)();
      expect(drafts.calls, 1);

      await SyncBeforeSignOut(gateway, drafts)();
      expect(drafts.calls, 2);
      // O que esgotou as tentativas (ou espera o intervalo) vai junto, como
      // no "Tentar de novo".
      expect(gateway.retryCalls, 1);
      expect(gateway.fullSyncCalls, 1);
    });

    test('modo fake: nada pendente e nada a fazer', () async {
      const gateway = UnavailableSyncGateway();
      expect(
        await CountUnsentOperations(gateway, FakeDraftFlusher())(),
        const UnsentOperations(),
      );
      expect(await gateway.watchFailedCount().first, 0);
      expect(await gateway.watchConflicts().first, isEmpty);
      expect((await gateway.watchActivity().first).running, isFalse);
      await gateway.syncNow(full: true);
      await gateway.retryFailed();
      await gateway.dismissConflicts();
    });
  });

  group('ProfileController', () {
    late FakeSyncGateway gateway;
    late _Settings settings;
    late _Cleaner cleaner;

    setUp(() {
      gateway = FakeSyncGateway();
      settings = _Settings();
      cleaner = _Cleaner();
    });

    tearDown(() => gateway.close());

    ProfileController build({
      UserRole role = UserRole.tecnico,
      String? displayName = 'Maria da Silva',
      String email = 'maria@kym.test',
      AppVersionProvider? version,
      Future<void> Function()? onRemindersChanged,
      FakeReminderNotifications? permissions,
    }) {
      final c = ProfileController(
        _session(
          clear: ClearLocalData(cleaner),
          role: role,
          displayName: displayName,
          email: email,
        ),
        GetNotificationsEnabled(settings),
        SetNotificationsEnabled(settings),
        CountUnsentOperations(gateway, FakeDraftFlusher()),
        SyncBeforeSignOut(gateway, FakeDraftFlusher()),
        SyncNow(gateway),
        version ?? _Version(),
        permission: permissions == null
            ? null
            : AskReminderPermission(settings, permissions),
        onRemindersChanged: onRemindersChanged,
      );
      addTearDown(c.dispose);
      return c;
    }

    test('carrega a preferência e a versão', () async {
      settings.value = false;
      final c = build();

      await c.load();

      expect(c.notificationsLoaded, isTrue);
      expect(c.notificationsEnabled, isFalse);
      expect(c.appVersion, '1.0.0 (1)');
    });

    test('sem versão disponível, segue sem ela', () async {
      final c = build(version: _Version(StateError('plugin')));

      await c.load();

      expect(c.appVersion, isNull);
      expect(c.notificationsLoaded, isTrue);
    });

    test('iniciais do nome ou do e-mail', () {
      expect(build().initials, 'MS');
      expect(build(displayName: 'Ana').initials, 'A');
      expect(
        build(displayName: null, email: 'joao.pedro@kym.test').initials,
        'JP',
      );
      expect(build(displayName: '  ', email: '@x').initials, '?');
    });

    test('lembretes só para técnico e gestor', () {
      expect(build().showsNotifications, isTrue);
      expect(build(role: UserRole.gestor).showsNotifications, isTrue);
      expect(build(role: UserRole.lojista).showsNotifications, isFalse);
    });

    test('switch salva; se falhar, volta e avisa', () async {
      final c = build();
      await c.load();

      await c.setNotificationsEnabled(false);
      expect(settings.value, isFalse);
      expect(c.notificationsFailed, isFalse);

      settings.writeError = StateError('disco');
      await c.setNotificationsEnabled(true);
      expect(c.notificationsEnabled, isFalse);
      expect(c.notificationsFailed, isTrue);
    });

    test('falha de uma gravação antiga não reverte a mais nova', () async {
      final gated = _GatedSettings();
      settings = gated;
      final c = build();
      await c.load();

      final first = c.setNotificationsEnabled(false);
      final second = c.setNotificationsEnabled(true);
      gated.pending[1].complete();
      await second;
      gated.pending[0].completeError(StateError('disco'));
      await first;

      expect(c.notificationsEnabled, isTrue);
      expect(c.notificationsFailed, isFalse);
    });

    test('falha da gravação mais nova reverte e avisa', () async {
      final gated = _GatedSettings();
      settings = gated;
      final c = build();
      await c.load();

      final first = c.setNotificationsEnabled(false);
      final second = c.setNotificationsEnabled(true);
      gated.pending[0].complete();
      await first;
      gated.pending[1].completeError(StateError('disco'));
      await second;

      expect(c.notificationsEnabled, isFalse);
      expect(c.notificationsFailed, isTrue);
    });

    test(
      'gravação antiga que termina depois não reagenda os lembretes',
      () async {
        final gated = _GatedSettings();
        settings = gated;
        var reschedules = 0;
        final c = build(onRemindersChanged: () async => reschedules++);
        await c.load();

        final first = c.setNotificationsEnabled(false);
        final second = c.setNotificationsEnabled(true);
        gated.pending[1].complete();
        await second;
        expect(reschedules, 1);
        gated.pending[0].complete();
        await first;

        expect(reschedules, 1);
        expect(c.notificationsEnabled, isTrue);
      },
    );

    test(
      'falha da gravação mais recente reverte e reagenda os lembretes',
      () async {
        final gated = _GatedSettings();
        settings = gated;
        var reschedules = 0;
        final c = build(onRemindersChanged: () async => reschedules++);
        await c.load();

        final first = c.setNotificationsEnabled(false);
        final second = c.setNotificationsEnabled(true);
        gated.pending[0].complete();
        await first;
        expect(reschedules, 0);
        gated.pending[1].completeError(StateError('disco'));
        await second;

        expect(c.notificationsEnabled, isFalse);
        expect(c.notificationsFailed, isTrue);
        expect(reschedules, 1);
      },
    );

    group('permissão do sistema', () {
      late FakeReminderNotifications system;

      setUp(() => system = FakeReminderNotifications());

      test('sem pedido anterior, não há aviso de permissão negada', () async {
        system.granted = false;
        final c = build(permissions: system);

        await c.load();

        expect(settings.asked, isFalse);
        expect(c.permissionDenied, isFalse);
      });

      test('pedida e não concedida: há aviso', () async {
        system.granted = false;
        settings.asked = true;
        final c = build(permissions: system);

        await c.load();

        expect(c.permissionDenied, isTrue);
      });

      test('ao voltar ao app, relê a permissão e tira o aviso', () async {
        system.granted = false;
        settings.asked = true;
        final c = build(permissions: system);
        await c.load();
        expect(c.permissionDenied, isTrue);

        system.granted = true;
        await c.refreshPermission();

        expect(c.permissionDenied, isFalse);
      });

      test('ao voltar ao app, relê só a permissão', () async {
        settings.asked = true;
        final c = build(permissions: system);
        await c.load();

        settings.value = false;
        system.granted = false;
        await c.refreshPermission();

        expect(c.notificationsEnabled, isTrue);
        expect(c.permissionDenied, isTrue);
      });

      test(
        'permissão revogada depois do load é pedida de novo ao ligar',
        () async {
          final c = build(permissions: system);
          await c.load();
          expect(c.permissionDenied, isFalse);

          system.granted = false;
          system.grantOnRequest = false;
          await c.setNotificationsEnabled(false);
          await c.setNotificationsEnabled(true);

          expect(system.requestCalls, 1);
          expect(settings.asked, isTrue);
          expect(c.permissionDenied, isTrue);
        },
      );

      test('já concedida, ligar o switch não pede de novo', () async {
        final c = build(permissions: system);
        await c.load();

        await c.setNotificationsEnabled(false);
        await c.setNotificationsEnabled(true);

        expect(system.requestCalls, 0);
      });
    });

    test('iniciais com emoji e acento', () {
      expect(build(displayName: '😀 Maria').initials, '😀M');
      expect(build(displayName: 'Álvaro Éder').initials, 'ÁÉ');
      expect(build(displayName: '👩🏽‍🔧').initials, '👩🏽‍🔧');
    });

    test('sincronizar agora pede a reconciliação completa', () async {
      final c = build();

      expect(await c.syncNow(), isTrue);
      expect(gateway.fullSyncCalls, 1);
      expect(c.isSyncing, isFalse);

      gateway.syncError = StateError('boom');
      expect(await c.syncNow(), isFalse);
    });

    test('sem pendências, sai direto e limpa o banco', () async {
      final c = build();

      expect(await c.requestSignOut(), isA<SignedOut>());
      expect(cleaner.calls, 1);
    });

    test('com pendências, pede confirmação e não sai', () async {
      gateway = FakeSyncGateway(pending: 3);
      final c = build();

      final outcome = await c.requestSignOut();

      expect(outcome, isA<NeedsConfirmation>());
      expect(
        (outcome as NeedsConfirmation).unsent,
        const UnsentOperations(own: 3),
      );
      expect(cleaner.calls, 0);
    });

    test('só pendências de outros: pede confirmação com own == 0', () async {
      gateway = FakeSyncGateway()..unsent = const UnsentOperations(others: 2);
      final c = build();

      final outcome = await c.requestSignOut();

      final unsent = (outcome as NeedsConfirmation).unsent!;
      expect(unsent.own, 0);
      expect(unsent.others, 2);
      expect(cleaner.calls, 0);
    });

    test('sincronizar e sair: sobrando só as de outros, não sai', () async {
      gateway = FakeSyncGateway(pending: 1)
        ..unsentAfterSync = const UnsentOperations(others: 1);
      final c = build();

      final outcome = await c.syncAndSignOut();

      expect(
        (outcome as NeedsConfirmation).unsent,
        const UnsentOperations(others: 1),
      );
      expect(cleaner.calls, 0);
    });

    test('sincronizar e sair: sai se a fila zerar', () async {
      gateway = FakeSyncGateway(pending: 2)..pendingAfterSync = 0;
      final c = build();

      expect(await c.syncAndSignOut(), isA<SignedOut>());
      expect(gateway.syncCalls, 1);
      expect(cleaner.calls, 1);
    });

    test('sincronizar e sair: fica se sobrar pendência', () async {
      gateway = FakeSyncGateway(pending: 2)..pendingAfterSync = 1;
      final c = build();

      final outcome = await c.syncAndSignOut();

      expect(
        (outcome as NeedsConfirmation).unsent,
        const UnsentOperations(own: 1),
      );
      expect(c.isSigningOut, isFalse);
      expect(cleaner.calls, 0);
    });

    test('sincronizar e sair com erro: recontagem decide', () async {
      gateway = FakeSyncGateway(pending: 2)..syncError = StateError('x');
      final c = build();

      final outcome = await c.syncAndSignOut();

      expect(
        (outcome as NeedsConfirmation).unsent,
        const UnsentOperations(own: 2),
      );
    });

    test('sair mesmo assim descarta as pendências', () async {
      gateway = FakeSyncGateway(pending: 2);
      final c = build();

      expect(await c.signOutAnyway(), isA<SignedOut>());
      expect(cleaner.calls, 1);
    });

    test('durante o sincronizar agora, não sai e devolve ocupado', () async {
      gateway.syncGate = Completer<void>();
      final c = build();
      final syncing = c.syncNow();
      expect(c.isSyncing, isTrue);
      expect(c.canSignOut, isFalse);

      expect(await c.requestSignOut(), isA<SignOutBusy>());
      expect(await c.syncAndSignOut(), isA<SignOutBusy>());
      expect(await c.signOutAnyway(), isA<SignOutBusy>());
      expect(cleaner.calls, 0);
      expect(c.isSigningOut, isFalse);

      gateway.syncGate!.complete();
      await syncing;
      expect(c.canSignOut, isTrue);
    });

    test('durante a saída, sincronizar agora não chama o caso de uso', () async {
      gateway = FakeSyncGateway(pending: 2)..syncGate = Completer<void>();
      final c = build();
      final leaving = c.syncAndSignOut();
      await pumpEventQueue();
      expect(c.isSigningOut, isTrue);
      expect(c.canSignOut, isFalse);
      final calls = gateway.syncCalls;

      expect(await c.syncNow(), isTrue);

      expect(gateway.syncCalls, calls);
      expect(c.isSyncing, isFalse);
      gateway.pendingAfterSync = 0;
      gateway.syncGate!.complete();
      expect(await leaving, isA<SignedOut>());
    });

    test('dois toques seguidos em sair: o segundo devolve ocupado', () async {
      gateway = FakeSyncGateway()..countGate = Completer<void>();
      final c = build();

      final first = c.requestSignOut();
      await pumpEventQueue();
      expect(c.isSigningOut, isTrue);
      expect(await c.requestSignOut(), isA<SignOutBusy>());
      expect(await c.syncNow(), isTrue);
      expect(gateway.fullSyncCalls, 0);

      gateway.countGate!.complete();
      expect(await first, isA<SignedOut>());
      expect(gateway.countCalls, 1);
      expect(cleaner.calls, 1);
    });

    test('depois de pedir confirmação, a saída fica livre para o laço',
        () async {
      gateway = FakeSyncGateway(pending: 2);
      final c = build();

      expect(await c.requestSignOut(), isA<NeedsConfirmation>());
      expect(c.isSigningOut, isFalse);
      expect(c.canSignOut, isTrue);
      expect(await c.signOutAnyway(), isA<SignedOut>());
      expect(cleaner.calls, 1);
    });

    test('sem conseguir contar, pergunta com o número desconhecido', () async {
      final c = ProfileController(
        _session(clear: ClearLocalData(cleaner)),
        GetNotificationsEnabled(settings),
        SetNotificationsEnabled(settings),
        CountUnsentOperations(_BrokenGateway(), FakeDraftFlusher()),
        SyncBeforeSignOut(gateway, FakeDraftFlusher()),
        SyncNow(gateway),
        _Version(),
      );
      addTearDown(c.dispose);

      final outcome = await c.requestSignOut();

      expect((outcome as NeedsConfirmation).unsent, isNull);
    });
  });
}

class _BrokenGateway extends UnavailableSyncGateway {
  @override
  Future<UnsentOperations> countUnsent() => Future.error(StateError('banco'));
}
