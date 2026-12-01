import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables.dart';

part 'checklist_items_dao.g.dart';

/// Checklist das ordens (B36). Marcar um item só grava no aparelho e liga
/// [ChecklistItems.pendingPush]; quem leva à outbox é o envio do rascunho.
@DriftAccessor(tables: [ChecklistItems])
class ChecklistItemsDao extends DatabaseAccessor<AppDatabase>
    with _$ChecklistItemsDaoMixin {
  ChecklistItemsDao(super.db);

  Future<void> upsert(Insertable<ChecklistItem> item) =>
      into(checklistItems).insertOnConflictUpdate(item);

  Future<ChecklistItem?> findById(String id) =>
      (select(checklistItems)..where((c) => c.id.equals(id))).getSingleOrNull();

  /// Itens da ordem na ordem do modelo.
  Stream<List<ChecklistItem>> watchByOrder(String orderId) =>
      (select(checklistItems)
            ..where((c) => c.orderId.equals(orderId))
            ..orderBy([
              (c) => OrderingTerm.asc(c.position),
              (c) => OrderingTerm.asc(c.id),
            ]))
          .watch();

  Future<int> countByOrder(String orderId) async {
    final count = checklistItems.id.count();
    final row =
        await (selectOnly(checklistItems)
              ..addColumns([count])
              ..where(checklistItems.orderId.equals(orderId)))
            .getSingle();
    return row.read(count) ?? 0;
  }

  /// Grava a marcação no rascunho. Devolve quantas linhas mudaram (0 se o
  /// item não existe).
  Future<int> setDone(String id, bool done) =>
      (update(checklistItems)..where((c) => c.id.equals(id))).write(
        ChecklistItemsCompanion(
          done: Value(done),
          pendingPush: const Value(true),
        ),
      );

  /// Itens alterados no rascunho que ainda não foram enfileirados.
  Future<List<ChecklistItem>> listPendingPush(String orderId) =>
      (select(checklistItems)..where(
            (c) => c.orderId.equals(orderId) & c.pendingPush.equals(true),
          ))
          .get();

  /// Itens com marcação no rascunho, de todas as ordens. A baixada (B20) não
  /// os sobrescreve: o rascunho ainda não está na outbox.
  Future<List<ChecklistItem>> listAllPendingPush() => (select(
    checklistItems,
  )..where((c) => c.pendingPush.equals(true))).get();

  Future<void> clearPendingPush(String id) =>
      (update(checklistItems)..where((c) => c.id.equals(id))).write(
        const ChecklistItemsCompanion(pendingPush: Value(false)),
      );
}
