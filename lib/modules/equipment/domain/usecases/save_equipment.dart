import '../entities/equipment.dart';
import '../entities/equipment_draft.dart';
import '../errors/equipment_validation_exception.dart';
import '../repositories/equipment_write_repository.dart';
import '../rules/equipment_rules.dart';

/// Cria (sem [id]) ou edita um equipamento. Lança
/// [EquipmentValidationException] sem gravar nada.
class SaveEquipment {
  SaveEquipment(this._repository, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final EquipmentWriteRepository _repository;
  final DateTime Function() _clock;

  Future<Equipment> call(
    EquipmentDraft draft, {
    String? id,
    required String actorId,
  }) async {
    final normalized = draft.normalized();
    final errors = EquipmentRules.validate(normalized, today: _clock());
    if (errors.isNotEmpty) throw EquipmentValidationException(errors);

    return id == null
        ? _repository.create(normalized, actorId: actorId)
        : _repository.update(id, normalized, actorId: actorId);
  }
}
