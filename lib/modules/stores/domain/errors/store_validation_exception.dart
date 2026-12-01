import '../rules/store_rules.dart';

/// O formulário de loja tem campos inválidos; nada foi gravado.
class StoreValidationException implements Exception {
  const StoreValidationException(this.errors);

  final Map<StoreField, StoreFieldError> errors;

  @override
  String toString() => 'StoreValidationException($errors)';
}
