import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/errors/technician_failure.dart';
import '../../infra/datasources/technician_datasource.dart';

/// Lê direto do Supabase: o RLS deixa o gestor ver todos os perfis e todas as
/// atribuições de loja.
class SupabaseTechnicianDataSource implements TechnicianDataSource {
  SupabaseTechnicianDataSource(
    this._client, {
    this.timeout = const Duration(seconds: 15),
  });

  final SupabaseClient _client;
  final Duration timeout;

  @override
  Future<List<Map<String, dynamic>>> fetchByStore(String storeId) async {
    try {
      final rows = await _client
          .from('store_assignments')
          .select('profiles!inner(id, full_name, role)')
          .eq('store_id', storeId)
          .eq('profiles.role', 'tecnico')
          .timeout(timeout);
      return [
        for (final row in rows)
          if (row['profiles'] case final Map<String, dynamic> profile) profile,
      ];
    } on SocketException {
      throw const TechnicianFailure(TechnicianFailureType.network);
    } on TimeoutException {
      throw const TechnicianFailure(TechnicianFailureType.network);
    } on http.ClientException {
      throw const TechnicianFailure(TechnicianFailureType.network);
    } on AuthRetryableFetchException {
      throw const TechnicianFailure(TechnicianFailureType.network);
    } on PostgrestException {
      throw const TechnicianFailure(TechnicianFailureType.server);
    }
  }
}
