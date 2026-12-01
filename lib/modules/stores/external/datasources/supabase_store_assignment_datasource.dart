import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../app/sync/external/supabase_remote_sync_datasource.dart'
    show classifySyncError;
import '../../../../app/sync/sync_exception.dart';
import '../../domain/entities/assignable_user.dart';
import '../../domain/errors/store_assignments_exception.dart';
import '../../infra/datasources/store_assignment_remote_datasource.dart';

class SupabaseStoreAssignmentDataSource
    implements StoreAssignmentRemoteDataSource {
  SupabaseStoreAssignmentDataSource(
    this._client, {
    this.timeout = const Duration(seconds: 15),
  });

  final SupabaseClient _client;

  /// Sem resposta nesse tempo, conta como sem internet.
  final Duration timeout;

  @override
  Future<List<AssignableUser>> listAssignableUsers() => _guard(() async {
    final rows = await _client
        .from('profiles')
        .select('id, full_name, role')
        .inFilter('role', [for (final r in assignableRoles) r.name])
        .order('full_name');
    return [
      for (final row in rows)
        if (assignableRoleFrom(row['role']) case final role?)
          AssignableUser(
            id: row['id'] as String,
            name: (row['full_name'] as String?)?.trim() ?? '',
            role: role,
          ),
    ];
  });

  @override
  Future<Set<String>> listAssignedUserIds(String storeId) => _guard(() async {
    final rows = await _client
        .from('store_assignments')
        .select('user_id')
        .eq('store_id', storeId);
    return {for (final row in rows) row['user_id'] as String};
  });

  Future<T> _guard<T>(Future<T> Function() body) async {
    try {
      return await body().timeout(timeout);
    } catch (error) {
      // Mesma régua da sincronização: rede, sessão vencida e 5xx são
      // passageiros; o resto é recusa do servidor.
      final classified = classifySyncError(error);
      throw StoreAssignmentsException(
        classified is SyncNetworkException
            ? StoreAssignmentsFailure.offline
            : StoreAssignmentsFailure.server,
        classified.toString(),
      );
    }
  }
}
