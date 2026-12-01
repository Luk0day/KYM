import '../../../sync/domain/services/sync_gateway.dart';

/// "Sincronizar agora" do perfil: envia a fila e faz a baixada completa, que
/// também tira do aparelho o que sumiu do servidor (B20).
class SyncNow {
  SyncNow(this._gateway);

  final SyncGateway _gateway;

  Future<void> call() => _gateway.syncNow(full: true);
}
