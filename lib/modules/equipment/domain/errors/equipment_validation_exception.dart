import '../rules/equipment_rules.dart';

/// O formulário de equipamento tem campos inválidos; nada foi gravado.
class EquipmentValidationException implements Exception {
  const EquipmentValidationException(this.errors);

  final Map<EquipmentField, EquipmentFieldError> errors;

  @override
  String toString() => 'EquipmentValidationException($errors)';
}
