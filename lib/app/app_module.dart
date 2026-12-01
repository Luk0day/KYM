import 'package:flutter_modular/flutter_modular.dart';
import 'package:uuid/uuid.dart';

import '../modules/agenda/agenda_module.dart';
import '../modules/agenda/presenter/utils/agenda_clock.dart';
import '../modules/auth/auth_module.dart';
import '../modules/auth/infra/datasources/auth_datasource.dart';
import '../modules/auth/presenter/controllers/session_controller.dart';
import '../modules/dashboard/dashboard_module.dart';
import '../modules/equipment/domain/repositories/equipment_repository.dart';
import '../modules/equipment/equipment_module.dart';
import '../modules/equipment/infra/repositories/equipment_repository_impl.dart';
import '../modules/home/home_module.dart';
import '../modules/home/home_routes.dart';
import '../modules/orders/domain/repositories/order_repository.dart';
import '../modules/orders/domain/services/signature_image_store.dart';
import '../modules/orders/domain/usecases/duplicate_preventive.dart';
import '../modules/orders/domain/usecases/schedule_preventive.dart';
import '../modules/orders/infra/repositories/maintenance_record_repository_impl.dart';
import '../modules/orders/infra/repositories/order_repository_impl.dart';
import '../modules/orders/infra/services/maintenance_draft_flusher.dart';
import '../modules/orders/orders_module.dart';
import '../modules/photos/domain/services/photo_capture_service.dart';
import '../modules/photos/photos_module.dart';
import '../modules/profile/domain/services/app_version_provider.dart';
import '../modules/profile/domain/services/notification_settings.dart';
import '../modules/profile/domain/usecases/notification_preference.dart';
import '../modules/profile/domain/usecases/prepare_sign_out.dart';
import '../modules/profile/domain/usecases/sync_now.dart';
import '../modules/profile/external/package_info_version_provider.dart';
import '../modules/profile/infra/services/key_value_notification_settings.dart';
import '../modules/qr_codes/qr_codes_module.dart';
import '../modules/reminders/domain/services/reminder_scheduler.dart';
import '../modules/reminders/domain/usecases/reminder_usecases.dart';
import '../modules/reminders/infra/services/disabled_reminder_scheduler.dart';
import '../modules/reminders/presenter/controllers/reminders_coordinator.dart';
import '../modules/scanner/presenter/widgets/scanner_camera_builder.dart';
import '../modules/scanner/scanner_module.dart';
import '../modules/stores/domain/repositories/store_repository.dart';
import '../modules/stores/infra/datasources/store_assignment_remote_datasource.dart';
import '../modules/stores/infra/datasources/store_code_remote_datasource.dart';
import '../modules/stores/infra/repositories/store_repository_impl.dart';
import '../modules/stores/stores_module.dart';
import '../modules/sync/domain/services/connectivity_monitor.dart';
import '../modules/sync/domain/services/draft_flusher.dart';
import '../modules/sync/domain/services/sync_gateway.dart';
import '../modules/sync/domain/usecases/dismiss_sync_conflicts.dart';
import '../modules/sync/domain/usecases/retry_sync.dart';
import '../modules/sync/domain/usecases/sync_on_reconnect.dart';
import '../modules/sync/domain/usecases/watch_sync_status.dart';
import '../modules/sync/external/connectivity_plus_monitor.dart';
import '../modules/sync/infra/services/sync_gateway_impl.dart';
import '../modules/sync/infra/services/unavailable_sync_gateway.dart';
import '../modules/sync/presenter/controllers/sync_status_controller.dart';
import '../modules/technicians/domain/repositories/technician_repository.dart';
import '../modules/technicians/domain/usecases/list_store_technicians.dart';
import '../modules/technicians/infra/datasources/fake_technician_datasource.dart';
import '../modules/technicians/infra/datasources/technician_datasource.dart';
import '../modules/technicians/infra/repositories/technician_repository_impl.dart';
import '../modules/visits/domain/repositories/visit_repository.dart';
import '../modules/visits/domain/services/visit_clock.dart';
import '../modules/visits/infra/repositories/visit_repository_impl.dart';
import '../modules/visits/visits_module.dart';
import 'database/app_database.dart';
import 'database/daos/checklist_items_dao.dart';
import 'database/daos/equipments_dao.dart';
import 'database/drift_local_data_cleaner.dart';
import 'database/daos/maintenance_orders_dao.dart';
import 'database/daos/outbox_dao.dart';
import 'database/daos/photos_dao.dart';
import 'database/daos/signatures_dao.dart';
import 'database/daos/stores_dao.dart';
import 'database/daos/sync_conflicts_dao.dart';
import 'storage/key_value_store.dart';
import 'sync/external/io_local_file_store.dart';
import 'sync/sync_service.dart';

