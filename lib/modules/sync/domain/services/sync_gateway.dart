import '../entities/sync_activity.dart';
import '../entities/sync_conflict_notice.dart';
import '../entities/unsent_operations.dart';

/// A sincronização do app vista pelo indicador: fila local e serviço.
abstract interface class SyncGateway {
  /// Operações que ainda não chegaram ao servidor (pendentes, em envio ou
  /// recusadas).
  Stream<int> watchPendingCount();

  /// Quantas operações ainda não chegaram ao servidor, separando as do
  /// usuário logado das de outros usuários do aparelho (que ele não pode
  /// enviar). Usado ao sair (B16); o indicador usa [watchPendingCount].
  Future<UnsentOperations> countUnsent();

  /// Operações recusadas pelo servidor.
  Stream<int> watchFailedCount();

  /// O estado atual do serviço e cada mudança dele.
  Stream<SyncActivity> watchActivity();

  /// Envia a fila e baixa as novidades. Com [full], a baixada é a
  /// reconciliação completa, que também tira o que sumiu do servidor
  /// ("Sincronizar agora" do perfil, B16). Não lança por falta de rede: o
  /// resultado aparece em [watchActivity].
  Future<void> syncNow({bool full = false});

  /// Devolve à fila, com as tentativas zeradas, as operações recusadas.
  Future<void> retryFailed();

  /// Alterações locais descartadas por conflito que o usuário ainda não viu
  /// (B22), da mais nova à mais antiga.
  Stream<List<SyncConflictNotice>> watchConflicts();

  /// Marca todos os avisos de conflito como vistos.
  Future<void> dismissConflicts();
}
