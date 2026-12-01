import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables.dart';

part 'visits_dao.g.dart';

@DriftAccessor(tables: [Visits])
class VisitsDao extends DatabaseAccessor<AppDatabase> with _$VisitsDaoMixin {
  VisitsDao(super.db);

  SimpleSelectStatement<$VisitsTable, Visit> _allOpenOf(String technicianId) =>
      select(visits)
        ..where(
          (v) => v.technicianId.equals(technicianId) & v.checkedOutAt.isNull(),
        )
        ..orderBy([(v) => OrderingTerm.desc(v.checkedInAt)]);

  SimpleSelectStatement<$VisitsTable, Visit> _openOf(String technicianId) =>
      _allOpenOf(technicianId)..limit(1);

  /// Visitas abertas do técnico, da mais recente para a mais antiga. É uma só,
  /// a não ser que a baixada traga outra, aberta em outro aparelho.
  Future<List<Visit>> listOpenOf(String technicianId) =>
      _allOpenOf(technicianId).get();

  /// Visita aberta mais recente do técnico, em qualquer loja.
  Future<Visit?> findOpenOf(String technicianId) =>
      _openOf(technicianId).getSingleOrNull();

  Stream<Visit?> watchOpenOf(String technicianId) =>
      _openOf(technicianId).watchSingleOrNull();

  Future<Visit?> findById(String id) =>
      (select(visits)..where((v) => v.id.equals(id))).getSingleOrNull();

  Future<void> insertVisit(VisitsCompanion visit) => into(visits).insert(visit);

  /// Fecha a visita. Devolve quantas linhas mudaram (0 se já estava fechada).
  Future<int> closeVisit(String id, DateTime at) =>
      (update(visits)..where((v) => v.id.equals(id) & v.checkedOutAt.isNull()))
          .write(VisitsCompanion(checkedOutAt: Value(at)));
}
