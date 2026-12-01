import 'package:drift/drift.dart';

import '../../../../app/database/app_database.dart' as local;
import '../../domain/entities/order_photo.dart';
import '../../domain/repositories/order_photo_repository.dart';

class OrderPhotoRepositoryImpl implements OrderPhotoRepository {
  OrderPhotoRepositoryImpl(this._db);

  final local.AppDatabase _db;

  @override
  Stream<List<OrderPhoto>> watchByOrder(String orderId) => _db.photosDao
      .watchByOrder(orderId)
      .map((rows) => rows.map(_toEntity).toList());

  @override
  Future<int> countByOrder(String orderId) =>
      _db.photosDao.countByOrder(orderId);

  @override
  Future<OrderPhoto?> findById(String id) async {
    final row = await _db.photosDao.findById(id);
    return row == null ? null : _toEntity(row);
  }

  @override
  Future<void> add(OrderPhoto photo, {required String createdBy}) {
    final kind = _kindToLocal(photo.kind);
    return _db.transaction<void>(() async {
      await _db.photosDao.upsert(
        local.PhotosCompanion.insert(
          id: photo.id,
          orderId: photo.orderId,
          storagePath: photo.storagePath,
          localPath: Value(photo.localPath),
          kind: Value(kind),
          takenAt: Value(photo.takenAt),
          createdBy: Value(createdBy),
          uploadStatus: const Value(local.PhotoUploadStatus.pending),
        ),
      );
      await _db.outboxDao.enqueue(
        operation: local.OutboxOperation.insert,
        entity: local.OutboxEntity.photo,
        entityId: photo.id,
        // O RLS só aceita a foto enviada por quem a tirou.
        userId: createdBy,
        payload: {
          'id': photo.id,
          'order_id': photo.orderId,
          'storage_path': photo.storagePath,
          'kind': kind.dbValue,
          'taken_at': photo.takenAt.toUtc().toIso8601String(),
          'created_by': createdBy,
        },
      );
    });
  }

  @override
  Future<bool> remove(String id) => _db.transaction(() async {
    // Conferido dentro da transação: o envio pode ter começado ou terminado
    // depois que a tela leu a foto.
    final row = await _db.photosDao.findById(id);
    if (row == null || !_toEntity(row).canDelete) return false;
    final discarded = await _db.outboxDao.discardUnsent(
      local.OutboxEntity.photo,
      id,
    );
    if (!discarded) return false;
    await _db.photosDao.deleteById(id);
    return true;
  });

  OrderPhoto _toEntity(local.Photo row) => OrderPhoto(
    id: row.id,
    orderId: row.orderId,
    localPath: row.localPath,
    storagePath: row.storagePath,
    kind: _kindFromLocal(row.kind),
    takenAt: row.takenAt,
    uploaded: row.uploadStatus == local.PhotoUploadStatus.uploaded,
    synced: row.syncedAt != null,
  );

  static local.PhotoKind _kindToLocal(ServicePhotoKind kind) => switch (kind) {
    ServicePhotoKind.chamado => local.PhotoKind.chamado,
    ServicePhotoKind.antes => local.PhotoKind.antes,
    ServicePhotoKind.depois => local.PhotoKind.depois,
  };

  static ServicePhotoKind _kindFromLocal(local.PhotoKind kind) =>
      switch (kind) {
        local.PhotoKind.chamado => ServicePhotoKind.chamado,
        local.PhotoKind.antes => ServicePhotoKind.antes,
        local.PhotoKind.depois => ServicePhotoKind.depois,
      };
}
