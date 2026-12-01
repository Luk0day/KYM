/// Confere no servidor se um código de loja já está em uso (B29). O banco do
/// aparelho só conhece as lojas que já baixou: outro gestor pode ter usado o
/// mesmo código, e o Postgres recusa o envio (`stores.code` é `unique`).
abstract class StoreCodeRemoteDataSource {
  /// Se [code] já é de outra loja (sem diferenciar maiúsculas), ignorando a
  /// loja [exceptId]. Lança sem internet ou com erro do servidor.
  Future<bool> isCodeTaken(String code, {String? exceptId});
}
