import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables.dart';

part 'photos_dao.g.dart';

@DriftAccessor(tables: [Photos, Outbox, MaintenanceOrders, OrphanFiles])
class PhotosDao extends DatabaseAccessor<AppDatabase> with _$PhotosDaoMixin {
  PhotosDao(super.db);

  /// Estados em que o arquivo ainda não chegou ao Storage e ainda pode
  /// chegar (`missing` fica de fora: o arquivo não existe mais).
  static const _notUploaded = [
    PhotoUploadStatus.pending,
    PhotoUploadStatus.uploading,
    PhotoUploadStatus.failed,
  ];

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

  // ---------------------------------------------------------------------
  // Envio dos arquivos (B23)
  // ---------------------------------------------------------------------

  /// A linha da foto já está no servidor: foi confirmada (tem `syncedAt`) e
  /// não há operação dela esperando na outbox. A política do Storage só
  /// aceita o arquivo depois da linha (`has_own_photo_record`).
  Expression<bool> _rowOnServer($PhotosTable p) =>
      p.syncedAt.isNotNull() &
      notExistsQuery(
        select(outbox)
          ..where(
            (o) =>
                o.entityId.equalsExp(p.id) &
                o.status.isNotValue(OutboxStatus.done.name),
          ),
      );

  /// Fotos cujo arquivo pode subir agora, na ordem em que foram tiradas: com
  /// arquivo local, ainda não enviadas, com a linha no servidor e tiradas
  /// por [userId] (a política do Storage exige que o dono envie). Falhas que
  /// esgotaram [maxAttempts] ficam de fora; a espera entre tentativas é
  /// decidida por quem envia.
  Future<List<Photo>> listUploadable({
    required String userId,
    required int maxAttempts,
  }) =>
      (select(photos)
            ..where(
              (p) =>
                  p.localPath.isNotNull() &
                  p.createdBy.equals(userId) &
                  (p.uploadStatus.equalsValue(PhotoUploadStatus.pending) |
                      (p.uploadStatus.equalsValue(PhotoUploadStatus.failed) &
                          p.uploadAttempts.isSmallerThanValue(maxAttempts))) &
                  _rowOnServer(p),
            )
            ..orderBy([
              (p) => OrderingTerm.asc(p.takenAt),
              (p) => OrderingTerm.asc(p.id),
            ]))
          .get();

  /// Fotos que ficaram em `uploading` (o app fechou no meio do envio)
  /// voltam a `pending`. Devolve quantas.
  Future<int> resetUploading() => (update(photos)
        ..where((p) => p.uploadStatus.equalsValue(PhotoUploadStatus.uploading)))
      .write(
    const PhotosCompanion(uploadStatus: Value(PhotoUploadStatus.pending)),
  );

  /// Concluído: arquivo no Storage.
  Future<void> markUploaded(String id, DateTime at) =>
      (update(photos)..where((p) => p.id.equals(id))).write(
        PhotosCompanion(
          uploadStatus: const Value(PhotoUploadStatus.uploaded),
          uploadError: const Value(null),
          lastUploadAt: Value(at),
          syncedAt: Value(at),
        ),
      );

  /// Falha: soma uma tentativa (ou esgota todas, com [exhaust], quando não
  /// adianta tentar de novo, como no arquivo local que sumiu).
  Future<void> markUploadFailed(
    String id,
    String error, {
    required DateTime at,
    int? exhaust,
  }) =>
      transaction(() async {
        final current = await findById(id);
        if (current == null) return;
        await (update(photos)..where((p) => p.id.equals(id))).write(
          PhotosCompanion(
            uploadStatus: const Value(PhotoUploadStatus.failed),
            uploadAttempts: Value(exhaust ?? current.uploadAttempts + 1),
            uploadError: Value(error),
            lastUploadAt: Value(at),
          ),
        );
      });

  /// Fim do envio sem sucesso e sem volta: [PhotoUploadStatus.missing]
  /// (o arquivo local não existe mais) ou [PhotoUploadStatus.rejected] (o
  /// Storage recusa o arquivo de vez). Fica fora das contagens e do "Tentar de
  /// novo"; o erro fica para o diagnóstico.
  Future<void> markUploadFinal(
    String id,
    PhotoUploadStatus status,
    String error, {
    required DateTime at,
  }) {
    assert(
      status == PhotoUploadStatus.missing ||
          status == PhotoUploadStatus.rejected,
    );
    return (update(photos)..where((p) => p.id.equals(id))).write(
      PhotosCompanion(
        uploadStatus: Value(status),
        uploadError: Value(error),
        lastUploadAt: Value(at),
      ),
    );
  }

  /// "Tentar de novo" (B21): devolve à fila os arquivos que falharam, com as
  /// tentativas zeradas.
  Future<int> resetFailedUploads() => (update(photos)
        ..where((p) => p.uploadStatus.equalsValue(PhotoUploadStatus.failed)))
      .write(
    const PhotosCompanion(
      uploadStatus: Value(PhotoUploadStatus.pending),
      uploadAttempts: Value(0),
      uploadError: Value(null),
    ),
  );

  /// Arquivos esperando envio cuja linha já está no servidor. Enquanto a linha
  /// (ou uma alteração dela) espera na outbox, ela já conta lá; assim cada
  /// foto conta uma vez só no indicador (B21).
  Stream<int> watchPendingUploadCount() => _watchCount(
        (p) =>
            p.localPath.isNotNull() &
            p.uploadStatus.isIn(_notUploaded.map((s) => s.name)) &
            _rowOnServer(p),
      );

