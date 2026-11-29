import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/widgets.dart';

import '../../../auth/domain/entities/authenticated_user.dart';
import '../../../auth/presenter/controllers/session_controller.dart';
import '../../domain/entities/reminder.dart';
import '../../domain/services/reminder_scheduler.dart';
import '../../domain/usecases/reminder_usecases.dart';

/// Mantém os lembretes em dia com a sessão e as ordens (B49). Singleton do
/// app; a casca o liga na primeira vez que aparece.
///
/// - Login ou app aberto com sessão: reagenda e passa a escutar as ordens.
/// - Ordens mudaram no Drift (baixada da sync, ordem concluída offline):
///   reagenda.
/// - App voltou ao primeiro plano: reagenda (o resumo do gestor depende do
///   dia).
/// - Logout: cancela tudo.
class RemindersCoordinator with WidgetsBindingObserver {
  RemindersCoordinator(this._session, this._refresh, this._scheduler);

  final SessionController _session;
  final RefreshReminders _refresh;
  final ReminderScheduler _scheduler;

  void Function(ReminderTarget target)? _opener;
  ReminderTarget? _pendingOpen;

  bool _started = false;
  String? _userId;
  StreamSubscription<void>? _changes;
  StreamSubscription<ReminderTarget>? _taps;
  Future<void>? _running;
  bool _again = false;

  /// Pode ser chamado mais de uma vez.
  void start() {
    if (_started) return;
    _started = true;
    _session.addListener(_onSession);
    WidgetsBinding.instance.addObserver(this);
    _taps = _scheduler.opened.listen(_open);
    _onSession();
  }

  /// Quem navega (a casca, que tem o contexto das rotas). Um toque recebido
  /// sem ninguém para abrir fica guardado até aqui.
  void attach(void Function(ReminderTarget target) opener) {
    _opener = opener;
    if (_pendingOpen case final target?) {
      _pendingOpen = null;
      opener(target);
    }
  }

  void detach(void Function(ReminderTarget target) opener) {
    // Tear-offs do mesmo método são iguais (==), mas não idênticos.
    if (_opener == opener) _opener = null;
  }

  /// Abre o lembrete que iniciou o app, se houver.
  Future<void> openLaunchTarget() async {
    try {
      final target = await _scheduler.takeLaunchTarget();
      if (target != null) _open(target);
    } catch (error) {
      developer.log(
        'lembrete de abertura',
        name: 'kym.reminders',
        error: error,
      );
    }
  }

  void _open(ReminderTarget target) {
    final opener = _opener;
    if (opener == null || _session.user == null) {
      _pendingOpen = target;
      return;
    }
    opener(target);
  }

  void _onSession() {
    final user = _session.user;
    if (user?.id == _userId) return;
    _userId = user?.id;
    _changes?.cancel();
    _changes = null;
    if (user != null) {
      _listen(user);
    } else {
      _pendingOpen = null;
    }
    unawaited(refresh());
  }

  void _listen(AuthenticatedUser user) {
    // A primeira emissão já reagenda; as seguintes, a cada mudança.
    _changes = _refresh
        .changes(user)
        .listen(
          (_) => unawaited(refresh()),
          onError: (Object error) => developer.log(
            'ordens dos lembretes',
            name: 'kym.reminders',
            error: error,
          ),
        );
  }

  /// Reagenda agora. Chamadas durante um reagendamento viram uma só, logo
  /// depois dele.
  Future<void> refresh() {
    if (_running case final running?) {
      _again = true;
      return running;
    }
    return _running = _loop();
  }

  Future<void> _loop() async {
    try {
      do {
        _again = false;
        try {
          await _refresh(_session.user);
        } catch (error) {
          developer.log('reagendar', name: 'kym.reminders', error: error);
        }
      } while (_again);
    } finally {
      _running = null;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _session.user != null) {
      unawaited(refresh());
    }
  }

  void dispose() {
    if (!_started) return;
    _session.removeListener(_onSession);
    WidgetsBinding.instance.removeObserver(this);
    _changes?.cancel();
    _taps?.cancel();
  }
}
