import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../infra/datasources/store_code_remote_datasource.dart';

class SupabaseStoreCodeDataSource implements StoreCodeRemoteDataSource {
  SupabaseStoreCodeDataSource(
    this._client, {
    this.timeout = const Duration(seconds: 5),
  });

  final SupabaseClient _client;

  /// Curto: sem resposta, o cadastro segue só com a conferência local.
  final Duration timeout;

  @override
  Future<bool> isCodeTaken(String code, {String? exceptId}) async {
    var query = _client
        .from('stores')
        .select('id')
        .ilike('code', escapeLikePattern(code));
    if (exceptId != null) query = query.neq('id', exceptId);
    final rows = await query.limit(1).timeout(timeout);
    return rows.isNotEmpty;
  }
}

/// `ilike` trata `%` e `_` como curingas: escapados, o código é comparado
/// literalmente (só sem diferenciar maiúsculas).
String escapeLikePattern(String value) =>
    value.replaceAllMapped(RegExp(r'[\\%_]'), (m) => '\\${m[0]}');
