import '../services/sync_gateway.dart';

/// "Tentar de novo" do resumo: devolve à fila as operações recusadas (mesmo
/// as que esgotaram as tentativas) e sincroniza.
class RetrySync {
  RetrySync(this._gateway);

  final SyncGateway _gateway;

  Future<void> call() async {
    await _gateway.retryFailed();
    await _gateway.syncNow();
  }
}
