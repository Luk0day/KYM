import '../../domain/rules/store_rules.dart';

const String storeFormNewTitle = 'Nova loja';
const String storeFormEditTitle = 'Editar loja';
const String storeFormSaveLabel = 'Salvar loja';
const String storeFormLoadError =
    'Não foi possível carregar a loja. Tente novamente.';
const String storeFormSaveError =
    'Não foi possível salvar a loja. Tente novamente.';
const String storeFormNotFound =
    'Loja não encontrada. Ela pode ter sido removida.';
const String storeSavedMessage =
    'Loja salva. Ela sobe para a nuvem na próxima sincronização.';
const String storeCoordinatesHint =
    'Opcional. Use ponto ou vírgula, por exemplo -8,0631.';
const String storeInvalidNumber = 'Digite um número, por exemplo -8,0631.';
const String storeCodeRejectedByServer =
    'Este código já é de outra loja no servidor e a loja não foi enviada. '
    'Troque o código e salve.';

const String deactivateStoreLabel = 'Desativar loja';
const String reactivateStoreLabel = 'Reativar loja';
const String deactivateStoreTitle = 'Desativar a loja?';
const String deactivateStoreMessage =
    'A loja deixará de aparecer para técnicos e lojistas. O histórico é '
    'mantido e você pode reativá-la depois.';
const String reactivateStoreTitle = 'Reativar a loja?';
const String reactivateStoreMessage =
    'A loja volta a aparecer para os técnicos e lojistas atribuídos a ela.';
const String storeDeactivatedMessage = 'Loja desativada.';
const String storeReactivatedMessage = 'Loja reativada.';
const String storeActiveError =
    'Não foi possível alterar a situação da loja. Tente novamente.';

String storeFieldErrorMessage(StoreField field, StoreFieldError error) =>
    switch ((field, error)) {
      (StoreField.name, StoreFieldError.required) => 'Informe o nome da loja.',
      (StoreField.code, StoreFieldError.duplicated) =>
        'Este código já é de outra loja.',
      (StoreField.latitude, StoreFieldError.outOfRange) =>
        'A latitude vai de -90 a 90.',
      (StoreField.longitude, StoreFieldError.outOfRange) =>
        'A longitude vai de -180 a 180.',
      (StoreField.latitude, StoreFieldError.incomplete) =>
        'Informe também a latitude.',
      (StoreField.longitude, StoreFieldError.incomplete) =>
        'Informe também a longitude.',
      _ => 'Valor inválido.',
    };

/// Aceita vírgula ou ponto decimal. `null` se vazio; [double.nan] se não for
/// número (o formulário mostra o erro).
double? parseCoordinate(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return null;
  return double.tryParse(trimmed.replaceAll(',', '.')) ?? double.nan;
}

/// Mostra o número com vírgula, como a pessoa digita.
String formatCoordinate(double? value) =>
    value == null ? '' : value.toString().replaceAll('.', ',');
