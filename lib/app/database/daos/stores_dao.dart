import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables.dart';

part 'stores_dao.g.dart';

@DriftAccessor(tables: [Stores])
class StoresDao extends DatabaseAccessor<AppDatabase> with _$StoresDaoMixin {
  StoresDao(super.db);

  Future<void> upsert(Insertable<Store> store) =>
      into(stores).insertOnConflictUpdate(store);

  Future<Store?> findById(String id) =>
      (select(stores)..where((s) => s.id.equals(id))).getSingleOrNull();

  Future<Store?> findByQrToken(String qrToken) => (select(
    stores,
  )..where((s) => s.qrToken.equals(qrToken))).getSingleOrNull();

  Future<List<Store>> listAll() =>
      (select(stores)..orderBy([(s) => OrderingTerm.asc(s.name)])).get();

  Stream<List<Store>> watchAll() =>
      (select(stores)..orderBy([(s) => OrderingTerm.asc(s.name)])).watch();

  Stream<Store?> watchById(String id) =>
      (select(stores)..where((s) => s.id.equals(id))).watchSingleOrNull();

  /// Se outra loja (que não [exceptId]) já usa [code], sem diferenciar
  /// maiúsculas.
  Future<bool> isCodeTaken(String code, {String? exceptId}) async {
    final query = select(stores)
      ..where((s) => s.code.lower().equals(code.toLowerCase()));
    if (exceptId != null) query.where((s) => s.id.equals(exceptId).not());
    return (await (query..limit(1)).get()).isNotEmpty;
  }
}
