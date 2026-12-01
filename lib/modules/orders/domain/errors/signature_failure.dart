import '../rules/signature_rules.dart';

enum SignatureFailure {
  /// Nome curto ou quadro vazio (veja [SignatureException.problems]).
  invalid,

  /// Quem está logado não registra esta ordem, ou ela já foi encerrada.
  notAllowed,

  /// Ainda falta checklist, observação ou foto para concluir.
  notReady,

  /// A assinatura desta ordem já chegou ao servidor e não muda mais.
  alreadySent,

  /// A assinatura está sendo enviada agora: o servidor pode já tê-la
  /// recebido, então ela não pode ser trocada. Se o envio falhar, dá para
  /// tentar de novo.
  sending,

  /// O aparelho não conseguiu gravar a imagem ou o registro.
  storage,
}

class SignatureException implements Exception {
  const SignatureException(this.failure, {this.problems = const []});

  final SignatureFailure failure;
  final List<SignatureProblem> problems;

  @override
  String toString() => 'SignatureException($failure, $problems)';
}
