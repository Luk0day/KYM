import '../../../../app/database/app_database.dart' as local;
import '../../domain/entities/visit.dart';
import '../../domain/repositories/visit_repository.dart';

class VisitRepositoryImpl implements VisitRepository {
  VisitRepositoryImpl(this._db, {required this._idGenerator});

  final local.AppDatabase _db;
  final String Function() _idGenerator;

  @override
  Future<Visit?> findOpen(String technicianId) async {
    final row = await _db.visitsDao.findOpenOf(technicianId);
    return row == null ? null : _toEntity(row);
  }

  @override
  Stream<Visit?> watchOpen(String technicianId) => _db.visitsDao
      .watchOpenOf(technicianId)
      .map((row) => row == null ? null : _toEntity(row));

  @override
  Future<Visit> checkIn({
    required String storeId,
    required String technicianId,
    required DateTime at,
  }) async {
    final id = _idGenerator();
    await _db.transaction<void>(() async {
      await _db.visitsDao.insertVisit(
        local.VisitsCompanion.insert(
          id: id,
          storeId: storeId,
          technicianId: technicianId,
          checkedInAt: at,
        ),
      );
      await _db.outboxDao.enqueue(
        operation: local.OutboxOperation.insert,
        entity: local.OutboxEntity.visit,
        entityId: id,
        // O RLS só aceita a visita enviada pelo próprio técnico.
        userId: technicianId,
        payload: {
          'id': id,
          'store_id': storeId,
          'technician_id': technicianId,
          'checked_in_at': at.toUtc().toIso8601String(),
        },
      );
    });
    return Visit(
      id: id,
      storeId: storeId,
      technicianId: technicianId,
      checkedInAt: at,
    );
  }

  @override
  Future<Visit> checkOut(Visit visit, DateTime at) async {
    await _db.transaction<void>(() async {
      final changed = await _db.visitsDao.closeVisit(visit.id, at);
      // Já fechada (outra tela, toque duplo): não enfileira de novo.
      if (changed == 0) return;
      await _db.outboxDao.enqueue(
        operation: local.OutboxOperation.update,
        entity: local.OutboxEntity.visit,
        entityId: visit.id,
        userId: visit.technicianId,
        payload: {'checked_out_at': at.toUtc().toIso8601String()},
      );
    });
    final row = await _db.visitsDao.findById(visit.id);
    return row == null
        ? Visit(
            id: visit.id,
            storeId: visit.storeId,
            technicianId: visit.technicianId,
            checkedInAt: visit.checkedInAt,
            checkedOutAt: at,
          )
        : _toEntity(row);
  }

  Visit _toEntity(local.Visit row) => Visit(
    id: row.id,
    storeId: row.storeId,
    technicianId: row.technicianId,
    checkedInAt: row.checkedInAt,
    checkedOutAt: row.checkedOutAt,
  );
}
