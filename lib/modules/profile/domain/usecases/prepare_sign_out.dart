import '../../../sync/domain/services/sync_gateway.dart';

/// Quantas operações ainda não chegaram ao servidor: se houver alguma, sair
/// (e limpar o banco local) as perderia, então o perfil pede confirmação.
class CountUnsentOperations {
  CountUnsentOperations(this._gateway);

  final SyncGateway _gateway;

  Future<int> call() => _gateway.watchPendingCount().first;
}

/// "Sincronizar e sair": envia o que der e devolve quantas operações ainda
/// ficaram. Só sai se for zero.
class SyncBeforeSignOut {
  SyncBeforeSignOut(this._gateway);

  final SyncGateway _gateway;

  Future<int> call() async {
    await _gateway.syncNow();
    return _gateway.watchPendingCount().first;
  }
}
