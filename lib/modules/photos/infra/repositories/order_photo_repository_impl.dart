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
  Future<void> add(OrderPhoto photo, {required String createdBy}) =>
      _db.photosDao.upsert(
        local.PhotosCompanion.insert(
          id: photo.id,
          orderId: photo.orderId,
          storagePath: photo.storagePath,
          localPath: Value(photo.localPath),
          kind: Value(_kindToLocal(photo.kind)),
          takenAt: Value(photo.takenAt),
          createdBy: Value(createdBy),
          uploadStatus: const Value(local.PhotoUploadStatus.pending),
        ),
      );

  @override
  Future<void> remove(String id) => _db.photosDao.deleteById(id);

  OrderPhoto _toEntity(local.Photo row) => OrderPhoto(
    id: row.id,
    orderId: row.orderId,
    localPath: row.localPath,
    storagePath: row.storagePath,
    kind: _kindFromLocal(row.kind),
    takenAt: row.takenAt,
    uploaded: row.uploadStatus == local.PhotoUploadStatus.uploaded,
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
