import '../repositories/auth_repository.dart';

class UpdatePassword {
  UpdatePassword(this._repository);

  final AuthRepository _repository;

  /// Define a nova senha e encerra a sessão de recuperação, para o usuário
  /// entrar de novo com a senha nova. Uma falha ao sair não desfaz a troca.
  ///
  /// Não apaga os dados locais de propósito: a recuperação pode ser do mesmo
  /// usuário com operações ainda não enviadas (sessão expirada offline), e
  /// apagar as perderia. Dados de outro usuário são tratados pela baixada
  /// completa na troca de usuário (B20) e pelo logout (B16).
  Future<void> call({required String password}) async {
    await _repository.updatePassword(password: password);
    try {
      await _repository.signOut();
    } on Object {
      return;
    }
  }
}
