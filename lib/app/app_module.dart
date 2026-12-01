import 'package:flutter_modular/flutter_modular.dart';
import 'package:uuid/uuid.dart';

import '../modules/agenda/agenda_module.dart';
import '../modules/agenda/presenter/utils/agenda_clock.dart';
import '../modules/auth/auth_module.dart';
import '../modules/auth/infra/datasources/auth_datasource.dart';
import '../modules/equipment/domain/repositories/equipment_repository.dart';
import '../modules/equipment/equipment_module.dart';
import '../modules/equipment/infra/repositories/equipment_repository_impl.dart';
import '../modules/home/home_module.dart';
import '../modules/home/home_routes.dart';
import '../modules/orders/domain/repositories/order_repository.dart';
import '../modules/orders/infra/repositories/order_repository_impl.dart';
import '../modules/orders/orders_module.dart';
import '../modules/photos/domain/services/photo_capture_service.dart';
import '../modules/photos/photos_module.dart';
import '../modules/qr_codes/qr_codes_module.dart';
import '../modules/scanner/presenter/widgets/scanner_camera_builder.dart';
import '../modules/scanner/scanner_module.dart';
import '../modules/stores/domain/repositories/store_repository.dart';
import '../modules/stores/infra/datasources/store_assignment_remote_datasource.dart';
import '../modules/stores/infra/repositories/store_repository_impl.dart';
import '../modules/stores/stores_module.dart';
import 'database/app_database.dart';
import 'database/daos/checklist_items_dao.dart';
import 'database/daos/equipments_dao.dart';
import 'database/daos/maintenance_orders_dao.dart';
import 'database/daos/outbox_dao.dart';
import 'database/daos/photos_dao.dart';
import 'database/daos/stores_dao.dart';
import 'storage/key_value_store.dart';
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
    this.showGoogleSignIn = true,
  }) : databaseFactory = databaseFactory ?? AppDatabase.new;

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

  /// Some no iOS enquanto o Google Sign-In nativo não estiver configurado.
  final bool showGoogleSignIn;

  @override
  void register(ModularContext c) {
    final sync = syncService;
    if (sync != null) c.addInstance<SyncService>(sync);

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
      ..addLazySingleton<OutboxDao>((AppDatabase db) => db.outboxDao)
      ..addLazySingleton<ChecklistItemsDao>(
        (AppDatabase db) => db.checklistItemsDao,
      )
      // Repositórios local-first: as telas leem sempre do Drift.
      ..addLazySingleton<StoreRepository>(StoreRepositoryImpl.new)
      ..addLazySingleton<EquipmentRepository>(EquipmentRepositoryImpl.new)
      ..addLazySingleton<OrderRepository>(
        (AppDatabase db) =>
            OrderRepositoryImpl(db, idGenerator: () => const Uuid().v4()),
      )
      ..module(
        AuthModule(
          dataSourceFactory: authDataSourceFactory,
          authenticatedRoute: HomeRoutes.root,
          recoveryStoreFactory: recoveryStoreFactory,
          showGoogleSignIn: showGoogleSignIn,
        ),
      )
      ..module(AgendaModule(clock: agendaClock))
      ..module(HomeModule())
      ..module(EquipmentModule())
      ..module(OrdersModule())
      ..module(
        StoresModule(
          syncService: sync,
          assignmentDataSourceFactory: storeAssignmentDataSourceFactory,
        ),
      )
      ..module(PhotosModule(captureFactory: photoCaptureFactory))
      ..module(QrCodesModule())
      ..module(ScannerModule(cameraBuilder: scannerCameraBuilder));
  }
}
