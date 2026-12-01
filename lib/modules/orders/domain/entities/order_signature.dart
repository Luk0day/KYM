/// Assinatura do responsável pela loja, coletada no aparelho do técnico
/// (B39).
class OrderSignature {
  const OrderSignature({
    required this.orderId,
    required this.signerName,
    required this.signedAt,
    required this.sent,
  });

  final String orderId;
  final String signerName;
  final DateTime signedAt;

  /// A linha já chegou ao servidor. A partir daí ela é final: a RLS não deixa
  /// o técnico trocar a assinatura.
  final bool sent;
}
