import 'dart:typed_data';

import '../../../auth/domain/entities/user_role.dart';
import '../entities/maintenance_record.dart';
import '../entities/order_signature.dart';
import '../errors/signature_failure.dart';
import '../repositories/signature_repository.dart';
import '../rules/maintenance_record_rules.dart';
import '../rules/signature_rules.dart';

/// Assinatura já coletada para a ordem, ou `null`.
class WatchOrderSignature {
  WatchOrderSignature(this._repository);

  final SignatureRepository _repository;

  Stream<OrderSignature?> call(String orderId) => _repository.watch(orderId);
}

/// Confirma a assinatura do responsável (B39). Só o técnico da ordem, com o
/// registro pronto para concluir, e só enquanto a assinatura não chegou ao
/// servidor.
class SaveSignature {
  SaveSignature(this._repository, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final SignatureRepository _repository;
  final DateTime Function() _clock;

  /// Lança [SignatureException].
  Future<void> call(
    MaintenanceRecord record, {
    required String signerName,
    required Uint8List? png,
    required String userId,
    required UserRole role,
  }) async {
    final order = record.order;
    if (MaintenanceRecordRules.readOnlyReason(
          order,
          userId: userId,
          role: role,
        ) !=
        null) {
      throw const SignatureException(SignatureFailure.notAllowed);
    }
    if (MaintenanceRecordRules.missingForCompletion(record).isNotEmpty) {
      throw const SignatureException(SignatureFailure.notReady);
    }
    final problems = SignatureRules.validate(
      signerName: signerName,
      hasDrawing: png != null && png.isNotEmpty,
    );
    if (problems.isNotEmpty) {
      throw SignatureException(SignatureFailure.invalid, problems: problems);
    }
    final existing = await _repository.find(order.id);
    if (existing != null && existing.sent) {
      throw const SignatureException(SignatureFailure.alreadySent);
    }
    try {
      await _repository.save(
        order.id,
        signerName: signerName.trim(),
        png: png!,
        signedAt: _clock(),
        actorId: userId,
      );
    } on SignatureException {
      rethrow;
    } catch (_) {
      throw const SignatureException(SignatureFailure.storage);
    }
  }
}

/// Descarta a assinatura que ainda não subiu, para o técnico corrigir o
/// registro e coletar de novo. Depois de assinado o registro fica só para
/// leitura: a assinatura aprova o resumo que a pessoa viu.
class DiscardSignature {
  DiscardSignature(this._repository);

  final SignatureRepository _repository;

  /// Lança [SignatureException].
  Future<void> call(
    MaintenanceRecord record, {
    required String userId,
    required UserRole role,
  }) async {
    if (MaintenanceRecordRules.readOnlyReason(
          record.order,
          userId: userId,
          role: role,
        ) !=
        null) {
      throw const SignatureException(SignatureFailure.notAllowed);
    }
    try {
      await _repository.discard(record.order.id);
    } on SignatureException {
      rethrow;
    } catch (_) {
      throw const SignatureException(SignatureFailure.storage);
    }
  }
}
