import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show StringCharacters;

import '../../../auth/domain/entities/authenticated_user.dart';
import '../../../auth/domain/entities/user_role.dart';
import '../../../auth/presenter/controllers/session_controller.dart';
import '../../../sync/domain/entities/unsent_operations.dart';
import '../../domain/services/app_version_provider.dart';
import '../../domain/usecases/notification_preference.dart';
import '../../domain/usecases/prepare_sign_out.dart';
import '../../domain/usecases/sync_now.dart';

/// Resultado de um pedido para sair.
sealed class SignOutOutcome {
  const SignOutOutcome();
}

/// Saiu: a tela vai para o login.
class SignedOut extends SignOutOutcome {
  const SignedOut();
}

/// Outra ação (sincronizar agora) está em andamento: nada foi feito.
class SignOutBusy extends SignOutOutcome {
  const SignOutBusy();
}

/// Há operações não enviadas: a tela pergunta antes de sair.
class NeedsConfirmation extends SignOutOutcome {
  const NeedsConfirmation(this.unsent);

  /// Nulo se não deu para contar.
  final UnsentOperations? unsent;
}

/// Tela de perfil (B16): dados do usuário, notificações, sincronizar agora e
/// sair. Vive enquanto a aba estiver aberta.
class ProfileController extends ChangeNotifier {
  ProfileController(
    this._session,
    this._getNotifications,
    this._setNotifications,
    this._countUnsent,
    this._syncBeforeSignOut,
    this._syncNow,
    this._version,
  );

  final SessionController _session;
  final GetNotificationsEnabled _getNotifications;
  final SetNotificationsEnabled _setNotifications;
  final CountUnsentOperations _countUnsent;
  final SyncBeforeSignOut _syncBeforeSignOut;
  final SyncNow _syncNow;
  final AppVersionProvider _version;

  bool _notificationsEnabled = true;
  bool _notificationsLoaded = false;
  bool _notificationsFailed = false;
  int _notificationsVersion = 0;
  String? _appVersion;
  bool _syncing = false;
  bool _signingOut = false;
  bool _disposed = false;

  AuthenticatedUser? get user => _session.user;

  /// O lojista não recebe lembretes (B49), então não vê o switch.
  bool get showsNotifications {
    final role = user?.role;
    return role == UserRole.tecnico || role == UserRole.gestor;
  }

  bool get notificationsEnabled => _notificationsEnabled;

  /// A preferência foi lida (até lá o switch fica desabilitado).
  bool get notificationsLoaded => _notificationsLoaded;

  /// A última mudança do switch não foi salva.
  bool get notificationsFailed => _notificationsFailed;

  /// Nula até ser lida, ou se não deu para ler.
  String? get appVersion => _appVersion;

  /// "Sincronizar agora" em andamento.
  bool get isSyncing => _syncing;

  /// Saída em andamento (inclusive o "Sincronizar e sair").
  bool get isSigningOut => _signingOut;

  /// Sair só é possível sem sincronização nem saída em andamento.
  bool get canSignOut => !_syncing && !_signingOut;

  /// Iniciais do nome (ou do e-mail) para o avatar.
  String get initials {
    final source = (user?.displayName?.trim().isNotEmpty ?? false)
        ? user!.displayName!.trim()
        : (user?.email ?? '').split('@').first;
    final words = source
        .split(RegExp(r'[\s._-]+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return '?';
    // Por grafema: um emoji ou uma letra com acento decomposto não pode ser
    // cortado no meio.
    final first = words.first.characters.first;
    final last = words.length > 1 ? words.last.characters.first : '';
    return (first + last).toUpperCase();
  }

  Future<void> load() async {
    final enabled = await _getNotifications();
    String? version;
    try {
      version = await _version.version();
    } catch (error) {
      developer.log('versão do app', name: 'kym.profile', error: error);
    }
    if (_disposed) return;
    _notificationsEnabled = enabled;
    _notificationsLoaded = true;
    _appVersion = version;
    notifyListeners();
  }

  /// Muda o switch na hora; se não salvar, volta e avisa. Só a gravação mais
  /// recente pode reverter: a falha de uma antiga não desfaz a escolha nova.
  Future<void> setNotificationsEnabled(bool enabled) async {
    final previous = _notificationsEnabled;
    final version = ++_notificationsVersion;
    _notificationsEnabled = enabled;
    _notificationsFailed = false;
    notifyListeners();
    try {
      await _setNotifications(enabled);
    } catch (error) {
      developer.log('preferência de lembretes', name: 'kym.profile', error: error);
      if (_disposed || version != _notificationsVersion) return;
      _notificationsEnabled = previous;
      _notificationsFailed = true;
      notifyListeners();
    }
  }

  /// "Sincronizar agora". Falta de rede e recusas aparecem no indicador;
  /// devolve `false` só em erro inesperado.
  Future<bool> syncNow() async {
    if (_syncing || _signingOut) return true;
    _setSyncing(true);
    try {
      await _syncNow();
      return true;
    } catch (error) {
      developer.log('sincronizar agora', name: 'kym.profile', error: error);
      return false;
    } finally {
      _setSyncing(false);
    }
  }

  /// Toque em "Sair": sem pendências sai direto; com pendências, pede
  /// confirmação.
  Future<SignOutOutcome> requestSignOut() async {
    if (!canSignOut) return const SignOutBusy();
    // Marcado antes da contagem: um segundo toque durante ela não abre outro
    // diálogo nem sai duas vezes.
    _setSigningOut(true);
    final unsent = await _safeCount();
    if (unsent == null || !unsent.isEmpty) {
      // Libera para o laço da tela chamar syncAndSignOut ou signOutAnyway.
      _setSigningOut(false);
      return NeedsConfirmation(unsent);
    }
    await _signOut();
    return const SignedOut();
  }

  /// "Sincronizar e sair": só sai se a fila zerar. Senão, devolve o que
  /// ficou.
  Future<SignOutOutcome> syncAndSignOut() async {
    if (!canSignOut) return const SignOutBusy();
    _setSigningOut(true);
    UnsentOperations? remaining;
    try {
      remaining = await _syncBeforeSignOut();
    } catch (error) {
      developer.log('sincronizar e sair', name: 'kym.profile', error: error);
      remaining = await _safeCount();
    }
    if (remaining == null || !remaining.isEmpty) {
      _setSigningOut(false);
      return NeedsConfirmation(remaining);
    }
    await _signOut();
    return const SignedOut();
  }

  /// "Sair mesmo assim": as operações não enviadas são perdidas.
  Future<SignOutOutcome> signOutAnyway() async {
    if (!canSignOut) return const SignOutBusy();
    await _signOut();
    return const SignedOut();
  }

  Future<UnsentOperations?> _safeCount() async {
    try {
      return await _countUnsent();
    } catch (error) {
      // Sem como contar: nulo, e a tela pergunta mesmo assim.
      developer.log('contar pendências', name: 'kym.profile', error: error);
      return null;
    }
  }

  /// Deu certo: o estado fica em "saindo" até a navegação tirar a tela, para
  /// ela não redesenhar sem usuário (avatar "?") por um quadro. Só o erro
  /// devolve o botão.
  Future<void> _signOut() async {
    _setSigningOut(true);
    try {
      await _session.signOut();
    } catch (_) {
      _setSigningOut(false);
      rethrow;
    }
  }

  void _setSyncing(bool value) {
    _syncing = value;
    if (!_disposed) notifyListeners();
  }

  void _setSigningOut(bool value) {
    _signingOut = value;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
