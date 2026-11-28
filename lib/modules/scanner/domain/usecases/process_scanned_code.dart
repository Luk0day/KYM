import '../../../auth/domain/entities/user_role.dart';
import '../entities/scan_outcome.dart';
import '../services/scan_feedback.dart';
import 'resolve_qr_code.dart';

/// Recebe o texto de um QR Code detectado, avisa o usuário e decide o destino.
/// Nunca lança: o resultado diz se a leitura segue ou não.
class ProcessScannedCode {
  ProcessScannedCode(this._feedback, this._resolve);

  final ScanFeedback _feedback;
  final ResolveQrCode _resolve;

  Future<ScanOutcome> call(String? rawValue, UserRole role) async {
    final code = rawValue?.trim();
    if (code == null || code.isEmpty) return const ScanIgnored();

    // Aparelho sem vibração não pode impedir o tratamento do código.
    try {
      await _feedback.confirm();
    } catch (_) {}

    try {
      return ScanResolved(await _resolve(code, role));
    } catch (_) {
      return const ScanFailed();
    }
  }
}
