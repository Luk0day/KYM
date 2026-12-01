import '../entities/technician.dart';

abstract class TechnicianRepository {
  /// Técnicos atribuídos à loja. Consulta online; lança `TechnicianFailure`.
  Future<List<Technician>> listByStore(String storeId);
}
