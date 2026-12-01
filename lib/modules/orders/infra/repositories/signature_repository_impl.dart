import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:uuid/uuid.dart';

import '../../../../app/database/app_database.dart' as local;
import '../../domain/entities/order_signature.dart';
import '../../domain/repositories/signature_repository.dart';
import '../../domain/services/signature_image_store.dart';

class SignatureRepositoryImpl implements SignatureRepository {
  SignatureRepositoryImpl(this._db, this._images);

  final local.AppDatabase _db;
  final SignatureImageStore _images;

  /// Namespace do uuid v5 das assinaturas (o de URLs da RFC 4122).
  static const _namespace = '6ba7b811-9dad-11d1-80b4-00c04fd430c8';

  /// Id da assinatura derivado da ordem (uuid v5): refazer a assinatura
  /// antes do envio reaproveita a mesma linha e o mesmo item da fila.
  static String signatureIdFor(String orderId) =>
      const Uuid().v5(_namespace, 'kym:signature:$orderId');

  /// Caminho exigido pela RLS de `signatures` e do bucket `order-files`.
  static String storagePathFor(String orderId) => 'signatures/$orderId.png';

  @override
  Stream<OrderSignature?> watch(String orderId) =>
      _db.signaturesDao.watchByOrder(orderId).map(_fromLocal);

  @override
  Future<OrderSignature?> find(String orderId) async =>
      _fromLocal(await _db.signaturesDao.findByOrder(orderId));

  @override
  Future<void> save(
    String orderId, {
    required String signerName,
    required Uint8List png,
    required DateTime signedAt,
    required String actorId,
  }) async {
    final path = await _images.save(orderId, png);
    final id = signatureIdFor(orderId);
    final storagePath = storagePathFor(orderId);
    final signedAtUtc = signedAt.toUtc().toIso8601String();

    await _db.transaction(() async {
      await _db.signaturesDao.upsert(
        local.SignaturesCompanion.insert(
          id: id,
          orderId: orderId,
          signerName: signerName,
          storagePath: storagePath,
          localPath: Value(path),
          signedAt: signedAt,
          createdBy: Value(actorId),
          uploadStatus: const Value(local.PhotoUploadStatus.pending),
          uploadAttempts: const Value(0),
          uploadError: const Value(null),
          lastUploadAt: const Value(null),
        ),
      );
      final rewritten = await _db.outboxDao.rewriteUnsent(
        entity: local.OutboxEntity.signature,
        entityId: id,
        fields: {'signer_name': signerName, 'signed_at': signedAtUtc},
      );
      if (rewritten > 0) return;
      await _db.outboxDao.enqueue(
        operation: local.OutboxOperation.insert,
        entity: local.OutboxEntity.signature,
        entityId: id,
        userId: actorId,
        payload: {
          'id': id,
          'order_id': orderId,
          'signer_name': signerName,
          'storage_path': storagePath,
          'signed_at': signedAtUtc,
        },
      );
    });
  }

  OrderSignature? _fromLocal(local.SignatureEntry? row) => row == null
      ? null
      : OrderSignature(
          orderId: row.orderId,
          signerName: row.signerName,
          signedAt: row.signedAt,
          sent: row.syncedAt != null,
        );
}
