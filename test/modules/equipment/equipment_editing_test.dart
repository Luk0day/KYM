import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/database/app_database.dart' as local;
import 'package:kym/modules/equipment/domain/entities/equipment.dart';
import 'package:kym/modules/equipment/domain/entities/equipment_category.dart';
import 'package:kym/modules/equipment/domain/entities/equipment_draft.dart';
import 'package:kym/modules/equipment/domain/entities/equipment_status.dart';
import 'package:kym/modules/equipment/domain/errors/equipment_validation_exception.dart';
import 'package:kym/modules/equipment/domain/repositories/equipment_write_repository.dart';
import 'package:kym/modules/equipment/domain/rules/equipment_rules.dart';
import 'package:kym/modules/equipment/domain/usecases/save_equipment.dart';
import 'package:kym/modules/equipment/infra/repositories/equipment_repository_impl.dart';
import 'package:kym/modules/equipment/infra/repositories/equipment_write_repository_impl.dart';
import 'package:mocktail/mocktail.dart';

class _MockWriteRepository extends Mock implements EquipmentWriteRepository {}

final _today = DateTime(2026, 11, 28, 15);

final _equipment = Equipment(
  id: 'e1',
  storeId: 's1',
  name: 'Freezer',
  qrToken: 'qr',
  status: EquipmentStatus.operando,
  createdAt: _today,
);