/// As fábricas são injetadas para que testes e o modo fake troquem o Supabase
/// e o banco (por exemplo `AppDatabase.forTesting(NativeDatabase.memory())`)
/// sem alterar os módulos.
class AppModule extends Module {
  AppModule({
    required this.authDataSourceFactory,
    AppDatabase Function()? databaseFactory,
    this.agendaClock = const AgendaClock(),
    this.syncService,
    this.scannerCameraBuilder,
    this.recoveryStoreFactory,
    this.photoCaptureFactory,
    this.storeAssignmentDataSourceFactory,
    this.storeCodeDataSourceFactory,
    this.signatureImageStoreFactory,
    TechnicianDataSource Function()? technicianDataSourceFactory,
    this.visitClock = const VisitClock(),
    this.showGoogleSignIn = true,
    KeyValueStore Function()? preferencesStoreFactory,
    this.appVersionProvider = const PackageInfoVersionProvider(),
    ReminderNotifications Function()? reminderNotificationsFactory,
    ConnectivityMonitor Function()? connectivityMonitorFactory,
  }) : databaseFactory = databaseFactory ?? AppDatabase.new,
       preferencesStoreFactory =
           preferencesStoreFactory ?? InMemoryKeyValueStore.new,
       technicianDataSourceFactory =
           technicianDataSourceFactory ?? FakeTechnicianDataSource.new,
       reminderNotificationsFactory =
           reminderNotificationsFactory ??
           (() => const DisabledReminderScheduler()),
       // Lambda sem parâmetros: com o tear-off `ConnectivityPlusMonitor.new`,
       // o Modular tentaria injetar o `Connectivity?` opcional e quebraria.
       connectivityMonitorFactory =
           connectivityMonitorFactory ?? (() => ConnectivityPlusMonitor());

  final AuthDataSource Function() authDataSourceFactory;
  final AppDatabase Function() databaseFactory;
  final AgendaClock agendaClock;

  /// Processador da outbox (B19). Criado no `main` junto do banco para ser
  /// ligado logo na abertura do app; nulo no modo fake, que não sincroniza.
  final SyncService? syncService;

  /// Troca a câmera do leitor de QR nos testes; em produção fica nulo.
  final ScannerCameraBuilder? scannerCameraBuilder;

  /// Guarda a marca de recuperação de senha em andamento (B56).
  final KeyValueStore Function()? recoveryStoreFactory;

  /// Troca a câmera das fotos do serviço nos testes; em produção fica nulo.
  final PhotoCaptureService Function()? photoCaptureFactory;

  /// Leitura online das atribuições de loja (B29). Nula nos testes e no modo
  /// fake, que usam as contas de teste.
  final StoreAssignmentRemoteDataSource Function()?
      storeAssignmentDataSourceFactory;

  /// Conferência do código de loja no servidor (B29). Nula nos testes e no
  /// modo fake: o código é conferido só no aparelho.
  final StoreCodeRemoteDataSource? Function()? storeCodeDataSourceFactory;

  /// Onde o PNG da assinatura (B39) é gravado. Nulo: pasta de documentos do
  /// app; os testes passam um em memória.
  final SignatureImageStore Function()? signatureImageStoreFactory;

  /// Lista de técnicos por loja (B44), lida online do Supabase.
  final TechnicianDataSource Function() technicianDataSourceFactory;

  /// Hora do check-in e do check-out; os testes fixam.
  final VisitClock visitClock;

