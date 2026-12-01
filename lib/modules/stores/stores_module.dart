import 'package:flutter_modular/flutter_modular.dart';
import 'package:uuid/uuid.dart';

import '../../app/database/daos/outbox_dao.dart';
import '../../app/database/daos/stores_dao.dart';
import '../../app/sync/sync_service.dart';
import 'domain/repositories/store_assignment_repository.dart';
import 'domain/repositories/store_list_repository.dart';
import 'domain/repositories/store_write_repository.dart';
import 'domain/services/store_sync_trigger.dart';
import 'domain/usecases/filter_stores.dart';
import 'domain/usecases/load_store_assignments.dart';
import 'domain/usecases/refresh_stores.dart';
import 'domain/usecases/save_store.dart';
import 'domain/usecases/save_store_assignments.dart';
import 'domain/usecases/set_store_active.dart';
import 'domain/usecases/watch_store_code_rejected.dart';
import 'domain/usecases/watch_store_detail.dart';
import 'domain/usecases/watch_stores.dart';
import 'external/datasources/drift_store_local_datasource.dart';
import 'infra/datasources/fake_store_assignment_datasource.dart';
import 'infra/datasources/store_assignment_remote_datasource.dart';
import 'infra/datasources/store_code_remote_datasource.dart';
import 'infra/datasources/store_local_datasource.dart';
import 'infra/repositories/store_assignment_repository_impl.dart';
import 'infra/repositories/store_list_repository_impl.dart';
import 'infra/repositories/store_write_repository_impl.dart';
import 'infra/services/noop_store_sync_trigger.dart';
import 'infra/services/sync_service_store_sync_trigger.dart';

/// Dependências das telas de lojas (as rotas ficam na casca, no
/// `HomeModule`). Exige o `AppDatabase` e os DAOs registrados no `AppModule`.
class StoresModule extends Module {
  StoresModule({
    this.syncService,
    this.assignmentDataSourceFactory,
    this.codeDataSourceFactory,
  });

  /// Sincronização do app (B19/B20). Nula no modo fake, que não sincroniza:
  /// aí a tela não afirma que os dados estão em dia.
  final SyncService? syncService;

  /// Leitura online das atribuições (B29). Sem ela, usa as contas do modo
  /// fake, como nos testes.
  final StoreAssignmentRemoteDataSource Function()? assignmentDataSourceFactory;

  /// Conferência do código da loja no servidor (B29). Sem ela, ou se devolver
  /// nulo (modo fake), o código é conferido só no aparelho.
  final StoreCodeRemoteDataSource? Function()? codeDataSourceFactory;

  @override
  void register(ModularContext c) {
    final sync = syncService;
    c
      ..addLazySingleton<StoreLocalDataSource>(DriftStoreLocalDataSource.new)
      ..addLazySingleton<StoreListRepository>(StoreListRepositoryImpl.new)
      ..addLazySingleton<StoreSyncTrigger>(
        () => sync == null
            ? NoopStoreSyncTrigger()
            : SyncServiceStoreSyncTrigger(sync),
      )
      ..addLazySingleton<WatchStores>(WatchStores.new)
      ..addLazySingleton<WatchStoreDetail>(WatchStoreDetail.new)
      ..addLazySingleton<FilterStores>(FilterStores.new)
      ..addLazySingleton<RefreshStores>(RefreshStores.new)
      // Cadastro e atribuições (B29).
      ..addLazySingleton<StoreWriteRepository>(
        (StoresDao stores, OutboxDao outbox) => StoreWriteRepositoryImpl(
          stores,
          outbox,
          idGenerator: () => const Uuid().v4(),
          codeRemote: codeDataSourceFactory?.call(),
        ),
      )
      ..addLazySingleton<WatchStoreCodeRejected>(WatchStoreCodeRejected.new)
      ..addLazySingleton<StoreAssignmentRemoteDataSource>(
        assignmentDataSourceFactory ?? () => FakeStoreAssignmentDataSource(),
      )
      ..addLazySingleton<StoreAssignmentRepository>(
        (StoreAssignmentRemoteDataSource remote, OutboxDao outbox) =>
            StoreAssignmentRepositoryImpl(remote, outbox),
      )
      ..addLazySingleton<SaveStore>(SaveStore.new)
      ..addLazySingleton<SetStoreActive>(SetStoreActive.new)
      ..addLazySingleton<LoadStoreAssignments>(LoadStoreAssignments.new)
      ..addLazySingleton<SaveStoreAssignments>(SaveStoreAssignments.new);
  }
}
