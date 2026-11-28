import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables.dart';

part 'photos_dao.g.dart';

@DriftAccessor(tables: [Photos])
class PhotosDao extends DatabaseAccessor<AppDatabase> with _$PhotosDaoMixin {
  PhotosDao(super.db);

  Future<void> upsert(Insertable<Photo> photo) =>
      into(photos).insertOnConflictUpdate(photo);

  Future<Photo?> findById(String id) =>
      (select(photos)..where((p) => p.id.equals(id))).getSingleOrNull();

  Future<List<Photo>> listByOrder(String orderId) => (select(photos)
        ..where((p) => p.orderId.equals(orderId))
        ..orderBy([(p) => OrderingTerm.asc(p.takenAt)]))
      .get();

  /// Quantas fotos a ordem tem no aparelho (B36).
  Stream<int> watchCountByOrder(String orderId) {
    final count = photos.id.count();
    return (selectOnly(photos)
          ..addColumns([count])
          ..where(photos.orderId.equals(orderId)))
        .map((row) => row.read(count) ?? 0)
        .watchSingle();
  }

  /// Fotos da ordem na ordem em que foram tiradas (B38).
  Stream<List<Photo>> watchByOrder(String orderId) => (select(photos)
        ..where((p) => p.orderId.equals(orderId))
        ..orderBy([(p) => OrderingTerm.asc(p.takenAt)]))
      .watch();

  Future<int> countByOrder(String orderId) {
    final count = photos.id.count();
    return (selectOnly(photos)
          ..addColumns([count])
          ..where(photos.orderId.equals(orderId)))
        .map((row) => row.read(count) ?? 0)
        .getSingle();
  }

  Future<int> deleteById(String id) =>
      (delete(photos)..where((p) => p.id.equals(id))).go();

  Future<List<Photo>> listByUploadStatus(PhotoUploadStatus status) =>
      (select(photos)..where((p) => p.uploadStatus.equalsValue(status))).get();

  Future<void> markUploadStatus(String id, PhotoUploadStatus status) =>
      (update(photos)..where((p) => p.id.equals(id)))
          .write(PhotosCompanion(uploadStatus: Value(status)));
}
