import 'dart:developer' as developer;
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:uuid/uuid.dart';

import '../../../../app/database/app_database.dart' as local;
import '../../domain/entities/order_signature.dart';
import '../../domain/errors/signature_failure.dart';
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

  /// O PNG vai para um arquivo novo antes da transação e só passa a valer
  /// quando ela grava o caminho dele. Se a transação falhar, o arquivo novo é
  /// apagado e a assinatura anterior continua com o desenho dela. O arquivo
  /// antigo só sai depois do commit.
  ///
  /// A checagem de "já enviada" é refeita dentro da transação: a sincronização
  /// pode ter começado a enviar a assinatura depois de a tela conferir.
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

    final String? previousPath;
    try {
      previousPath = await _db.transaction(() async {
        final current = await _db.signaturesDao.findByOrder(orderId);
        await _ensureNotSent(current, id);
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
        if (rewritten == 0) {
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
        }
        return current?.localPath;
      });
    } catch (_) {
      await _deleteFile(path);
      rethrow;
    }
    if (previousPath != null && previousPath != path) {
      await _deleteFile(previousPath);
    }
  }

  /// Mesmo cuidado de [save] com o arquivo: o novo só vale depois da
  /// transação, e o antigo sai depois do commit.
  @override
  Future<void> redraw(String orderId, {required Uint8List png}) async {
    final path = await _images.save(orderId, png);
    final String? previousPath;
    try {
      previousPath = await _db.transaction(() async {
        final current = await _db.signaturesDao.findByOrder(orderId);
        if (current == null || !_lostDrawing(current)) {
          throw const SignatureException(SignatureFailure.alreadySent);
        }
        await (_db.update(
          _db.signatures,
        )..where((s) => s.id.equals(current.id))).write(
          local.SignaturesCompanion(
            localPath: Value(path),
            uploadStatus: const Value(local.PhotoUploadStatus.pending),
            uploadAttempts: const Value(0),
            uploadError: const Value(null),
            lastUploadAt: const Value(null),
          ),
        );
        return current.localPath;
      });
    } catch (_) {
      await _deleteFile(path);
      rethrow;
    }
    if (previousPath != null && previousPath != path) {
      await _deleteFile(previousPath);
    }
  }

  /// A linha está no servidor, mas o PNG terminou sem subir: o arquivo sumiu
  /// do aparelho ou o Storage o recusou de vez.
  static bool _lostDrawing(local.SignatureEntry row) =>
      row.syncedAt != null &&
      (row.uploadStatus == local.PhotoUploadStatus.missing ||
          row.uploadStatus == local.PhotoUploadStatus.rejected);

  @override
  Future<void> discard(String orderId) async {
    final id = signatureIdFor(orderId);
    final path = await _db.transaction(() async {
      final current = await _db.signaturesDao.findByOrder(orderId);
      if (current == null) return null;
      await _ensureNotSent(current, id);
      await _db.outboxDao.deleteUnsent(
        entity: local.OutboxEntity.signature,
        entityId: id,
      );
      await (_db.delete(_db.signatures)..where((s) => s.id.equals(id))).go();
      // O trigger registrou o PNG como órfão; ele é apagado aqui mesmo.
      final localPath = current.localPath;
      if (localPath != null) {
        await (_db.delete(_db.orphanFiles)
              ..where((f) => f.path.equals(localPath)))
            .go();
      }
      return localPath;
    });
    if (path != null) await _deleteFile(path);
  }

  Future<void> _ensureNotSent(local.SignatureEntry? current, String id) async {
    if (current?.syncedAt != null) {
      throw const SignatureException(SignatureFailure.alreadySent);
    }
    if (await _db.outboxDao.isSending(
      entity: local.OutboxEntity.signature,
      entityId: id,
    )) {
      throw const SignatureException(SignatureFailure.sending);
    }
  }

  Future<void> _deleteFile(String path) async {
    try {
      await _images.delete(path);
    } catch (error) {
      // Sobra um arquivo no aparelho, mas o banco está certo.
      developer.log('falha ao apagar $path', name: 'kym.orders', error: error);
    }
  }

  OrderSignature? _fromLocal(local.SignatureEntry? row) => row == null
      ? null
      : OrderSignature(
          orderId: row.orderId,
          signerName: row.signerName,
          signedAt: row.signedAt,
          sent: row.syncedAt != null,
          needsRedraw: _lostDrawing(row),
        );
}
