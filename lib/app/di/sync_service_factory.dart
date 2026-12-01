import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/env.dart';
import '../database/app_database.dart';
import '../sync/external/io_local_file_store.dart';
import '../sync/external/supabase_remote_file_storage.dart';
import '../sync/external/supabase_remote_sync_datasource.dart';
import '../sync/incremental_puller.dart';
import '../sync/photo_uploader.dart';
import '../sync/signature_uploader.dart';
import '../sync/sync_service.dart';

/// No modo fake não há Supabase, então não há sincronização: o app roda só com
/// o seed local.
SyncService? createSyncService(AppDatabase database) {
  if (Env.useFakeAuth) return null;

  final client = Supabase.instance.client;
  final remote = SupabaseRemoteSyncDataSource(client);
  final storage = SupabaseRemoteFileStorage(client);
  return SyncService(
    outbox: database.outboxDao,
    remote: remote,
    puller: IncrementalPuller(db: database, remote: remote),
    uploader: PhotoUploader(
      db: database,
      remote: storage,
      files: const IoLocalFileStore(),
    ),
    signatureUploader: SignatureUploader(
      db: database,
      remote: storage,
      files: const IoLocalFileStore(),
    ),
  );
}
