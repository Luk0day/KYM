import '../entities/technician.dart';
import '../repositories/technician_repository.dart';

class ListStoreTechnicians {
  ListStoreTechnicians(this._repository);

  final TechnicianRepository _repository;

  /// Em ordem alfabética, sem diferenciar maiúsculas.
  Future<List<Technician>> call(String storeId) async {
    final technicians = await _repository.listByStore(storeId);
    return [...technicians]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }
}
