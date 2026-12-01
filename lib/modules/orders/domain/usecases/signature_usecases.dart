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
    final existing = await _repository.find(order.id);
    if (existing != null && existing.needsRedraw) {
      // O desenho não chegou ao servidor: só ele é coletado de novo, com o
      // nome que já está lá.
      if (png == null || png.isEmpty) {
        throw const SignatureException(
          SignatureFailure.invalid,
          problems: [SignatureProblem.emptyDrawing],
        );
      }
      await _guardStorage(() => _repository.redraw(order.id, png: png));
      return;
    }
    final problems = SignatureRules.validate(
      signerName: signerName,
      hasDrawing: png != null && png.isNotEmpty,
    );
    if (problems.isNotEmpty) {
      throw SignatureException(SignatureFailure.invalid, problems: problems);
    }
    if (existing != null && existing.sent) {
      throw const SignatureException(SignatureFailure.alreadySent);
    }
    await _guardStorage(
      () => _repository.save(
        order.id,
        signerName: signerName.trim(),
        png: png!,
        signedAt: _clock(),
        actorId: userId,
      ),
    );
  }

  /// Erro que não é de regra vira [SignatureFailure.storage].
  static Future<void> _guardStorage(Future<void> Function() action) async {
    try {
      await action();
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
