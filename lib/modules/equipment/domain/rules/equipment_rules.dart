import '../entities/equipment_draft.dart';

enum EquipmentField { name, installedAt }

enum EquipmentFieldError {
  required,

  /// Data de instalação depois de hoje.
  inFuture,
}

/// Regras do cadastro de equipamento (B29).
abstract final class EquipmentRules {
  static Map<EquipmentField, EquipmentFieldError> validate(
    EquipmentDraft draft, {
    required DateTime today,
  }) {
    final d = draft.normalized();
    final errors = <EquipmentField, EquipmentFieldError>{};
    if (d.name.isEmpty) {
      errors[EquipmentField.name] = EquipmentFieldError.required;
    }
    final installed = d.installedAt;
    final day = DateTime(today.year, today.month, today.day);
    if (installed != null && installed.isAfter(day)) {
      errors[EquipmentField.installedAt] = EquipmentFieldError.inFuture;
    }
    return errors;
  }
}
