import '../entities/store.dart';
import '../entities/store_draft.dart';
import '../errors/store_validation_exception.dart';
import '../repositories/store_write_repository.dart';
import '../rules/store_rules.dart';

/// Cria (sem [id]) ou edita uma loja. Lança [StoreValidationException] com os
/// campos inválidos, sem gravar nada.
class SaveStore {
  SaveStore(this._repository);

  final StoreWriteRepository _repository;

  Future<Store> call(
    StoreDraft draft, {
    String? id,
    required String actorId,
  }) async {
    final normalized = draft.normalized();
    final errors = StoreRules.validate(normalized);
    final code = normalized.code;
    if (code != null && await _repository.isCodeTaken(code, exceptId: id)) {
      errors[StoreField.code] = StoreFieldError.duplicated;
    }
    if (errors.isNotEmpty) throw StoreValidationException(errors);

    return id == null
        ? _repository.create(normalized, actorId: actorId)
        : _repository.update(id, normalized, actorId: actorId);
  }
}
