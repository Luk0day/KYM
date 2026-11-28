import 'dart:convert';

import '../../../../app/database/app_database.dart' as local;
import '../../../../app/database/daos/outbox_dao.dart';
import '../../domain/entities/store_assignments.dart';
import '../../domain/repositories/store_assignment_repository.dart';
import '../datasources/store_assignment_remote_datasource.dart';

class StoreAssignmentRepositoryImpl implements StoreAssignmentRepository {
  StoreAssignmentRepositoryImpl(this._remote, this._outbox);

  final StoreAssignmentRemoteDataSource _remote;
  final OutboxDao _outbox;

  /// Id do item da outbox: a atribuição não tem id próprio.
  static String entityIdFor(String storeId, String userId) =>
      '$storeId:$userId';

  @override
  Future<StoreAssignments> load(String storeId) async {
    final users = await _remote.listAssignableUsers();
    final assigned = await _remote.listAssignedUserIds(storeId);

    // O que foi salvo e ainda não subiu vale por cima do servidor, para a
    // tela não desfazer a última alteração antes da sincronização.
    final pending = await _outbox.listUnsent(
      local.OutboxEntity.storeAssignment,
    );
    for (final entry in pending) {
      final payload = _decode(entry.payload);
      if (payload == null || payload['store_id'] != storeId) continue;
      final userId = payload['user_id'];
      if (userId is! String) continue;
      switch (entry.operation) {
        case local.OutboxOperation.insert:
          assigned.add(userId);
        case local.OutboxOperation.delete:
          assigned.remove(userId);
        case local.OutboxOperation.update:
          break;
      }
    }

    return StoreAssignments(users: users, assignedIds: assigned);
  }

  @override
  Future<void> save(
    String storeId, {
    required Set<String> added,
    required Set<String> removed,
    required String actorId,
  }) => _outbox.transaction(() async {
    for (final (operation, users) in [
      (local.OutboxOperation.insert, added),
      (local.OutboxOperation.delete, removed),
    ]) {
      for (final userId in users) {
        await _outbox.enqueue(
          operation: operation,
          entity: local.OutboxEntity.storeAssignment,
          entityId: entityIdFor(storeId, userId),
          userId: actorId,
          payload: {'store_id': storeId, 'user_id': userId},
        );
      }
    }
  });

  static Map<String, dynamic>? _decode(String payload) {
    try {
      final decoded = jsonDecode(payload);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }
}
