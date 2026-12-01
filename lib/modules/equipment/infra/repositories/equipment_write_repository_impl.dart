import 'package:drift/drift.dart' show Value;

import '../../../../app/database/app_database.dart' as local;
import '../../../../app/database/daos/equipments_dao.dart';
import '../../../../app/database/daos/outbox_dao.dart';
import '../../domain/entities/equipment.dart';
import '../../domain/entities/equipment_draft.dart';
import '../../domain/entities/equipment_status.dart';
import '../../domain/repositories/equipment_repository.dart';
import '../../domain/repositories/equipment_write_repository.dart';

class EquipmentWriteRepositoryImpl implements EquipmentWriteRepository {
  EquipmentWriteRepositoryImpl(
    this._equipments,
    this._outbox,
    this._reader, {
    required this._idGenerator,
    this._clock = DateTime.now,
  });

  final EquipmentsDao _equipments;
  final OutboxDao _outbox;

  /// Lê a entidade de domínio depois de gravar.
  final EquipmentRepository _reader;

  /// Gera os uuids do id e do `qr_token`.
  final String Function() _idGenerator;
  final DateTime Function() _clock;

  @override
  Future<Equipment> create(
    EquipmentDraft draft, {
    required String actorId,
  }) async {
    final id = _idGenerator();
    final qrToken = _idGenerator();
    final now = _clock();

    await _equipments.transaction(() async {
      await _equipments.upsert(
        local.EquipmentsCompanion.insert(
          id: id,
          storeId: draft.storeId,
          name: draft.name,
          category: Value(draft.category?.code),
          brand: Value(draft.brand),
          model: Value(draft.model),
          serialNumber: Value(draft.serialNumber),
          qrToken: qrToken,
          status: Value(equipmentStatusToLocal(draft.status)),
          installedAt: Value(draft.installedAt),
          notes: Value(draft.notes),
          createdAt: Value(now),
        ),
      );
      await _outbox.enqueue(
        operation: local.OutboxOperation.insert,
        entity: local.OutboxEntity.equipment,
        entityId: id,
        userId: actorId,
        payload: {
          'id': id,
          'store_id': draft.storeId,
          ..._fields(draft),
          'qr_token': qrToken,
          'created_at': now.toUtc().toIso8601String(),
        },
      );
    });

    return (await _reader.findById(id))!;
  }

  @override
  Future<Equipment> update(
    String id,
    EquipmentDraft draft, {
    required String actorId,
  }) async {
    await _equipments.transaction(() async {
      final current = await _equipments.findById(id);
      if (current == null) {
        throw StateError('equipamento $id não existe no banco local');
      }
      await (_equipments.update(
        _equipments.equipments,
      )..where((e) => e.id.equals(id))).write(
        local.EquipmentsCompanion(
          name: Value(draft.name),
          // Sem categoria escolhida, fica a atual: um texto antigo fora da
          // lista fechada não se perde ao editar outro campo.
          category: draft.category == null
              ? const Value.absent()
              : Value(draft.category!.code),
          brand: Value(draft.brand),
          model: Value(draft.model),
          serialNumber: Value(draft.serialNumber),
          status: Value(equipmentStatusToLocal(draft.status)),
          installedAt: Value(draft.installedAt),
          notes: Value(draft.notes),
        ),
      );
      await _outbox.enqueue(
        operation: local.OutboxOperation.update,
        entity: local.OutboxEntity.equipment,
        entityId: id,
        userId: actorId,
        // A loja não muda na edição. O store_id vai junto para a fila esperar
        // a loja, se ela ainda não tiver subido.
        payload: {'store_id': current.storeId, ..._fields(draft)}
          ..removeWhere((k, v) => k == 'category' && v == null),
      );
    });

    return (await _reader.findById(id))!;
  }

  static Map<String, Object?> _fields(EquipmentDraft draft) => {
    'name': draft.name,
    'category': draft.category?.code,
    'brand': draft.brand,
    'model': draft.model,
    'serial_number': draft.serialNumber,
    'status': equipmentStatusToLocal(draft.status).dbValue,
    'installed_at': dateOnlyIso(draft.installedAt),
    'notes': draft.notes,
  };
}

/// `installed_at` é `date` no Postgres: só ano, mês e dia (`2026-11-28`).
String? dateOnlyIso(DateTime? date) {
  if (date == null) return null;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${date.year.toString().padLeft(4, '0')}-${two(date.month)}-'
      '${two(date.day)}';
}

local.EquipmentStatus equipmentStatusToLocal(EquipmentStatus status) =>
    switch (status) {
      EquipmentStatus.operando => local.EquipmentStatus.operando,
      EquipmentStatus.emManutencao => local.EquipmentStatus.emManutencao,
      EquipmentStatus.parado => local.EquipmentStatus.parado,
    };
