import 'package:flutter_modular/flutter_modular.dart';

import '../../app/database/app_database.dart';
import 'domain/repositories/maintenance_record_repository.dart';
import 'domain/repositories/signature_repository.dart';
import 'domain/services/signature_image_store.dart';
import 'domain/usecases/maintenance_record_usecases.dart';
import 'domain/usecases/signature_usecases.dart';
import 'external/services/documents_signature_image_store.dart';
import 'infra/repositories/maintenance_record_repository_impl.dart';
import 'infra/repositories/signature_repository_impl.dart';

/// Registro de manutenção (B36) e assinatura do responsável (B39). As rotas
/// ficam na casca, no `HomeModule`. Exige o `AppDatabase` registrado no
/// `AppModule`.
class OrdersModule extends Module {
  OrdersModule({SignatureImageStore Function()? signatureImageStoreFactory})
    : signatureImageStoreFactory =
          signatureImageStoreFactory ?? DocumentsSignatureImageStore.new;

  /// Onde o PNG da assinatura é gravado; os testes passam um em memória.
  final SignatureImageStore Function() signatureImageStoreFactory;

  @override
  void register(ModularContext c) {
    c
      ..addLazySingleton<MaintenanceRecordRepository>(
        (AppDatabase db) => MaintenanceRecordRepositoryImpl(db),
      )
      ..addLazySingleton<WatchMaintenanceRecord>(WatchMaintenanceRecord.new)
      // TODO(B37): passar os modelos por categoria de equipamento.
      ..addLazySingleton<StartOrder>(
        (MaintenanceRecordRepository repository) => StartOrder(repository),
      )
      ..addLazySingleton<ToggleChecklistItem>(ToggleChecklistItem.new)
      ..addLazySingleton<SaveOrderNotes>(SaveOrderNotes.new)
      ..addLazySingleton<SubmitOrderDraft>(SubmitOrderDraft.new)
      ..addLazySingleton<SignatureImageStore>(
        () => signatureImageStoreFactory(),
      )
      ..addLazySingleton<SignatureRepository>(
        (AppDatabase db, SignatureImageStore images) =>
            SignatureRepositoryImpl(db, images),
      )
      ..addLazySingleton<WatchOrderSignature>(WatchOrderSignature.new)
      ..addLazySingleton<SaveSignature>(
        (SignatureRepository repository) => SaveSignature(repository),
      )
      ..addLazySingleton<DiscardSignature>(
        (SignatureRepository repository) => DiscardSignature(repository),
      );
  }
}
