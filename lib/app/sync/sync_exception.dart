/// Erros que o envio de uma operação ao servidor pode lançar. A origem
/// (Supabase, rede) é traduzida para um destes dois tipos, porque a fila reage
/// de forma diferente a cada um.
sealed class SyncException implements Exception {
  const SyncException(this.message);

  final String message;
}

/// Falha passageira: sem internet, tempo esgotado, servidor fora do ar ou
/// sessão a renovar. O processamento para e a fila espera a próxima conexão,
/// sem gastar tentativas.
class SyncNetworkException extends SyncException {
  const SyncNetworkException(super.message);

  @override
  String toString() => 'Falha de rede: $message';
}

/// A rede respondeu, mas o envio não terminou no prazo (conexão lenta, arquivo
/// grande). Para a fila é igual a [SyncNetworkException]; o envio dos arquivos
/// (B23) gasta uma tentativa e passa ao próximo, para um arquivo que nunca
/// cabe no prazo não segurar os outros.
class SyncTimeoutException extends SyncNetworkException {
  const SyncTimeoutException(super.message);

  @override
  String toString() => 'Tempo esgotado: $message';
}

/// A sincronização foi pausada no meio da rodada (logout, B16). Para quem
/// trata o erro é como a rede caindo: para sem gastar tentativa e sem gravar
/// a resposta que não chegou.
class SyncPausedException extends SyncNetworkException {
  const SyncPausedException() : super('sincronização pausada');
}

/// O servidor recusou a operação: RLS, restrição violada, payload inválido.
/// O item é marcado como falho e a fila segue.
class SyncServerException extends SyncException {
  const SyncServerException(super.message, {this.code});

  /// Código do erro (por exemplo o SQLSTATE `42501` de RLS), quando houver.
  final String? code;

  @override
  String toString() =>
      code == null ? 'Erro do servidor: $message' : '[$code] $message';
}

/// O servidor recusou a operação porque o registro mudou de um jeito que
/// não admite a alteração local (por exemplo, ordem concluída ou cancelada
/// por outra pessoa, B22). Não adianta tentar de novo: a alteração local é
/// descartada, a versão do servidor substitui a local e o usuário é avisado.
class SyncConflictException extends SyncServerException {
  const SyncConflictException(super.message, {this.unreachable = false})
      : super(code: conflictCode);

  /// SQLSTATE levantado pelo trigger `guard_closed_order` no Supabase.
  static const conflictCode = 'KY409';

  /// O registro saiu do alcance do usuário (reatribuído ou apagado), não só
  /// mudou. O que mais estiver na fila dependendo dele também é descartado.
  final bool unreachable;

  @override
  String toString() => 'Conflito: $message';
}
