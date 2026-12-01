import 'package:supabase_flutter/supabase_flutter.dart';

import '../../modules/technicians/external/datasources/supabase_technician_datasource.dart';
import '../../modules/technicians/infra/datasources/fake_technician_datasource.dart';
import '../../modules/technicians/infra/datasources/technician_datasource.dart';
import '../config/env.dart';

TechnicianDataSource createTechnicianDataSource() {
  if (Env.useFakeAuth) return const FakeTechnicianDataSource();
  return SupabaseTechnicianDataSource(Supabase.instance.client);
}
