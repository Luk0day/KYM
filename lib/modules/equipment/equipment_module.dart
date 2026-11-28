import 'package:flutter_modular/flutter_modular.dart';
import 'package:uuid/uuid.dart';

import '../../app/database/daos/equipments_dao.dart';
import '../../app/database/daos/outbox_dao.dart';
import 'domain/repositories/equipment_repository.dart';
import 'domain/repositories/equipment_write_repository.dart';
import 'domain/usecases/save_equipment.dart';
import 'domain/usecases/watch_equipment_detail.dart';
import 'domain/usecases/watch_store_equipment.dart';
import 'infra/repositories/equipment_write_repository_impl.dart';

/// Dependências dos equipamentos (as rotas ficam na casca, no `HomeModule`).
/// Exige `EquipmentRepository`, `OrderRepository`, `StoreRepository` e os DAOs
/// no `AppModule`.
class EquipmentModule extends Module {
  @override
  void register(ModularContext c) {
    c
      ..addLazySingleton<WatchStoreEquipment>(WatchStoreEquipment.new)
      ..addLazySingleton<WatchEquipmentDetail>(WatchEquipmentDetail.new)
      // Cadastro (B29).
      ..addLazySingleton<EquipmentWriteRepository>(
        (
          EquipmentsDao equipments,
          OutboxDao outbox,
          EquipmentRepository reader,
        ) => EquipmentWriteRepositoryImpl(
          equipments,
          outbox,
          reader,
          idGenerator: () => const Uuid().v4(),
        ),
      )
      ..addLazySingleton<SaveEquipment>(
        (EquipmentWriteRepository repository) => SaveEquipment(repository),
      );
  }
}
