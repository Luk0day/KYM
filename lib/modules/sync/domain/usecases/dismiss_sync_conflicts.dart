import '../services/sync_gateway.dart';

/// "Entendi" do resumo: o usuário viu os avisos de conflito (B22).
class DismissSyncConflicts {
  DismissSyncConflicts(this._gateway);

  final SyncGateway _gateway;

  Future<void> call() => _gateway.dismissConflicts();
}
