import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables.dart';

part 'signatures_dao.g.dart';

/// Assinaturas das ordens (B39): a linha vai pela outbox e o PNG sobe depois,
/// com as mesmas regras de envio das fotos (B23).
@DriftAccessor(tables: [Signatures, Outbox])
class SignaturesDao extends DatabaseAccessor<AppDatabase>
    with _$SignaturesDaoMixin {
  SignaturesDao(super.db);

  static const _notUploaded = [
    PhotoUploadStatus.pending,
    PhotoUploadStatus.uploading,
    PhotoUploadStatus.failed,
  ];

  Future<void> upsert(Insertable<SignatureEntry> signature) =>
      into(signatures).insertOnConflictUpdate(signature);

  Future<SignatureEntry?> findByOrder(String orderId) => (select(
    signatures,
  )..where((s) => s.orderId.equals(orderId))).getSingleOrNull();

  Stream<SignatureEntry?> watchByOrder(String orderId) => (select(
    signatures,
  )..where((s) => s.orderId.equals(orderId))).watchSingleOrNull();

  /// A linha da assinatura já está no servidor e nada dela espera na fila.
  Expression<bool> _rowOnServer($SignaturesTable s) =>
      s.syncedAt.isNotNull() &
      notExistsQuery(
        select(outbox)..where(
          (o) =>
              o.entityId.equalsExp(s.id) &
              o.status.isNotValue(OutboxStatus.done.name),
        ),
      );

  /// Assinaturas cujo PNG pode subir agora, de [userId], na ordem em que
  /// foram coletadas. Falhas que esgotaram [maxAttempts] ficam de fora.
  Future<List<SignatureEntry>> listUploadable({
    required String userId,
    required int maxAttempts,
  }) =>
      (select(signatures)
            ..where(
              (s) =>
                  s.localPath.isNotNull() &
                  s.createdBy.equals(userId) &
                  (s.uploadStatus.equalsValue(PhotoUploadStatus.pending) |
                      (s.uploadStatus.equalsValue(PhotoUploadStatus.failed) &
                          s.uploadAttempts.isSmallerThanValue(maxAttempts))) &
                  _rowOnServer(s),
            )
            ..orderBy([
              (s) => OrderingTerm.asc(s.signedAt),
              (s) => OrderingTerm.asc(s.id),
            ]))
          .get();

  Future<void> markUploadStatus(String id, PhotoUploadStatus status) =>
      (update(signatures)..where((s) => s.id.equals(id))).write(
        SignaturesCompanion(uploadStatus: Value(status)),
      );

  /// Assinaturas que ficaram em `uploading` (o app fechou no meio do envio)
  /// voltam a `pending`.
  Future<int> resetUploading() =>
      (update(signatures)..where(
            (s) => s.uploadStatus.equalsValue(PhotoUploadStatus.uploading),
          ))
          .write(
            const SignaturesCompanion(
              uploadStatus: Value(PhotoUploadStatus.pending),
            ),
          );

  Future<void> markUploaded(String id, DateTime at) =>
      (update(signatures)..where((s) => s.id.equals(id))).write(
        SignaturesCompanion(
          uploadStatus: const Value(PhotoUploadStatus.uploaded),
          uploadError: const Value(null),
          lastUploadAt: Value(at),
        ),
      );

  /// Soma uma tentativa e guarda o erro.
  Future<void> markUploadFailed(
    String id,
    String error, {
    required DateTime at,
  }) => transaction(() async {
    final current = await (select(
      signatures,
    )..where((s) => s.id.equals(id))).getSingleOrNull();
    if (current == null) return;
    await (update(signatures)..where((s) => s.id.equals(id))).write(
      SignaturesCompanion(
        uploadStatus: const Value(PhotoUploadStatus.failed),
        uploadAttempts: Value(current.uploadAttempts + 1),
        uploadError: Value(error),
        lastUploadAt: Value(at),
      ),
    );
  });

  /// Fim sem volta: arquivo sumiu ([PhotoUploadStatus.missing]) ou o Storage
  /// recusa de vez ([PhotoUploadStatus.rejected]).
  Future<void> markUploadFinal(
    String id,
    PhotoUploadStatus status,
    String error, {
    required DateTime at,
  }) => (update(signatures)..where((s) => s.id.equals(id))).write(
    SignaturesCompanion(
      uploadStatus: Value(status),
      uploadError: Value(error),
      lastUploadAt: Value(at),
    ),
  );

  /// "Tentar de novo" (B21): devolve à fila os PNGs que falharam.
  Future<int> resetFailedUploads() =>
      (update(
            signatures,
          )..where((s) => s.uploadStatus.equalsValue(PhotoUploadStatus.failed)))
          .write(
            const SignaturesCompanion(
              uploadStatus: Value(PhotoUploadStatus.pending),
              uploadAttempts: Value(0),
              uploadError: Value(null),
            ),
          );

  /// PNGs esperando envio cuja linha já está no servidor. Enquanto a linha
  /// espera na outbox, ela já conta lá.
  Stream<int> watchPendingUploadCount() => _watchCount(
    (s) =>
        s.localPath.isNotNull() &
        s.uploadStatus.isIn(_notUploaded.map((e) => e.name)) &
        _rowOnServer(s),
  );

  /// Os mesmos PNGs de [watchPendingUploadCount], divididos por dono, para a
  /// saída da conta (B16), como as fotos: `own` são os de [userId] e os sem
  /// dono; `others`, os de outro usuário, que só ele pode enviar. `refused`
  /// são os de `own` que o Storage recusou ou que não têm dono (o envio só
  /// sobe o de quem assinou). Sem [userId], tudo é `own`.
  Future<({int own, int others, int refused})> countPendingUploadsByOwner(
    String? userId,
  ) async {
    final count = signatures.id.count();
    final isOthers = userId == null
        ? const Constant<bool>(false)
        : signatures.createdBy.isNotNull() &
              signatures.createdBy.equals(userId).not();
    Future<int> countWhere(Expression<bool> filter) =>
        (selectOnly(signatures)
              ..addColumns([count])
              ..where(
                signatures.localPath.isNotNull() &
                    signatures.uploadStatus.isIn(
                      _notUploaded.map((e) => e.name),
                    ) &
                    _rowOnServer(signatures) &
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
            (signatures.uploadStatus.equalsValue(PhotoUploadStatus.failed) |
                signatures.createdBy.isNull()),
      );
      return (own: all - others, others: others, refused: refused);
    });
  }

  Stream<int> watchFailedUploadCount() => _watchCount(
    (s) =>
        s.localPath.isNotNull() &
        s.uploadStatus.equalsValue(PhotoUploadStatus.failed),
  );

  Stream<int> _watchCount(
    Expression<bool> Function($SignaturesTable s) filter,
  ) {
    final count = signatures.id.count();
    return (selectOnly(signatures)
          ..addColumns([count])
          ..where(filter(signatures)))
        .map((row) => row.read(count) ?? 0)
        .watchSingle()
        .distinct();
  }
}
