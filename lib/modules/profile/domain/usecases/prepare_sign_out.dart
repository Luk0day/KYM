import '../../../sync/domain/entities/unsent_operations.dart';
import '../../../sync/domain/services/sync_gateway.dart';

/// Quantas operações ainda não chegaram ao servidor: se houver alguma, sair
/// (e limpar o banco local) as perderia, então o perfil pede confirmação.
/// Separa as do usuário atual das de outros usuários do aparelho.
class CountUnsentOperations {
  CountUnsentOperations(this._gateway);

  final SyncGateway _gateway;

  Future<UnsentOperations> call() => _gateway.countUnsent();
}

/// "Sincronizar e sair": envia o que der e devolve o que ainda ficou. Só
/// sai se não sobrar nada.
class SyncBeforeSignOut {
  SyncBeforeSignOut(this._gateway);

  final SyncGateway _gateway;

  Future<UnsentOperations> call() async {
    await _gateway.syncNow();
    return _gateway.countUnsent();
  }
}
