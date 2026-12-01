import '../entities/store_assignments.dart';
import '../repositories/store_assignment_repository.dart';

class LoadStoreAssignments {
  LoadStoreAssignments(this._repository);

  final StoreAssignmentRepository _repository;

  Future<StoreAssignments> call(String storeId) => _repository.load(storeId);
}
