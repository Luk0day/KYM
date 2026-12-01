import 'dart:async';
import 'dart:developer' as developer;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:signature/signature.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../auth/domain/entities/authenticated_user.dart';
import '../../../auth/presenter/controllers/session_controller.dart';
import '../../../../shared/domain/combine_latest.dart';
import '../../domain/entities/maintenance_record.dart';
import '../../domain/entities/order_signature.dart';
import '../../domain/errors/signature_failure.dart';
import '../../domain/rules/maintenance_record_rules.dart';
import '../../domain/rules/signature_rules.dart';
import '../../domain/usecases/maintenance_record_usecases.dart';
import '../../domain/usecases/signature_usecases.dart';

enum SignatureCaptureStatus { loading, ready, notFound, error }

/// Exporta o desenho do quadro como PNG. Injetável: nos testes de widget a
/// rasterização real não termina sem `runAsync`.
typedef SignatureExporter = Future<Uint8List?> Function(SignatureController);

Future<Uint8List?> exportSignaturePng(SignatureController pad) =>
    pad.toPngBytes();

/// Tela de assinatura do responsável (B39): resumo do serviço, nome e quadro.
class SignatureCaptureController extends ChangeNotifier {
  SignatureCaptureController(
    this._watchRecord,
    this._watchSignature,
    this._save,
    this._session, {
    SignatureExporter? exporter,
  }) : _export = exporter ?? exportSignaturePng {
    name.addListener(_notify);
    pad.addListener(_onPadChanged);
  }

  final WatchMaintenanceRecord _watchRecord;
  final WatchOrderSignature _watchSignature;
  final SaveSignature _save;
  final SessionController _session;
  final SignatureExporter _export;

  final name = TextEditingController();
  final pad = SignatureController(
    penColor: AppColors.textPrimary,
    penStrokeWidth: 3,
    strokeCap: StrokeCap.round,
    strokeJoin: StrokeJoin.round,
    exportBackgroundColor: AppColors.surface,
    exportPenColor: AppColors.textPrimary,
  );

  SignatureCaptureStatus _status = SignatureCaptureStatus.loading;
  MaintenanceRecord? _record;
  OrderSignature? _signature;
  String? _orderId;
  AuthenticatedUser? _user;
  StreamSubscription<void>? _subscription;
  bool _nameFilled = false;
  bool _hasDrawing = false;
  bool _attempted = false;
  bool _saving = false;
  bool _padReset = false;
  SignatureFailure? _failure;
  bool _disposed = false;

  SignatureCaptureStatus get status => _status;
  MaintenanceRecord? get record => _record;

  /// Assinatura já gravada para a ordem, se houver.
  OrderSignature? get signature => _signature;

  /// A assinatura já chegou ao servidor: a tela só mostra quem assinou.
  bool get alreadySent =>
      (_signature?.sent ?? false) && !(_signature?.needsRedraw ?? false);

  /// A linha subiu, mas o desenho não (PNG perdido ou recusado): a tela pede
  /// só um novo desenho, com o nome travado no que já está no servidor.
  bool get needsRedraw => _signature?.needsRedraw ?? false;

  /// Por que quem está logado não pode coletar a assinatura (gestor, ordem
  /// de outro técnico ou encerrada, sem sessão). Nulo se pode. A tela mostra
  /// o motivo no lugar do formulário, em vez de deixar a pessoa preencher
  /// tudo e só descobrir ao confirmar.
  ReadOnlyReason? get readOnlyReason {
    final record = _record;
    if (record == null) return null;
    final user = _user ?? _session.user;
    if (user == null) return ReadOnlyReason.notAssignee;
    return MaintenanceRecordRules.readOnlyReason(
      record.order,
      userId: user.id,
      role: user.role,
    );
  }

  bool get saving => _saving;
  bool get nameValid => SignatureRules.isNameValid(name.text);
  bool get hasDrawing => _hasDrawing;

  /// O quadro foi limpo porque a tela girou.
  bool get padReset => _padReset;

  /// Falha do último "Confirmar", exceto a de validação, que aparece nos
  /// campos ([nameError] e [drawingMissing]).
  SignatureFailure? get failure =>
      _failure == SignatureFailure.invalid ? null : _failure;

  /// Depois da primeira tentativa, aponta o nome curto.
  bool get nameError => _attempted && !nameValid;

  /// Depois da primeira tentativa, aponta o quadro vazio.
  bool get drawingMissing => _attempted && !_hasDrawing;

  void load(String orderId) {
    if (_subscription != null && _orderId == orderId) return;
    _orderId = orderId;
    _user = _session.user;
    _subscribe();
  }

  void retry() {
    if (_orderId == null) return;
    _status = SignatureCaptureStatus.loading;
    _notify();
    _subscribe();
  }

  void clearPad() {
    pad.clear();
    _padReset = false;
    _notify();
  }

  /// A largura do quadro mudou (a tela girou): o desenho ficaria cortado ou
  /// fora do lugar, então o quadro é limpo e a tela avisa.
  void onPadResized() {
    if (pad.isEmpty) return;
    pad.clear();
    _padReset = true;
    _notify();
  }

  /// Grava a assinatura. Devolve `true` se deu certo.
  Future<bool> confirm() async {
    final record = _record;
    final user = _user ?? _session.user;
    if (record == null || _saving) return false;
    if (user == null) {
      // Sem sessão (ela expirou): avisa, em vez de não fazer nada.
      _failure = SignatureFailure.notAllowed;
      _notify();
      return false;
    }
    _attempted = true;
    _failure = null;
    _saving = true;
    _notify();
    try {
      final png = pad.isEmpty ? null : await _export(pad);
      await _save(
        record,
        signerName: name.text,
        png: png,
        userId: user.id,
        role: user.role,
      );
      return true;
    } on SignatureException catch (e) {
      _failure = e.failure;
      return false;
    } catch (error, stack) {
      developer.log(
        'falha ao gravar a assinatura',
        name: 'kym.orders',
        error: error,
        stackTrace: stack,
      );
      _failure = SignatureFailure.storage;
      return false;
    } finally {
      _saving = false;
      _notify();
    }
  }

  void _subscribe() {
    _subscription?.cancel();
    _subscription =
        combineLatest2(
          _watchRecord(_orderId!),
          _watchSignature(_orderId!),
          (MaintenanceRecord? record, OrderSignature? signature) =>
              (record, signature),
        ).listen(
          (value) {
            final (record, signature) = value;
            _record = record;
            _signature = signature;
            if (record == null) {
              _status = SignatureCaptureStatus.notFound;
            } else {
              _status = SignatureCaptureStatus.ready;
              if (!_nameFilled && signature != null) {
                name.text = signature.signerName;
              }
              _nameFilled = true;
            }
            _notify();
          },
          onError: (Object _) {
            _status = SignatureCaptureStatus.error;
            _notify();
          },
        );
  }

  void _onPadChanged() {
    final drawing = pad.isNotEmpty;
    if (drawing == _hasDrawing) return;
    _hasDrawing = drawing;
    if (drawing) _padReset = false;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _subscription?.cancel();
    name.dispose();
    pad.dispose();
    super.dispose();
  }
}
