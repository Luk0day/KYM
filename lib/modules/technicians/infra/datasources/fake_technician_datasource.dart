import 'technician_datasource.dart';

/// Modo fake (sem Supabase): o técnico de teste atende todas as lojas do seed.
class FakeTechnicianDataSource implements TechnicianDataSource {
  const FakeTechnicianDataSource();

  @override
  Future<List<Map<String, dynamic>>> fetchByStore(String storeId) async => [
    {'id': 'fake-tecnico-id', 'full_name': 'Técnico Teste'},
  ];
}
