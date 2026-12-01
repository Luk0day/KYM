import 'package:supabase_flutter/supabase_flutter.dart';

import '../../modules/stores/external/datasources/supabase_store_code_datasource.dart';
import '../../modules/stores/infra/datasources/store_code_remote_datasource.dart';
import '../config/env.dart';

/// No modo fake não há servidor: o código é conferido só no aparelho.
StoreCodeRemoteDataSource? createStoreCodeDataSource() {
  if (Env.useFakeAuth) return null;
  return SupabaseStoreCodeDataSource(Supabase.instance.client);
}
