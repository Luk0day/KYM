import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/widgets.dart';

import '../../../auth/domain/entities/authenticated_user.dart';
import '../../../auth/presenter/controllers/session_controller.dart';
import '../../domain/entities/maintenance_record.dart';
import '../../domain/entities/order_signature.dart';
import '../../domain/errors/signature_failure.dart';
import '../../domain/rules/maintenance_record_rules.dart';
import '../../domain/usecases/maintenance_record_usecases.dart';
import '../../domain/usecases/signature_usecases.dart';

enum MaintenanceRecordStatus { loading, ready, notFound, error }

/// Tela de registro de manutenção (B36). Tudo é salvo no aparelho a cada
/// mudança; o rascunho vai para a outbox em [flush] (ao sair ou concluir).
class MaintenanceRecordController extends ChangeNotifier {
  MaintenanceRecordController(
    this._watch,
    this._start,
    this._toggle,
    this._saveNotes,
    this._submit,
    this._session, {
    this._watchSignature,
    this._discardSignature,
    this.notesDebounce = const Duration(milliseconds: 500),
  }) {
    notes.addListener(_onNotesEdited);
  }

  /// Descarta a assinatura ainda não enviada (B39), para corrigir o registro.
  final DiscardSignature? _discardSignature;

  final WatchMaintenanceRecord _watch;
  final StartOrder _start;
  final ToggleChecklistItem _toggle;
  final SaveOrderNotes _saveNotes;
  final SubmitOrderDraft _submit;
  final SessionController _session;

  /// Assinatura do responsável (B39). Nulo: o registro não a mostra.
  final WatchOrderSignature? _watchSignature;

  /// Espera sem digitar antes de gravar as observações.
  final Duration notesDebounce;

  final notes = TextEditingController();

  MaintenanceRecordStatus _status = MaintenanceRecordStatus.loading;
  MaintenanceRecord? _record;
  String? _orderId;
  StreamSubscription<MaintenanceRecord?>? _subscription;
  Timer? _notesTimer;
  String _savedNotes = '';
  bool _notesLoaded = false;
  bool _startRequested = false;
  bool _startFailed = false;
  bool _actionFailed = false;

  /// Quem abriu o registro. Guardado no [load]: ao sair da conta, a sessão
  /// fica sem usuário antes do [dispose], que ainda precisa saber de quem é
  /// o rascunho para enfileirá-lo.
  AuthenticatedUser? _user;
  bool _filling = false;
  bool _disposed = false;
  OrderSignature? _signature;
  StreamSubscription<OrderSignature?>? _signatureSubscription;

  MaintenanceRecordStatus get status => _status;
  MaintenanceRecord? get record => _record;

  /// Assinatura já coletada para a ordem, se houver (B39).
  OrderSignature? get signature => _signature;

  /// A última gravação no aparelho falhou (o aviso some na próxima que der
  /// certo).
  bool get actionFailed => _actionFailed;

  /// Iniciar a ordem (e criar o checklist) falhou; [retryStart] tenta de novo.
  bool get startFailed => _startFailed;

  /// Por que o registro abre só para leitura. Depois de assinado
  /// ([ReadOnlyReason.signed]), ele não muda mais: a assinatura aprova o
  /// resumo que o responsável viu.
  ReadOnlyReason? get readOnlyReason {
    final record = _record;
    if (record == null) return null;
    final user = _user ?? _session.user;
    return MaintenanceRecordRules.readOnlyReason(
          record.order,
          userId: user?.id,
          role: user?.role,
        ) ??
        (_signature != null ? ReadOnlyReason.signed : null);
  }

  bool get isReadOnly => _record == null || readOnlyReason != null;

  /// Dá para descartar a assinatura: ela ainda não subiu, e o registro só
  /// está travado por causa dela.
  bool get canDiscardSignature =>
      _discardSignature != null &&
      _signature != null &&
      !_signature!.sent &&
      readOnlyReason == ReadOnlyReason.signed;

  SignatureFailure? _discardFailure;

  /// Por que o último "Descartar assinatura" não deu certo.
  SignatureFailure? get discardFailure => _discardFailure;

  /// Descarta a assinatura ainda não enviada. Devolve `true` se deu certo; o
  /// registro volta a ser editado assim que a assinatura some do banco.
  Future<bool> discardSignature() async {
    final record = _record;
    final user = _user ?? _session.user;
    final discard = _discardSignature;
    if (record == null || user == null || discard == null) return false;
    _discardFailure = null;
    _notify();
    try {
      await discard(record, userId: user.id, role: user.role);
      return true;
    } on SignatureException catch (e) {
      _discardFailure = e.failure;
      _notify();
      return false;
    }
  }

