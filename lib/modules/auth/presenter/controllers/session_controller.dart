import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

import '../../domain/entities/authenticated_user.dart';
import '../../domain/usecases/clear_local_data.dart';
import '../../domain/usecases/get_current_user.dart';
import '../../domain/usecases/sign_out.dart';

/// É um singleton (vive o app todo): a splash restaura a sessão, o login a
/// inicia e a área logada a encerra.
class SessionController extends ChangeNotifier {
  SessionController(
    this._getCurrentUser,
    this._signOut, {
    this._clearLocalData,
  });

  final GetCurrentUser _getCurrentUser;
  final SignOut _signOut;

  /// Limpa o banco local ao sair (B16). Nulo no modo fake, que vive do seed
  /// local.
  final ClearLocalData? _clearLocalData;

  AuthenticatedUser? _user;

  AuthenticatedUser? get user => _user;
  bool get isAuthenticated => _user != null;

  /// Qualquer falha vira "sem sessão". Antes, refaz a limpeza de um logout
  /// que não terminou.
  Future<void> restore() async {
    try {
      await _clearLocalData?.resumePending();
    } catch (error, stack) {
      developer.log(
        'falha ao refazer a limpeza dos dados locais',
        name: 'kym.auth',
        error: error,
        stackTrace: stack,
      );
    }
    try {
      _user = await _getCurrentUser();
    } catch (_) {
      _user = null;
    }
    notifyListeners();
  }

  void start(AuthenticatedUser user) {
    _user = user;
    notifyListeners();
  }

  /// Encerra a sessão e apaga os dados locais. A confirmação de pendências
  /// não enviadas é feita antes, na tela de perfil.
  Future<void> signOut() async {
    try {
      await _signOut();
    } catch (_) {
      // Mesmo que falhe no servidor, a sessão local é encerrada.
    }
    // Depois do signOut: a limpeza pausa a sincronização e espera a rodada em
    // andamento terminar antes de apagar o banco. Se falhar, tenta de novo;
    // se ainda falhar, fica marcada e é refeita na próxima abertura do app
    // ([restore]).
    for (var attempt = 1; attempt <= 2; attempt++) {
      try {
        await _clearLocalData?.call();
        break;
      } catch (error, stack) {
        developer.log(
          'falha ao limpar os dados locais (tentativa $attempt)',
          name: 'kym.auth',
          error: error,
          stackTrace: stack,
        );
      }
    }
    _user = null;
    notifyListeners();
  }
}
