/// O que impede confirmar a assinatura.
enum SignatureProblem {
  /// Nome do responsável com menos de [SignatureRules.minNameLength] letras.
  nameTooShort,

  /// Quadro de assinatura vazio.
  emptyDrawing,
}

/// Regras da coleta de assinatura (B39).
abstract final class SignatureRules {
  static const int minNameLength = 3;

  static bool isNameValid(String name) => name.trim().length >= minNameLength;

  static List<SignatureProblem> validate({
    required String signerName,
    required bool hasDrawing,
  }) => [
    if (!isNameValid(signerName)) SignatureProblem.nameTooShort,
    if (!hasDrawing) SignatureProblem.emptyDrawing,
  ];
}
