import '../entities/store_assignments.dart';

/// Atribuição de técnicos e lojistas às lojas (`store_assignments`). A leitura
/// é online (os perfis não ficam no aparelho); a gravação vai para a outbox.
abstract class StoreAssignmentRepository {
  /// Lança `StoreAssignmentsException` sem internet ou com erro do servidor.
  Future<StoreAssignments> load(String storeId);

  /// Enfileira a inclusão de [added] e a remoção de [removed]. Antes, descarta
  /// as alterações desta loja que esgotaram as tentativas: elas seguram a fila
  /// e a lista atual do gestor as substitui.
  Future<void> save(
    String storeId, {
    required Set<String> added,
    required Set<String> removed,
    required String actorId,
  });
}
