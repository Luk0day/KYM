import 'dart:convert';

import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables.dart';

part 'outbox_dao.g.dart';

/// Fila de operações feitas offline. Este DAO enfileira e controla o estado
/// dos itens; quem lê a fila e envia ao Supabase é o `SyncService` (B19).
@DriftAccessor(tables: [Outbox])
class OutboxDao extends DatabaseAccessor<AppDatabase> with _$OutboxDaoMixin {
  OutboxDao(super.db);

  /// Estados que ainda precisam chegar ao servidor.
  static const _unsent = [
    OutboxStatus.pending,
    OutboxStatus.processing,
    OutboxStatus.failed,
  ];

  /// Enfileira uma operação e devolve o id do item. [userId] é quem fez a
  /// operação: só com ele logado o item é enviado.
  Future<int> enqueue({
    required OutboxOperation operation,
    required OutboxEntity entity,
    required String entityId,
    required Map<String, Object?> payload,
    required String? userId,
  }) =>
      into(outbox).insert(
        OutboxCompanion.insert(
          operation: operation,
          entity: entity,
          entityId: entityId,
          payload: jsonEncode(payload),
          userId: Value(userId),
        ),
      );

  Future<OutboxEntry?> findById(int id) =>
      (select(outbox)..where((o) => o.id.equals(id))).getSingleOrNull();

  /// Itens pendentes na ordem em que foram criados.
  Future<List<OutboxEntry>> listPending() => (select(outbox)
        ..where((o) => o.status.equalsValue(OutboxStatus.pending))
        ..orderBy(_creationOrder))
      .get();

  /// Itens que ainda não chegaram ao servidor (pendentes, em envio ou falhos),
  /// na ordem da fila; com [entity], só os dela. O pull (B20) não sobrescreve
  /// os registros a que eles se referem, e as atribuições (B29) mostram o que
  /// foi feito offline e só não subiu ainda.
  Future<List<OutboxEntry>> listUnsent([OutboxEntity? entity]) =>
      (select(outbox)
            ..where((o) {
              final unsent = o.status.isIn(_unsent.map((s) => s.name));
              return entity == null
                  ? unsent
                  : unsent & o.entity.equalsValue(entity);
            })
            ..orderBy(_creationOrder))
          .get();

  /// Itens que podem ser enviados: pendentes e falhos que ainda têm
  /// tentativas, na ordem em que foram criados. A espera entre tentativas é
  /// decidida por quem processa a fila.
  Future<List<OutboxEntry>> listRetryable({required int maxAttempts}) =>
      (select(outbox)
            ..where(
              (o) =>
                  o.status.equalsValue(OutboxStatus.pending) |
                  (o.status.equalsValue(OutboxStatus.failed) &
                      o.attempts.isSmallerThanValue(maxAttempts)),
            )
            ..orderBy(_creationOrder))
          .get();

  /// Itens falhos que esgotaram as tentativas e só voltam por ação manual.
  Future<List<OutboxEntry>> listExhausted({required int maxAttempts}) =>
      (select(outbox)
            ..where(
              (o) =>
                  o.status.equalsValue(OutboxStatus.failed) &
                  o.attempts.isBiggerOrEqualValue(maxAttempts),
            )
            ..orderBy(_creationOrder))
          .get();

  /// Não grava [Outbox.lastAttemptAt]: só conta como tentativa o envio que
  /// termina (concluído ou falho). Se a rede cair, o item volta com [release]
  /// sem mexer na espera entre tentativas.
  ///
  /// Devolve `false` se o item não está mais na fila (foi descartado com
  /// [discardUnsent] depois de lido): nesse caso não pode ser enviado.
  Future<bool> markProcessing(int id) async =>
      await _setStatus(id, OutboxStatus.processing) > 0;

  /// Tira da fila o que ainda não chegou ao servidor sobre um registro, para
  /// desfazer algo que só existe no aparelho. Devolve `false`, sem tirar nada,
  /// se algum item dele está sendo enviado agora.
  Future<bool> discardUnsent(OutboxEntity entity, String entityId) =>
      transaction(() async {
        final items = await (select(outbox)
              ..where(
                (o) =>
                    o.entity.equalsValue(entity) &
                    o.entityId.equals(entityId) &
                    o.status.isIn(_unsent.map((s) => s.name)),
              ))
            .get();
        if (items.any((o) => o.status == OutboxStatus.processing)) return false;
        await (delete(outbox)..where((o) => o.id.isIn(items.map((i) => i.id))))
            .go();
        return true;
      });

