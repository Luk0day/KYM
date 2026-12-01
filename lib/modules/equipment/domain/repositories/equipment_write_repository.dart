import '../entities/equipment.dart';
import '../entities/equipment_draft.dart';

/// Cadastro e edição de equipamentos (B29), no banco local e na outbox na
/// mesma transação. Equipamentos não são excluídos nesta versão, para
/// preservar o histórico.
abstract class EquipmentWriteRepository {
  /// Cria com id e `qr_token` gerados no aparelho.
  Future<Equipment> create(EquipmentDraft draft, {required String actorId});

  /// Lança [StateError] se o equipamento não existe no banco local.
  Future<Equipment> update(
    String id,
    EquipmentDraft draft, {
    required String actorId,
  });
}