  /// Some no iOS enquanto o Google Sign-In nativo não estiver configurado.
  final bool showGoogleSignIn;

  /// Monitor de rede do indicador de sync (B21); os testes usam um falso.
  final ConnectivityMonitor Function() connectivityMonitorFactory;

  /// Preferências do aparelho (lembretes, B16). Sem ela, ficam na memória
  /// (testes).
  final KeyValueStore Function() preferencesStoreFactory;

  /// Versão do app no rodapé do perfil (B16).
  final AppVersionProvider appVersionProvider;

  /// Lembretes locais (B49). Sem ela (testes), nada é agendado.
  final ReminderNotifications Function() reminderNotificationsFactory;

  @override
  void register(ModularContext c) {
    final sync = syncService;
    if (sync != null) {
      c
        ..addInstance<SyncService>(sync)
        // Indicador de sync (B21): estado global, um só no app.
        ..addLazySingleton<ConnectivityMonitor>(connectivityMonitorFactory)
        ..addLazySingleton<SyncGateway>(
          (
            OutboxDao outbox,
            SyncConflictsDao conflicts,
            PhotosDao photos,
            SignaturesDao signatures,
          ) => SyncGatewayImpl(
            outbox,
            sync,
            conflicts,
            photos,
            signatures: signatures,
          ),
        )
        ..addLazySingleton<WatchSyncStatus>(
          (ConnectivityMonitor monitor, SyncGateway gateway) =>
              WatchSyncStatus(monitor, gateway),
        )
        ..addLazySingleton<SyncOnReconnect>(
          (ConnectivityMonitor monitor, SyncGateway gateway) =>
              SyncOnReconnect(monitor, gateway),
        )
        ..addLazySingleton<RetrySync>(RetrySync.new)
        ..addLazySingleton<DismissSyncConflicts>(DismissSyncConflicts.new)
        ..addLazySingleton<SyncStatusController>(
          (
            WatchSyncStatus watch,
            SyncOnReconnect reconnect,
            RetrySync retry,
            DismissSyncConflicts dismiss,
          ) =>
              SyncStatusController(
                watch,
                reconnect,
                retry,
                dismissConflicts: dismiss,
              ),
        );
    } else {
      // Modo fake: sem sincronização, o indicador fica neutro e não há
      // pendências.
      c
        ..addInstance<SyncGateway>(const UnavailableSyncGateway())
        ..addLazySingleton<SyncStatusController>(
        SyncStatusController.unavailable,
      );
    }

    c
      // Banco local: um só para o app todo. Lazy, então só abre quando alguém
      // pedir.
      ..addLazySingleton<AppDatabase>(databaseFactory)
      ..addLazySingleton<StoresDao>((AppDatabase db) => db.storesDao)
      ..addLazySingleton<EquipmentsDao>((AppDatabase db) => db.equipmentsDao)
      ..addLazySingleton<MaintenanceOrdersDao>(
        (AppDatabase db) => db.maintenanceOrdersDao,
      )
      ..addLazySingleton<PhotosDao>((AppDatabase db) => db.photosDao)
      ..addLazySingleton<SignaturesDao>((AppDatabase db) => db.signaturesDao)
      ..addLazySingleton<OutboxDao>((AppDatabase db) => db.outboxDao)
      ..addLazySingleton<ChecklistItemsDao>(
        (AppDatabase db) => db.checklistItemsDao,
      )
      ..addLazySingleton<SyncConflictsDao>(
        (AppDatabase db) => db.syncConflictsDao,
      )
      // Perfil (B16).
      ..addLazySingleton<NotificationSettings>(
        () => KeyValueNotificationSettings(
          preferencesStoreFactory(),
          userId: () => inject<SessionController>().user?.id,
        ),
      )
      ..addInstance<AppVersionProvider>(appVersionProvider)
      ..addLazySingleton<GetNotificationsEnabled>(GetNotificationsEnabled.new)
      ..addLazySingleton<SetNotificationsEnabled>(SetNotificationsEnabled.new)
      // Rascunho do registro de manutenção (B36) entra na fila antes de contar.
      ..addLazySingleton<DraftFlusher>(
        (AppDatabase db) =>
            MaintenanceDraftFlusher(MaintenanceRecordRepositoryImpl(db)),
      )
      ..addLazySingleton<CountUnsentOperations>(CountUnsentOperations.new)
      ..addLazySingleton<SyncBeforeSignOut>(SyncBeforeSignOut.new)
      ..addLazySingleton<SyncNow>(SyncNow.new)
      // Lembretes locais (B49): um agendador e um coordenador para o app todo.
      ..addLazySingleton<ReminderNotifications>(reminderNotificationsFactory)
      ..addLazySingleton<ReminderScheduler>(
        (ReminderNotifications notifications) => notifications,
      )
      ..addLazySingleton<NotificationPermissions>(
        (ReminderNotifications notifications) => notifications,
      )
      ..addLazySingleton<RefreshReminders>(
        (
          OrderRepository orders,
          GetNotificationsEnabled enabled,
          ReminderScheduler scheduler,
        ) => RefreshReminders(orders, enabled, scheduler),
      )
      ..addLazySingleton<AskReminderPermission>(AskReminderPermission.new)
      ..addLazySingleton<ScheduleTestReminder>(
        (ReminderScheduler scheduler) => ScheduleTestReminder(scheduler),
      )
      ..addLazySingleton<RemindersCoordinator>(
        (RefreshReminders refresh, ReminderScheduler scheduler) =>
            RemindersCoordinator(
              inject<SessionController>(),
              refresh,
              scheduler,
            ),
      )
      // Repositórios local-first: as telas leem sempre do Drift.
      ..addLazySingleton<StoreRepository>(StoreRepositoryImpl.new)
      ..addLazySingleton<EquipmentRepository>(EquipmentRepositoryImpl.new)
      ..addLazySingleton<VisitRepository>(
        (AppDatabase db) =>
            VisitRepositoryImpl(db, idGenerator: () => const Uuid().v4()),
      )
      ..addLazySingleton<OrderRepository>(
        (AppDatabase db) =>
            OrderRepositoryImpl(db, idGenerator: () => const Uuid().v4()),
      )
      ..addLazySingleton<TechnicianDataSource>(technicianDataSourceFactory)
      ..addLazySingleton<TechnicianRepository>(TechnicianRepositoryImpl.new)
      ..addLazySingleton<ListStoreTechnicians>(ListStoreTechnicians.new)
      ..addLazySingleton<SchedulePreventive>(
        (OrderRepository orders, EquipmentRepository equipment) =>
            SchedulePreventive(orders, equipment, clock: agendaClock.now),
      )
      ..addLazySingleton<DuplicatePreventive>(DuplicatePreventive.new)
      ..module(
        AuthModule(
          dataSourceFactory: authDataSourceFactory,
          authenticatedRoute: HomeRoutes.root,
          recoveryStoreFactory: recoveryStoreFactory,
          showGoogleSignIn: showGoogleSignIn,
          // Só com sincronização: no modo fake os dados são o seed local, que
          // não volta sozinho depois de apagado.
          localDataCleanerFactory: sync == null
              ? null
              : () => DriftLocalDataCleaner(
                    inject<AppDatabase>(),
                    const IoLocalFileStore(),
                    sync: inject<SyncService>(),
                    markers: preferencesStoreFactory(),
                  ),
        ),
      )
      ..module(AgendaModule(clock: agendaClock))
      ..module(DashboardModule())
      ..module(HomeModule())
      ..module(EquipmentModule())
      ..module(
        OrdersModule(signatureImageStoreFactory: signatureImageStoreFactory),
      )
      ..module(
        StoresModule(
          syncService: sync,
          assignmentDataSourceFactory: storeAssignmentDataSourceFactory,
          codeDataSourceFactory: storeCodeDataSourceFactory,
        ),
      )
      ..module(PhotosModule(captureFactory: photoCaptureFactory))
      ..module(QrCodesModule())
      ..module(VisitsModule(clock: visitClock))
      ..module(ScannerModule(cameraBuilder: scannerCameraBuilder));
  }
}
