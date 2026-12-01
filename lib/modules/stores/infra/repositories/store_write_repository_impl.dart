import 'package:drift/drift.dart' show Value;

import '../../../../app/database/app_database.dart' as local;
import '../../../../app/database/daos/outbox_dao.dart';
import '../../../../app/database/daos/stores_dao.dart';
import '../../domain/entities/store.dart';
import '../../domain/entities/store_draft.dart';
import '../../domain/repositories/store_write_repository.dart';
import '../datasources/store_code_remote_datasource.dart';

class StoreWriteRepositoryImpl implements StoreWriteRepository {
  StoreWriteRepositoryImpl(
    this._stores,
    this._outbox, {
    required this._idGenerator,
    this._clock = DateTime.now,
    this._codeRemote,
  });

  final StoresDao _stores;
  final OutboxDao _outbox;

  /// Conferência do código no servidor; nula no modo fake e nos testes.
  final StoreCodeRemoteDataSource? _codeRemote;

  /// SQLSTATE de valor repetido em coluna `unique`.
  static const uniqueViolation = '23505';

  /// Gera os uuids do id e do `qr_token`.
  final String Function() _idGenerator;
  final DateTime Function() _clock;

  @override
  Future<bool> isCodeTaken(String code, {String? exceptId}) async {
    if (await _stores.isCodeTaken(code, exceptId: exceptId)) return true;
    final remote = _codeRemote;
    if (remote == null) return false;
    try {
      return await remote.isCodeTaken(code, exceptId: exceptId);
    } catch (_) {
      // Sem internet ou erro do servidor: a loja é salva e, se o código
      // existir lá, a recusa aparece no detalhe e no formulário da loja.
      return false;
    }
  }

  @override
  Stream<bool> watchCodeRejected(String id) => _outbox.watchRejection(
    entity: local.OutboxEntity.store,
    entityId: id,
    code: uniqueViolation,
  );

  @override
  Future<Store> create(StoreDraft draft, {required String actorId}) async {
    final id = _idGenerator();
    final qrToken = _idGenerator();
    final now = _clock();

    await _stores.transaction(() async {
      await _stores.upsert(
        local.StoresCompanion.insert(
          id: id,
          name: draft.name,
          code: Value(draft.code),
          address: Value(draft.address),
          city: Value(draft.city),
          latitude: Value(draft.latitude),
          longitude: Value(draft.longitude),
          qrToken: qrToken,
          active: const Value(true),
          createdAt: Value(now),
        ),
      );
      await _outbox.enqueue(
        operation: local.OutboxOperation.insert,
        entity: local.OutboxEntity.store,
        entityId: id,
        userId: actorId,
        payload: {
          'id': id,
          ..._fields(draft),
          // O banco gera o qr_token por padrão, mas o Drift exige o valor:
          // gerado aqui, o QR impresso antes do envio continua valendo.
          'qr_token': qrToken,
          'active': true,
          'created_at': now.toUtc().toIso8601String(),
        },
      );
    });

    return (await _find(id))!;
  }

  @override
  Future<Store> update(
    String id,
    StoreDraft draft, {
    required String actorId,
  }) async {
    await _stores.transaction(() async {
      final updated =
          await (_stores.update(
            _stores.stores,
          )..where((s) => s.id.equals(id))).write(
            local.StoresCompanion(
              name: Value(draft.name),
              code: Value(draft.code),
              address: Value(draft.address),
              city: Value(draft.city),
              latitude: Value(draft.latitude),
              longitude: Value(draft.longitude),
            ),
          );
      if (updated == 0) {
        throw StateError('loja $id não existe no banco local');
      }
      // Um insert recusado (ex.: código repetido) seguraria esta edição para
      // sempre: ele passa a levar os valores novos e volta à fila.
      await _outbox.rewriteUnsent(
        entity: local.OutboxEntity.store,
        entityId: id,
        fields: _fields(draft),
      );
      await _outbox.enqueue(
        operation: local.OutboxOperation.update,
        entity: local.OutboxEntity.store,
        entityId: id,
        userId: actorId,
        payload: _fields(draft),
      );
    });

    return (await _find(id))!;
  }

  @override
  Future<void> setActive(String id, bool active, {required String actorId}) =>
      _stores.transaction(() async {
        final updated =
            await (_stores.update(_stores.stores)
                  ..where((s) => s.id.equals(id)))
                .write(local.StoresCompanion(active: Value(active)));
        if (updated == 0) {
          throw StateError('loja $id não existe no banco local');
        }
        await _outbox.enqueue(
          operation: local.OutboxOperation.update,
          entity: local.OutboxEntity.store,
          entityId: id,
          userId: actorId,
          payload: {'active': active},
        );
      });

  /// Colunas editáveis, com os nomes do Postgres. Os nulos vão junto para
  /// apagar o valor no servidor.
  static Map<String, Object?> _fields(StoreDraft draft) => {
    'name': draft.name,
    'code': draft.code,
    'address': draft.address,
    'city': draft.city,
    'latitude': draft.latitude,
    'longitude': draft.longitude,
  };

  Future<Store?> _find(String id) async {
    final row = await _stores.findById(id);
    if (row == null) return null;
    return Store(
      id: row.id,
      name: row.name,
      code: row.code,
      address: row.address,
      city: row.city,
      latitude: row.latitude,
      longitude: row.longitude,
      qrToken: row.qrToken,
      active: row.active,
      createdAt: row.createdAt,
    );
  }
}