  /// Marca como concluído e grava a hora do envio, usada pela limpeza.
  Future<void> markDone(int id, {DateTime? at}) =>
      (update(outbox)..where((o) => o.id.equals(id))).write(
        OutboxCompanion(
          status: const Value(OutboxStatus.done),
          lastAttemptAt: Value(at ?? DateTime.now()),
        ),
      );

  /// Marca o item como concluído e grava [syncedAt] no registro local a que
  /// ele se refere, na mesma transação. Exclusões não têm registro a marcar.
  Future<void> markDoneAndSynced(OutboxEntry entry, DateTime syncedAt) =>
      transaction(() async {
        await markDone(entry.id, at: syncedAt);
        if (entry.operation != OutboxOperation.delete) {
          await _markEntitySynced(entry.entity, entry.entityId, syncedAt);
        }
      });

  /// Conflito com o servidor (B22): a alteração local é descartada. Numa só
  /// transação, o item vira concluído (não volta à fila) guardando o motivo,
  /// o aviso para o usuário é registrado e a tabela do servidor fica marcada
  /// para reconciliação completa, que traz a versão do servidor por cima da
  /// local, mesmo que ela seja mais antiga que a marca da baixada.
  ///
  /// Os itens de [discard] (os que dependiam do registro, quando ele saiu do
  /// alcance do usuário) são descartados junto, sem aviso próprio: o aviso do
  /// registro já cobre o que se perdeu.
  Future<void> markConflict(
    OutboxEntry entry,
    String reason, {
    required String remoteTable,
    required DateTime at,
    required String userId,
    Iterable<int> discard = const [],
  }) =>
      transaction(() async {
        await (update(outbox)..where((o) => o.id.equals(entry.id))).write(
          OutboxCompanion(
            status: const Value(OutboxStatus.done),
            lastError: Value('conflito: $reason'),
            lastAttemptAt: Value(at),
          ),
        );
        if (discard.isNotEmpty) {
          await (update(outbox)..where((o) => o.id.isIn(discard))).write(
            OutboxCompanion(
              status: const Value(OutboxStatus.done),
              lastError: Value(
                'conflito: ${entry.entity.name} ${entry.entityId}: $reason',
              ),
              lastAttemptAt: Value(at),
            ),
          );
        }
        await attachedDatabase.syncConflictsDao.record(
          entity: entry.entity,
          entityId: entry.entityId,
          reason: reason,
          at: at,
          userId: userId,
        );
        if (entry.entity == OutboxEntity.signature) {
          // A ordem já tem outra assinatura no servidor (B39). A linha local
          // sai: a reconciliação traz a do servidor no lugar, e o PNG local
          // (de outro desenho) nunca sobe por cima do que já está lá. O
          // trigger guarda o arquivo como órfão.
          final db = attachedDatabase;
          await (db.delete(db.signatures)
                ..where((s) => s.id.equals(entry.entityId)))
              .go();
        }
        await attachedDatabase.pullDao.requestFullPull(remoteTable);
      });

  /// Marca como falho, guarda o erro, soma uma tentativa e grava a hora dela
  /// (base da espera até a próxima).
  Future<void> markFailed(int id, String error, {DateTime? at}) =>
      transaction(() async {
        final current =
            await (select(outbox)..where((o) => o.id.equals(id))).getSingle();
        await (update(outbox)..where((o) => o.id.equals(id))).write(
          OutboxCompanion(
            status: const Value(OutboxStatus.failed),
            attempts: Value(current.attempts + 1),
            lastError: Value(error),
            lastAttemptAt: Value(at ?? DateTime.now()),
          ),
        );
      });

  /// Devolve o item ao estado em que estava antes do envio, sem gastar
  /// tentativa nem mexer na hora da última tentativa. Usado quando a rede cai
  /// no meio do envio.
  Future<void> release(int id, OutboxStatus previous) =>
      _setStatus(id, previous);

  /// Itens que ficaram em `processing` (o app fechou no meio do envio) voltam
  /// a `pending`. Devolve quantos foram liberados.
  Future<int> resetProcessing() =>
      (update(outbox)
            ..where((o) => o.status.equalsValue(OutboxStatus.processing)))
          .write(const OutboxCompanion(status: Value(OutboxStatus.pending)));

  /// Ação manual (B16): devolve os falhos à fila com as tentativas zeradas.
  Future<int> resetFailed() =>
      (update(outbox)..where((o) => o.status.equalsValue(OutboxStatus.failed)))
          .write(
        const OutboxCompanion(
          status: Value(OutboxStatus.pending),
          attempts: Value(0),
          lastError: Value(null),
        ),
      );

