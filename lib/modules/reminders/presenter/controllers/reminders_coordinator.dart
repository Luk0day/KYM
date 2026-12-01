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
  OpenedReminder? _pendingOpen;

  bool _started = false;
  String? _userId;
  StreamSubscription<void>? _changes;
  StreamSubscription<OpenedReminder>? _taps;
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
    if (_pendingOpen case final pending? when _session.user != null) {
      _pendingOpen = null;
      _deliver(pending, opener);
    }
  }

  void detach(void Function(ReminderTarget target) opener) {
    // Tear-offs do mesmo método são iguais (==), mas não idênticos.
    if (_opener == opener) _opener = null;
  }

  /// Abre o lembrete que iniciou o app, se houver.
  Future<void> openLaunchTarget() async {
    try {
      final opened = await _scheduler.takeLaunchTarget();
      if (opened != null) _open(opened);
    } catch (error) {
      developer.log(
        'lembrete de abertura',
        name: 'kym.reminders',
        error: error,
      );
    }
  }

  void _open(OpenedReminder opened) {
    final opener = _opener;
    if (opener == null || _session.user == null) {
      _pendingOpen = opened;
      return;
    }
    _deliver(opened, opener);
  }

  /// Só abre para o usuário para quem o lembrete foi montado. Vale para o
  /// toque com o app aberto, para o que abriu o app e para o que ficou
  /// guardado: a sessão pode ter mudado (sessão expirada e login de outra
  /// pessoa, notificação de quem saiu ainda na bandeja). Payload antigo, sem
  /// dono, também é descartado.
  void _deliver(
    OpenedReminder opened,
    void Function(ReminderTarget target) opener,
  ) {
    if (opened.userId == null || opened.userId != _session.user?.id) {
      developer.log(
        'lembrete descartado: não é do usuário logado',
        name: 'kym.reminders',
      );
      return;
    }
    opener(opened.target);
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
