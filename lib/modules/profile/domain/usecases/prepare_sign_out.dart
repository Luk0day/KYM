import '../../../sync/domain/entities/unsent_operations.dart';
import '../../../sync/domain/services/draft_flusher.dart';
import '../../../sync/domain/services/sync_gateway.dart';

/// Quantas operações ainda não chegaram ao servidor: se houver alguma, sair
/// (e limpar o banco local) as perderia, então o perfil pede confirmação.
/// Separa as do usuário atual das de outros usuários do aparelho. Antes de
/// contar, leva à fila os rascunhos que ainda estão só no banco (o registro
/// de manutenção aberto quando o sistema encerrou o app, B36): sem isso, eles
/// não contariam e a limpeza os apagaria sem aviso.
class CountUnsentOperations {
  CountUnsentOperations(this._gateway, this._drafts);

  final SyncGateway _gateway;
  final DraftFlusher _drafts;

  Future<UnsentOperations> call() async {
    await _drafts.flush();
    return _gateway.countUnsent();
  }
}

/// "Sincronizar e sair": envia o que der e devolve o que ainda ficou. Só
/// sai se não sobrar nada.
///
/// Tenta tudo de novo, como o "Tentar de novo" do indicador: o que esgotou
/// as tentativas ou ainda espera o intervalo também vai. A baixada é a
/// completa, que preenche o dono das fotos antigas sem dono (só assim o
/// envio dos arquivos as sobe). O que sobrar recusado aparece separado, sem
/// falar de conexão.
class SyncBeforeSignOut {
  SyncBeforeSignOut(this._gateway, this._drafts);

  final SyncGateway _gateway;
  final DraftFlusher _drafts;

  Future<UnsentOperations> call() async {
    await _drafts.flush();
    await _gateway.retryFailed();
    await _gateway.syncNow(full: true);
    return _gateway.countUnsent();
  }
}