  /// Apaga os itens [ids]: uma operação nova os substituiu (ex.: o gestor
  /// refez a atribuição que esgotou as tentativas, B29). Devolve quantos.
  Future<int> deleteItems(Iterable<int> ids) {
    final list = ids.toList();
    if (list.isEmpty) return Future.value(0);
    return (delete(outbox)..where((o) => o.id.isIn(list))).go();
  }

  /// Há uma operação de [entityId] sendo enviada agora (`processing`): o
  /// servidor pode já tê-la recebido, então ela não pode mais ser trocada.
  Future<bool> isSending({
    required OutboxEntity entity,
    required String entityId,
  }) async {
    final row = await (select(outbox)
          ..where(
            (o) =>
                o.entity.equalsValue(entity) &
                o.entityId.equals(entityId) &
                o.status.equalsValue(OutboxStatus.processing),
          )
          ..limit(1))
        .getSingleOrNull();
    return row != null;
  }

  /// Apaga as operações de [entityId] que ainda não subiram (pendentes ou
  /// falhas). Devolve quantas.
  Future<int> deleteUnsent({
    required OutboxEntity entity,
    required String entityId,
  }) =>
      (delete(outbox)..where(
            (o) =>
                o.entity.equalsValue(entity) &
                o.entityId.equals(entityId) &
                o.status.isIn([
                  OutboxStatus.pending.name,
                  OutboxStatus.failed.name,
                ]),
          ))
          .go();

  /// Leva [fields] para as operações de [entityId] que ainda não subiram
  /// (pendentes ou falhas; as em envio ficam como estão), só nas chaves que
  /// cada uma já tem, e devolve as falhas à fila com as tentativas zeradas.
  ///
  /// Corrige o que o servidor recusou: uma loja criada com código repetido
  /// (23505) falha em toda tentativa com o payload antigo e segura as edições
  /// seguintes da mesma loja. Editar o código reescreve o insert (B29).
  /// Devolve quantos itens mudaram.
  Future<int> rewriteUnsent({
    required OutboxEntity entity,
    required String entityId,
    required Map<String, Object?> fields,
  }) =>
      transaction(() async {
        final rows = await (select(outbox)
              ..where(
                (o) =>
                    o.entity.equalsValue(entity) &
                    o.entityId.equals(entityId) &
                    o.status.isIn([
                      OutboxStatus.pending.name,
                      OutboxStatus.failed.name,
                    ]),
              ))
            .get();
        var changed = 0;
        for (final row in rows) {
          final Object? decoded;
          try {
            decoded = jsonDecode(row.payload);
          } on FormatException {
            continue;
          }
          if (decoded is! Map<String, dynamic>) continue;
          final keys = fields.keys.where(decoded.containsKey).toList();
          final retry = row.status == OutboxStatus.failed;
          if (keys.isEmpty && !retry) continue;
          for (final key in keys) {
            decoded[key] = fields[key];
          }
          await (update(outbox)..where((o) => o.id.equals(row.id))).write(
            OutboxCompanion(
              payload: Value(jsonEncode(decoded)),
              status: const Value(OutboxStatus.pending),
              attempts: retry ? const Value(0) : const Value.absent(),
              lastError: retry ? const Value(null) : const Value.absent(),
            ),
          );
          changed++;
        }
        return changed;
      });

  /// Se alguma operação de [entityId] que ainda não subiu foi recusada pelo
  /// servidor com o SQLSTATE [code] (ex.: `23505`, valor repetido).
  Stream<bool> watchRejection({
    required OutboxEntity entity,
    required String entityId,
    required String code,
  }) =>
      (select(outbox)
            ..where(
              (o) =>
                  o.entity.equalsValue(entity) &
                  o.entityId.equals(entityId) &
                  o.status.equalsValue(OutboxStatus.failed) &
                  o.lastError.like('[$code]%'),
            )
            ..limit(1))
          .watch()
          .map((rows) => rows.isNotEmpty);

  /// Apaga os itens concluídos antes de [olderThan] (pela data do último
  /// envio; sem ela, pela de criação). Devolve quantos foram apagados.
  Future<int> purgeDone({required DateTime olderThan}) =>
      (delete(outbox)
            ..where(
              (o) =>
                  o.status.equalsValue(OutboxStatus.done) &
                  coalesce([o.lastAttemptAt, o.createdAt])
                      .isSmallerThanValue(olderThan),
            ))
          .go();

