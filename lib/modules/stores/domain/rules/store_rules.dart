import '../entities/store_draft.dart';

/// Campos do formulário de loja que podem ter erro.
enum StoreField { name, code, latitude, longitude }

/// Por que o campo não foi aceito.
enum StoreFieldError {
  /// Obrigatório e vazio.
  required,

  /// O código já é de outra loja.
  duplicated,

  /// Latitude fora de -90 a 90 ou longitude fora de -180 a 180.
  outOfRange,

  /// Só uma das coordenadas foi preenchida.
  incomplete,
}

/// Regras do cadastro de loja (B29). O código único depende do banco e é
/// conferido no caso de uso.
abstract final class StoreRules {
  static const double maxLatitude = 90;
  static const double maxLongitude = 180;

  static Map<StoreField, StoreFieldError> validate(StoreDraft draft) {
    final d = draft.normalized();
    final errors = <StoreField, StoreFieldError>{};
    if (d.name.isEmpty) errors[StoreField.name] = StoreFieldError.required;

    final lat = d.latitude;
    final lng = d.longitude;
    if (lat != null && (lat.isNaN || lat.abs() > maxLatitude)) {
      errors[StoreField.latitude] = StoreFieldError.outOfRange;
    }
    if (lng != null && (lng.isNaN || lng.abs() > maxLongitude)) {
      errors[StoreField.longitude] = StoreFieldError.outOfRange;
    }
    // Uma coordenada sozinha não serve para o mapa.
    if (lat == null && lng != null) {
      errors[StoreField.latitude] = StoreFieldError.incomplete;
    }
    if (lng == null && lat != null) {
      errors[StoreField.longitude] = StoreFieldError.incomplete;
    }
    return errors;
  }
}