void main() {
  setUpAll(
    () => registerFallbackValue(const EquipmentDraft(storeId: '', name: '')),
  );

  group('EquipmentCategory.fromStored', () {
    test('reconhece o código gravado', () {
      for (final category in EquipmentCategory.values) {
        expect(EquipmentCategory.fromStored(category.code), category);
      }
    });

    test('reconhece os nomes antigos do seed, sem acento nem maiúscula', () {
      expect(
        EquipmentCategory.fromStored('Climatização'),
        EquipmentCategory.arCondicionado,
      );
      expect(
        EquipmentCategory.fromStored('REFRIGERAÇÃO'),
        EquipmentCategory.refrigeracao,
      );
      expect(
        EquipmentCategory.fromStored('Câmara fria'),
        EquipmentCategory.camaraFria,
      );
      expect(
        EquipmentCategory.fromStored('Elétrica'),
        EquipmentCategory.eletrica,
      );
      expect(
        EquipmentCategory.fromStored('Ventilação'),
        EquipmentCategory.ventilacao,
      );
    });

    test('vazio ou desconhecido dá nulo', () {
      expect(EquipmentCategory.fromStored(null), isNull);
      expect(EquipmentCategory.fromStored('  '), isNull);
      expect(EquipmentCategory.fromStored('Hidráulica'), isNull);
    });
  });

  group('EquipmentRules', () {
    test('nome obrigatório', () {
      expect(
        EquipmentRules.validate(
          const EquipmentDraft(storeId: 's1', name: ' '),
          today: _today,
        ),
        {EquipmentField.name: EquipmentFieldError.required},
      );
    });

    test('instalação pode ser hoje, mas não depois', () {
      expect(
        EquipmentRules.validate(
          EquipmentDraft(storeId: 's1', name: 'A', installedAt: _today),
          today: _today,
        ),
        isEmpty,
      );
      expect(
        EquipmentRules.validate(
          EquipmentDraft(
            storeId: 's1',
            name: 'A',
            installedAt: DateTime(2026, 11, 29),
          ),
          today: _today,
        ),
        {EquipmentField.installedAt: EquipmentFieldError.inFuture},
      );
    });

    test('normalized zera a hora da instalação e limpa os textos', () {
      final d = EquipmentDraft(
        storeId: 's1',
        name: ' A ',
        brand: ' ',
        notes: ' ok ',
        installedAt: DateTime(2026, 1, 2, 13, 45),
      ).normalized();

      expect(d.name, 'A');
      expect(d.brand, isNull);
      expect(d.notes, 'ok');
      expect(d.installedAt, DateTime(2026, 1, 2));
    });
  });

  group('SaveEquipment', () {
    late _MockWriteRepository repository;
    late SaveEquipment save;

    setUp(() {
      repository = _MockWriteRepository();
      save = SaveEquipment(repository, clock: () => _today);
    });

    test('sem id cria, com id edita', () async {
      when(() => repository.create(any(), actorId: any(named: 'actorId')))
          .thenAnswer((_) async => _equipment);
      when(
        () => repository.update(any(), any(), actorId: any(named: 'actorId')),
      ).thenAnswer((_) async => _equipment);

      await save(
        const EquipmentDraft(storeId: 's1', name: 'A'),
        actorId: 'g',
      );
      await save(
        const EquipmentDraft(storeId: 's1', name: 'B'),
        id: 'e1',
        actorId: 'g',
      );

      verify(() => repository.create(any(), actorId: 'g')).called(1);
      verify(() => repository.update('e1', any(), actorId: 'g')).called(1);
    });

    test('formulário inválido não grava', () async {
      await expectLater(
        save(
          const EquipmentDraft(storeId: 's1', name: ''),
          actorId: 'g',
        ),
        throwsA(isA<EquipmentValidationException>()),
      );
      verifyNever(
        () => repository.create(any(), actorId: any(named: 'actorId')),
      );
    });
  });

  group('EquipmentWriteRepositoryImpl', () {
    late local.AppDatabase db;
    late EquipmentWriteRepositoryImpl repository;
    var nextId = 0;

    setUp(() async {
      nextId = 0;
      db = local.AppDatabase.forTesting(NativeDatabase.memory());
      repository = EquipmentWriteRepositoryImpl(
        db.equipmentsDao,
        db.outboxDao,
        EquipmentRepositoryImpl(db.equipmentsDao),
        idGenerator: () => 'uuid-${++nextId}',
        clock: () => DateTime.utc(2026, 11, 28, 12),
      );
      await db.storesDao.upsert(
        local.StoresCompanion.insert(
          id: 's1',
          name: 'Loja',
          qrToken: 'qr-s1',
          code: const Value('LJ-1'),
        ),
      );
    });

    tearDown(() => db.close());

    Map<String, dynamic> payloadOf(local.OutboxEntry e) =>
        jsonDecode(e.payload) as Map<String, dynamic>;

    test('criar grava com id e qr_token do aparelho e enfileira', () async {
      final created = await repository.create(
        EquipmentDraft(
          storeId: 's1',
          name: 'Freezer',
          category: EquipmentCategory.refrigeracao,
          brand: 'Metalfrio',
          serialNumber: 'FZ-1',
          status: EquipmentStatus.parado,
          installedAt: DateTime(2025, 3, 9),
        ),
        actorId: 'gestor',
      );

      expect(created.id, 'uuid-1');
      expect(created.qrToken, 'uuid-2');
      expect(created.category, 'refrigeracao');
      expect(created.status, EquipmentStatus.parado);

      final entry = (await db.outboxDao.listPending()).single;
      expect(entry.entity, local.OutboxEntity.equipment);
      expect(entry.operation, local.OutboxOperation.insert);
      expect(entry.userId, 'gestor');
      expect(payloadOf(entry), {
        'id': 'uuid-1',
        'store_id': 's1',
        'name': 'Freezer',
        'category': 'refrigeracao',
        'brand': 'Metalfrio',
        'model': null,
        'serial_number': 'FZ-1',
        'status': 'parado',
        'installed_at': '2025-03-09',
        'notes': null,
        'qr_token': 'uuid-2',
        'created_at': '2026-11-28T12:00:00.000Z',
      });
    });

    test(
      'editar enfileira as colunas e o store_id (para esperar a loja)',
      () async {
        final created = await repository.create(
          const EquipmentDraft(storeId: 's1', name: 'Freezer'),
          actorId: 'g',
        );

        final updated = await repository.update(
          created.id,
          const EquipmentDraft(
            storeId: 's1',
            name: 'Freezer 2',
            category: EquipmentCategory.outros,
            status: EquipmentStatus.emManutencao,
          ),
          actorId: 'g',
        );

        expect(updated.name, 'Freezer 2');
        expect(updated.status, EquipmentStatus.emManutencao);
        expect(updated.qrToken, created.qrToken);
        final payload = payloadOf((await db.outboxDao.listPending()).last);
        expect(payload['store_id'], 's1');
        expect(payload['status'], 'em_manutencao');
        expect(payload['category'], 'outros');
        expect(payload.containsKey('qr_token'), isFalse);
      },
    );

    test('editar sem escolher categoria mantém o texto antigo', () async {
      await db.equipmentsDao.upsert(
        local.EquipmentsCompanion.insert(
          id: 'e-antigo',
          storeId: 's1',
          name: 'Bomba',
          qrToken: 'qr-antigo',
          category: const Value('Hidráulica'),
        ),
      );

      final updated = await repository.update(
        'e-antigo',
        const EquipmentDraft(storeId: 's1', name: 'Bomba 2'),
        actorId: 'g',
      );

      expect(updated.category, 'Hidráulica');
      final payload = payloadOf((await db.outboxDao.listPending()).single);
      expect(payload.containsKey('category'), isFalse);
    });

    test('editar equipamento inexistente falha sem enfileirar', () async {
      await expectLater(
        repository.update(
          'nope',
          const EquipmentDraft(storeId: 's1', name: 'X'),
          actorId: 'g',
        ),
        throwsStateError,
      );
      expect(await db.outboxDao.listPending(), isEmpty);
    });

    test(
      'loja inexistente: a chave estrangeira impede e nada é enfileirado',
      () async {
        await expectLater(
          repository.create(
            const EquipmentDraft(storeId: 'nope', name: 'X'),
            actorId: 'g',
          ),
          throwsA(anything),
        );
        expect(await db.outboxDao.listPending(), isEmpty);
      },
    );
  });

  test('dateOnlyIso', () {
    expect(dateOnlyIso(null), isNull);
    expect(dateOnlyIso(DateTime(987, 1, 5)), '0987-01-05');
  });
}
