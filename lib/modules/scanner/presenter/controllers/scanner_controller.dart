import 'package:flutter/foundation.dart';

import '../../../auth/domain/entities/user_role.dart';
import '../../domain/entities/qr_resolution.dart';
import '../../domain/entities/scan_outcome.dart';
import '../../domain/usecases/open_app_settings.dart';
import '../../domain/usecases/process_scanned_code.dart';

enum ScannerStatus {
  /// Câmera lendo.
  scanning,

  /// Um código foi detectado e está sendo tratado; novas leituras são ignoradas.
  processing,

  /// O código leva a [ScannerController.destination]; a leitura fica parada
  /// enquanto a tela troca.
  redirecting,
}

class ScannerController extends ChangeNotifier {
  ScannerController(
    this._processScannedCode,
    this._openAppSettings,
    this._role, {
    this._clock = DateTime.now,
  });

  /// Depois disso, o mesmo QR recusado pode ser lido de novo: o motivo pode
  /// ter mudado (por exemplo, o aparelho ficou online).
  static const rereadDelay = Duration(seconds: 3);

  final ProcessScannedCode _processScannedCode;
  final OpenAppSettings _openAppSettings;
  final UserRole _role;
  final DateTime Function() _clock;

  ScannerStatus _status = ScannerStatus.scanning;
  QrDestination? _destination;
  QrRejection? _rejection;
  String? _rejectedCode;
  DateTime? _rejectedAt;
  bool _failed = false;
  bool _settingsFailed = false;
  bool _disposed = false;

  ScannerStatus get status => _status;

  /// Para onde ir, quando [status] é [ScannerStatus.redirecting].
  QrDestination? get destination => _destination;

  /// Por que o último código foi recusado; a leitura continua.
  QrRejection? get rejection => _rejection;

  /// True quando o último código não pôde ser tratado e a leitura voltou.
  bool get lastReadFailed => _failed;

  /// True quando o sistema não abriu as configurações do aplicativo.
  bool get settingsFailed => _settingsFailed;

  /// A câmera só deve rodar enquanto nenhum código está em tratamento.
  bool get isCameraActive => _status == ScannerStatus.scanning;

  Future<void> onDetect(String? rawValue) async {
    if (_status != ScannerStatus.scanning) return;

    // A câmera entrega o mesmo QR várias vezes por segundo: um código já
    // recusado só vibra e é tratado de novo depois de [rereadDelay].
    final code = rawValue?.trim();
    if (code != null && code == _rejectedCode && _isRejectionRecent) return;

    _status = ScannerStatus.processing;
    _failed = false;
    _rejection = null;
    _rejectedCode = null;
    _rejectedAt = null;
    notifyListeners();

    final outcome = await _processScannedCode(rawValue, _role);
    if (_disposed) return;

    _status = ScannerStatus.scanning;
    switch (outcome) {
      case ScanIgnored():
        break;
      case ScanFailed():
        _failed = true;
      case ScanResolved(resolution: QrRejected(:final reason)):
        _rejection = reason;
        _rejectedCode = code;
        _rejectedAt = _clock();
      case ScanResolved(resolution: QrResolved(:final destination)):
        _destination = destination;
        _status = ScannerStatus.redirecting;
    }
    notifyListeners();
  }

  bool get _isRejectionRecent {
    final at = _rejectedAt;
    return at != null && _clock().difference(at) < rereadDelay;
  }

  /// Abre as configurações; se o sistema não abrir, [settingsFailed] avisa.
  Future<bool> openSettings() async {
    final opened = await _openAppSettings();
    if (_disposed) return opened;
    if (_settingsFailed == opened) {
      _settingsFailed = !opened;
      notifyListeners();
    }
    return opened;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
