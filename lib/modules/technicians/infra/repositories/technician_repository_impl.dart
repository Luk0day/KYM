import '../../domain/entities/technician.dart';
import '../../domain/errors/technician_failure.dart';
import '../../domain/repositories/technician_repository.dart';
import '../datasources/technician_datasource.dart';
import '../models/technician_model.dart';

class TechnicianRepositoryImpl implements TechnicianRepository {
  TechnicianRepositoryImpl(this._dataSource);

  final TechnicianDataSource _dataSource;

  @override
  Future<List<Technician>> listByStore(String storeId) async {
    try {
      final rows = await _dataSource.fetchByStore(storeId);
      return rows.map(TechnicianModel.fromProfile).toList();
    } on TechnicianFailure {
      rethrow;
    } catch (_) {
      throw const TechnicianFailure(TechnicianFailureType.unexpected);
    }
  }
}
