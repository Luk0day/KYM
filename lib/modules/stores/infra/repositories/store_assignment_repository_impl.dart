import 'dart:convert';

import '../../../../app/database/app_database.dart' as local;
import '../../../../app/database/daos/outbox_dao.dart';
import '../../../../app/sync/retry_policy.dart';
import '../../domain/entities/store_assignments.dart';
import '../../domain/repositories/store_assignment_repository.dart';
import '../datasources/store_assignment_remote_datasource.dart';

class StoreAssignmentRepositoryImpl implements StoreAssignmentRepository {
  StoreAssignmentRepositoryImpl(
    this._remote,
    this._outbox, {
    RetryPolicy retryPolicy = const RetryPolicy(),
  }) : _maxAttempts = retryPolicy.maxAttempts;

  final StoreAssignmentRemoteDataSource _remote;
  final OutboxDao _outbox;

  /// A partir de tantas falhas o item não sobe mais sozinho (mesma régua do
  /// `SyncService`).
  final int _maxAttempts;

  /// Id do item da outbox: a atribuição não tem id próprio.
  static String entityIdFor(String storeId, String userId) =>
      '$storeId:$userId';

  @override
  Future<StoreAssignments> load(String storeId) async {
    final users = await _remote.listAssignableUsers();
    final assigned = await _remote.listAssignedUserIds(storeId);

    // O que foi salvo e ainda não subiu vale por cima do servidor, para a
    // tela não desfazer a última alteração antes da sincronização. O que
    // esgotou as tentativas não sobe mais e segura as alterações seguintes da
    // mesma pessoa (o `SyncService` bloqueia pelo id): para ela vale o
    // servidor, e ela fica em [StoreAssignments.failedIds] para o gestor
    // refazer.
    final failed = <String>{};
    final pending = await _outbox.listUnsent(
      local.OutboxEntity.storeAssignment,
    );
    for (final entry in pending) {
      final payload = _decode(entry.payload);
      if (payload == null || payload['store_id'] != storeId) continue;
      final userId = payload['user_id'];
      if (userId is! String) continue;
      if (failed.contains(userId) || _isExhausted(entry)) {
        failed.add(userId);
        continue;
      }
      switch (entry.operation) {
        case local.OutboxOperation.insert:
          assigned.add(userId);
        case local.OutboxOperation.delete:
          assigned.remove(userId);
        case local.OutboxOperation.update:
          break;
      }
    }

    return StoreAssignments(
      users: users,
      assignedIds: assigned,
      failedIds: failed,
    );
  }

  @override
  Future<void> save(
    String storeId, {
    required Set<String> added,
    required Set<String> removed,
    required String actorId,
  }) => _outbox.transaction(() async {
    // O que esgotou as tentativas segura as operações seguintes da mesma
    // pessoa na fila. Salvar de novo é a decisão do gestor sobre a loja: vale
    // a lista que ele vê agora (a do servidor, para essas pessoas), e saem da
    // fila o item esgotado e os que estavam presos atrás dele.
    final stuck = {
      for (final entry in await _outbox.listExhausted(
        maxAttempts: _maxAttempts,
      ))
        if (entry.entity == local.OutboxEntity.storeAssignment &&
            _decode(entry.payload)?['store_id'] == storeId)
          entry.entityId,
    };
    if (stuck.isNotEmpty) {
      await _outbox.deleteItems([
        for (final entry in await _outbox.listUnsent(
          local.OutboxEntity.storeAssignment,
        ))
          if (stuck.contains(entry.entityId) &&
              entry.status != local.OutboxStatus.processing)
            entry.id,
      ]);
    }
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

  bool _isExhausted(local.OutboxEntry entry) =>
      entry.status == local.OutboxStatus.failed &&
      entry.attempts >= _maxAttempts;

  static Map<String, dynamic>? _decode(String payload) {
    try {
      final decoded = jsonDecode(payload);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }
}
