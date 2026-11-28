abstract final class StorageKeys {
  static const String supabaseSession = 'kym.supabase.session';
  static const String fakeSessionUserId = 'kym.fake.session_user_id';
  static const String installationMarker = 'kym.installation.marker';
  static const String passwordRecoveryPending =
      'kym.auth.password_recovery_pending';

  /// Foto em captura (B38), para recuperá-la se o Android encerrar o app.
  static const String pendingPhotoCapture = 'kym.photos.pending_capture';
}
