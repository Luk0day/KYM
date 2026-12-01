import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

class Env {
  static String get supabaseUrl => dotenv.env['SUPABASE_URL']!;
  static String get supabasePublishableKey =>
      dotenv.env['SUPABASE_PUBLISHABLE_KEY']!;

  static String? get passwordResetRedirectUrl {
    final value = dotenv.env['PASSWORD_RESET_REDIRECT_URL']?.trim();
    return (value == null || value.isEmpty) ? null : value;
  }
  /// Client ID do cliente OAuth **Web** do Google Cloud (o mesmo usado no
  /// provedor Google do Supabase). Vazio desativa o login com Google.
  static String get googleWebClientId =>
      dotenv.env['GOOGLE_WEB_CLIENT_ID']?.trim() ?? '';

  /// Permite rodar o app antes de o Supabase estar configurado na nuvem.
  static bool get useFakeAuth =>
      dotenv.env['USE_FAKE_AUTH']?.trim().toLowerCase() == 'true';

  /// Botão "Continuar com Google" na tela de login.
  static bool get showGoogleSignIn => googleSignInAvailable(
    fakeAuth: useFakeAuth,
    platform: defaultTargetPlatform,
  );

  /// No iOS o Google Sign-In nativo exige `GIDClientID` e o URL scheme
  /// reverso no Info.plist, que dependem de um cliente OAuth iOS que o grupo
  /// ainda não tem (B54). Sem eles o plugin falha, então o botão some no iOS.
  /// O login fake não usa o plugin e mantém o botão.
  @visibleForTesting
  static bool googleSignInAvailable({
    required bool fakeAuth,
    required TargetPlatform platform,
  }) => fakeAuth || platform != TargetPlatform.iOS;
}