  List<CompletionRequirement> get missingForCompletion {
    final record = _record;
    if (record == null) return const [];
    return MaintenanceRecordRules.missingForCompletion(
      record,
      currentNotes: notes.text,
    );
  }

  void load(String orderId) {
    if (_subscription != null && _orderId == orderId) return;
    _orderId = orderId;
    _user = _session.user;
    _subscribe();
  }

  void retry() {
    if (_orderId == null) return;
    _startFailed = false;
    _status = MaintenanceRecordStatus.loading;
    _notify();
    _subscribe();
  }

  /// Tenta de novo iniciar a ordem depois de uma falha.
  void retryStart() {
    final record = _record;
    if (!_startFailed || record == null) return;
    _startFailed = false;
    _notify();
    _startIfNeeded(record);
  }

  Future<void> toggle(String itemId, bool done) async {
    if (isReadOnly) return;
    await _guard(() => _toggle(itemId, done: done));
  }

  /// Grava o que falta no aparelho e leva o rascunho à outbox. Seguro de
  /// chamar mais de uma vez.
  Future<void> flush() async {
    _notesTimer?.cancel();
    final orderId = _orderId;
    final userId = _user?.id;
    if (orderId == null || userId == null || isReadOnly) return;
    await _guard(() async {
      await _persistNotes(orderId, notes.text);
      await _submit(orderId, actorId: userId);
    });
  }

  void _subscribe() {
    _signatureSubscription?.cancel();
    _signatureSubscription = _watchSignature?.call(_orderId!).listen((value) {
      _signature = value;
      _notify();
    }, onError: (Object _) {});
    _subscription?.cancel();
    _subscription = _watch(_orderId!).listen(
      (record) {
        _record = record;
        if (record == null) {
          _status = MaintenanceRecordStatus.notFound;
        } else {
          _status = MaintenanceRecordStatus.ready;
          if (!_notesLoaded) {
            _notesLoaded = true;
            _savedNotes = record.order.notes ?? '';
            _filling = true;
            notes.text = _savedNotes;
            _filling = false;
          }
          _startIfNeeded(record);
        }
        _notify();
      },
      onError: (Object _) {
        _status = MaintenanceRecordStatus.error;
        _notify();
      },
    );
  }

  /// Abrir pela primeira vez inicia a ordem e cria o checklist. Se falhar,
  /// a tela oferece tentar de novo ([retryStart]) em vez de ficar esperando.
  void _startIfNeeded(MaintenanceRecord record) {
    final user = _user;
    if (_startRequested || _startFailed || user == null) return;
    if (readOnlyReason != null) return;
    _startRequested = true;
    unawaited(() async {
      final ok = await _guard(
        () => _start(record, userId: user.id, role: user.role),
      );
      if (!ok && !_disposed) {
        _startRequested = false;
        _startFailed = true;
        _notify();
      }
    }());
  }

  void _onNotesEdited() {
    if (_filling || isReadOnly) return;
    _notify();
    _notesTimer?.cancel();
    _notesTimer = Timer(notesDebounce, () {
      final orderId = _orderId;
      if (orderId != null) {
        unawaited(_guard(() => _persistNotes(orderId, notes.text)));
      }
    });
  }

  Future<void> _persistNotes(String orderId, String text) async {
    if (text == _savedNotes) return;
    await _saveNotes(orderId, text);
    _savedNotes = text;
  }

  /// Devolve se deu certo.
  Future<bool> _guard(Future<void> Function() action) async {
    try {
      await action();
      if (_actionFailed) {
        _actionFailed = false;
        _notify();
      }
      return true;
    } catch (error, stack) {
      developer.log(
        'falha ao gravar o registro',
        name: 'kym.maintenance',
        error: error,
        stackTrace: stack,
      );
      _actionFailed = true;
      _notify();
      return false;
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    // A tela pode sair sem passar pelo voltar (troca de aba, sessão
    // encerrada): o rascunho ainda é gravado e enfileirado, em nome de quem
    // abriu o registro (a sessão pode já estar vazia).
    final pendingNotes = notes.text;
    final orderId = _orderId;
    final userId = _user?.id;
    final editable = !isReadOnly;
    _disposed = true;
    _notesTimer?.cancel();
    _subscription?.cancel();
    _signatureSubscription?.cancel();
    notes.dispose();
    if (orderId != null && userId != null && editable) {
      unawaited(
        _guard(() async {
          await _persistNotes(orderId, pendingNotes);
          await _submit(orderId, actorId: userId);
        }),
      );
    }
    super.dispose();
  }
}