  /// Os mesmos arquivos de [watchPendingUploadCount], divididos por dono
  /// (B16): `own` são os de [userId] e os sem dono; `others`, os de outro
  /// usuário, que só ele pode enviar. Sem [userId], tudo é `own`.
  ///
  /// Foto sem dono (`createdBy` nulo) conta como `own` porque é do usuário
  /// atual que a baixada completa a deixa ao preencher o dono. Até lá o envio
  /// dos arquivos não a sobe ([listUploadable] exige `createdBy == userId`),
  /// então ela entra também em `refused`, com as que o servidor recusou: não
  /// é questão de conexão.
  Future<({int own, int others, int refused})> countPendingUploadsByOwner(
    String? userId,
  ) async {
    final count = photos.id.count();
    final isOthers = userId == null
        ? const Constant<bool>(false)
        : photos.createdBy.isNotNull() & photos.createdBy.equals(userId).not();
    Future<int> countWhere(Expression<bool> filter) => (selectOnly(photos)
          ..addColumns([count])
          ..where(
            photos.localPath.isNotNull() &
                photos.uploadStatus.isIn(_notUploaded.map((s) => s.name)) &
                _rowOnServer(photos) &
                filter,
          ))
        .map((row) => row.read(count) ?? 0)
        .getSingle();
    // Uma transação só, para as contagens verem o mesmo banco.
    return transaction(() async {
      final others = await countWhere(isOthers);
      final all = await countWhere(const Constant<bool>(true));
      final refused = await countWhere(
        isOthers.not() &
            (photos.uploadStatus.equalsValue(PhotoUploadStatus.failed) |
                photos.createdBy.isNull()),
      );
      return (own: all - others, others: others, refused: refused);
    });
  }

  /// Arquivos cujo envio falhou.
  Stream<int> watchFailedUploadCount() => _watchCount(
        (p) =>
            p.localPath.isNotNull() &
            p.uploadStatus.equalsValue(PhotoUploadStatus.failed),
      );

  /// Fotos enviadas cujo arquivo local já pode ser apagado: a ordem está
  /// concluída ou cancelada e sincronizada (o PDF da B41 usa os arquivos
  /// locais até lá).
  Future<List<Photo>> listReleasable() {
    final query = select(photos).join([
      innerJoin(
        maintenanceOrders,
        maintenanceOrders.id.equalsExp(photos.orderId),
      ),
    ])
      ..where(
        photos.localPath.isNotNull() &
            photos.uploadStatus.equalsValue(PhotoUploadStatus.uploaded) &
            maintenanceOrders.status.isIn([
              OrderStatus.concluida.dbValue,
              OrderStatus.cancelada.dbValue,
            ]) &
            maintenanceOrders.syncedAt.isNotNull() &
            notExistsQuery(
              select(outbox)
                ..where(
                  (o) =>
                      o.entityId.equalsExp(maintenanceOrders.id) &
                      o.status.isNotValue(OutboxStatus.done.name),
                ),
            ),
      );
    return query.map((row) => row.readTable(photos)).get();
  }

  /// O arquivo local foi apagado: a foto passa a existir só no Storage.
  Future<void> clearLocalPath(String id) =>
      (update(photos)..where((p) => p.id.equals(id)))
          .write(const PhotosCompanion(localPath: Value(null)));

  /// Arquivos de fotos apagadas que já podem sair do aparelho: os que já
  /// estavam no Storage e os que nunca subiram mas foram apagados antes de
  /// [unsentBefore] (até lá, são a única cópia da foto). Um caminho que voltou
  /// a ser de uma foto ou de uma assinatura (o mesmo arquivo gravado de novo)
  /// deixa de ser órfão e sai da lista de vez.
  Future<List<String>> listReleasableOrphanFiles({
    required DateTime unsentBefore,
  }) =>
      transaction(() async {
        final db = attachedDatabase;
        await (delete(orphanFiles)
              ..where(
                (f) =>
                    existsQuery(
                      select(photos)
                        ..where((p) => p.localPath.equalsExp(f.path)),
                    ) |
                    // O PNG de uma assinatura (B39) mora em caminho próprio,
                    // mas também não pode ser apagado enquanto ela o usa.
                    existsQuery(
                      db.select(db.signatures)
                        ..where((s) => s.localPath.equalsExp(f.path)),
                    ),
              ))
            .go();
        final rows = await (select(orphanFiles)
              ..where(
                (f) =>
                    f.uploaded.equals(true) |
                    f.detectedAt.isSmallerThanValue(unsentBefore),
              ))
            .get();
        return [for (final row in rows) row.path];
      });

  /// Todos os arquivos órfãos ainda no aparelho, para diagnóstico e testes.
  Future<List<OrphanFile>> listOrphanFiles() => select(orphanFiles).get();

  /// O arquivo foi apagado do aparelho.
  Future<void> forgetOrphanFile(String path) =>
      (delete(orphanFiles)..where((f) => f.path.equals(path))).go();

  Stream<int> _watchCount(Expression<bool> Function($PhotosTable p) filter) {
    final count = photos.id.count();
    return (selectOnly(photos)
          ..addColumns([count])
          ..where(filter(photos)))
        .map((row) => row.read(count) ?? 0)
        .watchSingle()
        .distinct();
  }
}
