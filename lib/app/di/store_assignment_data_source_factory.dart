import 'package:supabase_flutter/supabase_flutter.dart';

import '../../modules/stores/external/datasources/supabase_store_assignment_datasource.dart';
import '../../modules/stores/infra/datasources/fake_store_assignment_datasource.dart';
import '../../modules/stores/infra/datasources/store_assignment_remote_datasource.dart';
import '../config/env.dart';

/// No modo fake não há Supabase: as atribuições usam as contas de teste.
StoreAssignmentRemoteDataSource createStoreAssignmentDataSource() {
  if (Env.useFakeAuth) return FakeStoreAssignmentDataSource();
  return SupabaseStoreAssignmentDataSource(Supabase.instance.client);
}
