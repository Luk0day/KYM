/// Devolve as linhas de `profiles` (`id`, `full_name`) dos técnicos
/// atribuídos à loja. Erros de rede ou do servidor saem como
/// `TechnicianFailure`.
abstract class TechnicianDataSource {
  Future<List<Map<String, dynamic>>> fetchByStore(String storeId);
}