  /// Quantos itens ainda não chegaram ao servidor (pendentes, em envio ou
  /// falhos). Alimenta o indicador de sync (B21).
  Stream<int> watchPendingCount() => _watchCount(
        outbox.status.isIn(_unsent.map((s) => s.name)),
      );

  /// Os mesmos itens de [watchPendingCount], divididos por dono (B16): `own`
  /// são os de [userId] e os sem dono (o `SyncService` os envia com quem
  /// estiver logado); `others` são os de outro usuário. Sem [userId], tudo
  /// é `own`. `refused` são os de `own` que o servidor recusou (falhos):
  /// tentar de novo pode não resolver, e não é questão de conexão.
  Future<({int own, int others, int refused})> countUnsentByOwner(
    String? userId,
  ) async {
    final count = outbox.id.count();
    final isOthers = userId == null
        ? const Constant<bool>(false)
        : outbox.userId.isNotNull() & outbox.userId.equals(userId).not();
    Future<int> countWhere(Expression<bool> filter) => (selectOnly(outbox)
          ..addColumns([count])
          ..where(outbox.status.isIn(_unsent.map((s) => s.name)) & filter))
        .map((row) => row.read(count) ?? 0)
        .getSingle();
    // Uma transação só, para as contagens verem o mesmo banco.
    return transaction(() async {
      final others = await countWhere(isOthers);
      final all = await countWhere(const Constant<bool>(true));
      final refused = await countWhere(
        isOthers.not() & outbox.status.equalsValue(OutboxStatus.failed),
      );
      return (own: all - others, others: others, refused: refused);
    });
  }

  /// Quantos itens falharam (inclui os que ainda vão ser tentados de novo).
  Stream<int> watchFailedCount() =>
      _watchCount(outbox.status.equalsValue(OutboxStatus.failed));

  /// Id do item mais recente da fila. Muda a cada enfileiramento, então serve
  /// de gatilho para enviar logo após uma operação feita com rede.
  Stream<int?> watchLastId() {
    final maxId = outbox.id.max();
    return (selectOnly(outbox)..addColumns([maxId]))
        .map((row) => row.read(maxId))
        .watchSingle()
        .distinct();
  }

  Stream<int> _watchCount(Expression<bool> filter) {
    final count = outbox.id.count();
    return (selectOnly(outbox)
          ..addColumns([count])
          ..where(filter))
        .map((row) => row.read(count) ?? 0)
        .watchSingle()
        .distinct();
  }

  Future<void> _markEntitySynced(
    OutboxEntity entity,
    String id,
    DateTime at,
  ) {
    final db = attachedDatabase;
    return switch (entity) {
      OutboxEntity.store => (db.update(db.stores)
            ..where((t) => t.id.equals(id)))
          .write(StoresCompanion(syncedAt: Value(at))),
      OutboxEntity.equipment => (db.update(db.equipments)
            ..where((t) => t.id.equals(id)))
          .write(EquipmentsCompanion(syncedAt: Value(at))),
      OutboxEntity.maintenanceOrder => (db.update(db.maintenanceOrders)
            ..where((t) => t.id.equals(id)))
          .write(MaintenanceOrdersCompanion(syncedAt: Value(at))),
      OutboxEntity.photo => (db.update(db.photos)
            ..where((t) => t.id.equals(id)))
          .write(PhotosCompanion(syncedAt: Value(at))),
      OutboxEntity.visit => (db.update(db.visits)
            ..where((t) => t.id.equals(id)))
          .write(VisitsCompanion(syncedAt: Value(at))),
      OutboxEntity.checklistItem => (db.update(db.checklistItems)
            ..where((t) => t.id.equals(id)))
          .write(ChecklistItemsCompanion(syncedAt: Value(at))),
      OutboxEntity.signature => (db.update(db.signatures)
            ..where((t) => t.id.equals(id)))
          .write(SignaturesCompanion(syncedAt: Value(at))),
      // Sem espelho local: não há registro a marcar.
      OutboxEntity.storeAssignment => Future<int>.value(0),
    };
  }

  /// Pelo id (autoincremento), não pelo `createdAt`: o relógio do aparelho
  /// pode voltar, e um update passaria na frente do insert do mesmo registro.
  static List<OrderClauseGenerator<$OutboxTable>> get _creationOrder => [
        (o) => OrderingTerm.asc(o.id),
      ];

  Future<int> _setStatus(int id, OutboxStatus status) =>
      (update(outbox)..where((o) => o.id.equals(id)))
          .write(OutboxCompanion(status: Value(status)));
}
