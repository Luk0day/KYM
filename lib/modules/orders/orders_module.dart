import 'package:flutter_modular/flutter_modular.dart';
import 'package:uuid/uuid.dart';

import '../../app/database/app_database.dart';
import 'domain/repositories/maintenance_record_repository.dart';
import 'domain/usecases/maintenance_record_usecases.dart';
import 'infra/repositories/maintenance_record_repository_impl.dart';

/// Registro de manutenção (B36). A rota fica na casca, no `HomeModule`.
/// Exige o `AppDatabase` registrado no `AppModule`.
class OrdersModule extends Module {
  @override
  void register(ModularContext c) {
    c
      ..addLazySingleton<MaintenanceRecordRepository>(
        (AppDatabase db) => MaintenanceRecordRepositoryImpl(
          db,
          idGenerator: () => const Uuid().v4(),
        ),
      )
      ..addLazySingleton<WatchMaintenanceRecord>(WatchMaintenanceRecord.new)
      // TODO(B37): passar os modelos por categoria de equipamento.
      ..addLazySingleton<StartOrder>(
        (MaintenanceRecordRepository repository) => StartOrder(repository),
      )
      ..addLazySingleton<ToggleChecklistItem>(ToggleChecklistItem.new)
      ..addLazySingleton<SaveOrderNotes>(SaveOrderNotes.new)
      ..addLazySingleton<SubmitOrderDraft>(SubmitOrderDraft.new);
  }
}
