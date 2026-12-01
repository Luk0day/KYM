import 'package:flutter_test/flutter_test.dart';
import 'package:kym/modules/auth/domain/entities/user_role.dart';
import 'package:kym/modules/equipment/domain/entities/equipment.dart';
import 'package:kym/modules/equipment/domain/entities/equipment_category.dart';
import 'package:kym/modules/equipment/domain/entities/equipment_detail.dart';
import 'package:kym/modules/equipment/domain/entities/equipment_draft.dart';
import 'package:kym/modules/equipment/domain/entities/equipment_status.dart';
import 'package:kym/modules/equipment/domain/errors/equipment_validation_exception.dart';
import 'package:kym/modules/equipment/domain/rules/equipment_rules.dart';
import 'package:kym/modules/equipment/domain/usecases/save_equipment.dart';
import 'package:kym/modules/equipment/domain/usecases/watch_equipment_detail.dart';
import 'package:kym/modules/equipment/presenter/controllers/equipment_form_controller.dart';
import 'package:kym/modules/equipment/presenter/utils/equipment_form_messages.dart';
import 'package:kym/modules/stores/domain/entities/store.dart';
import 'package:kym/modules/stores/domain/usecases/watch_store_detail.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/store_fakes.dart';

class _MockWatchEquipment extends Mock implements WatchEquipmentDetail {}

class _MockWatchStore extends Mock implements WatchStoreDetail {}

class _MockSave extends Mock implements SaveEquipment {}

final _store = Store(
  id: 's1',
  name: 'Loja Centro',
  qrToken: 'qr',
  active: true,
  createdAt: DateTime(2026),
);

Equipment _equipment({String? category = 'Climatização'}) => Equipment(
  id: 'e1',
  storeId: 's1',
  name: 'Split',
  category: category,
  qrToken: 'qr-e1',
  status: EquipmentStatus.parado,
  installedAt: DateTime(2024, 5, 2),
  createdAt: DateTime(2026),
);

void main() {
  setUpAll(
    () => registerFallbackValue(const EquipmentDraft(storeId: '', name: '')),
  );

  late _MockWatchEquipment watchEquipment;
  late _MockWatchStore watchStore;
  late _MockSave save;
  late EquipmentFormController controller;

  setUp(() {
    watchEquipment = _MockWatchEquipment();
    watchStore = _MockWatchStore();
    save = _MockSave();
    controller = EquipmentFormController(
      watchEquipment,
      watchStore,
      save,
      sessionFor(UserRole.gestor),
    );
  });

  tearDown(() => controller.dispose());

  test('rótulos de categoria cobrem a lista e o texto antigo', () {
    for (final c in EquipmentCategory.values) {
      expect(equipmentCategoryLabel(c), isNotEmpty);
    }
    expect(storedCategoryLabel('Climatização'), 'Ar-condicionado');
    expect(storedCategoryLabel(' Hidráulica '), 'Hidráulica');
    expect(storedCategoryLabel(''), isNull);
    expect(
      equipmentFieldErrorMessage(
        EquipmentField.name,
        EquipmentFieldError.inFuture,
      ),
      isNotEmpty,
    );
  });

  test(
    'edição traz a categoria antiga reconhecida e os demais campos',
    () async {
      when(() => watchEquipment('e1')).thenAnswer(
        (_) => Stream.value(
          EquipmentDetail(equipment: _equipment(), store: _store, history: []),
        ),
      );

      await controller.load(equipmentId: 'e1');

      expect(controller.status, EquipmentFormStatus.ready);
      expect(controller.isEditing, isTrue);
      expect(controller.storeName, 'Loja Centro');
      expect(controller.category, EquipmentCategory.arCondicionado);
      expect(controller.legacyCategory, isNull);
      expect(controller.equipmentStatus, EquipmentStatus.parado);
      expect(controller.installedAt, DateTime(2024, 5, 2));
      expect(controller.isDirty, isFalse);

      controller.selectStatus(EquipmentStatus.operando);
      expect(controller.isDirty, isTrue);
    },
  );

  test('categoria fora da lista fica como texto até escolher outra', () async {
    when(() => watchEquipment('e1')).thenAnswer(
      (_) => Stream.value(
        EquipmentDetail(
          equipment: _equipment(category: 'Hidráulica'),
          history: [],
        ),
      ),
    );

    await controller.load(equipmentId: 'e1');
    expect(controller.category, isNull);
    expect(controller.legacyCategory, 'Hidráulica');

    controller.selectCategory(EquipmentCategory.outros);
    expect(controller.legacyCategory, isNull);
    expect(controller.isDirty, isTrue);
  });

  test('novo equipamento: loja inexistente, erro e sucesso', () async {
    when(() => watchStore('nope')).thenAnswer((_) => Stream.value(null));
    await controller.load(storeId: 'nope');
    expect(controller.status, EquipmentFormStatus.notFound);

    when(() => watchStore('s1')).thenAnswer((_) => Stream.error(Exception()));
    await controller.load(storeId: 's1');
    expect(controller.status, EquipmentFormStatus.error);

    when(() => watchStore('s1')).thenAnswer((_) => Stream.value(_store));
    await controller.retry();
    expect(controller.status, EquipmentFormStatus.ready);
    expect(controller.isEditing, isFalse);
    expect(controller.equipmentStatus, EquipmentStatus.operando);
  });

  test('salvar manda o rascunho com os campos escolhidos', () async {
    when(() => watchStore('s1')).thenAnswer((_) => Stream.value(_store));
    when(
      () => save(
        any(),
        id: any(named: 'id'),
        actorId: any(named: 'actorId'),
      ),
    ).thenAnswer((_) async => _equipment());
    await controller.load(storeId: 's1');

    controller
      ..selectCategory(EquipmentCategory.refrigeracao)
      ..selectInstalledAt(DateTime(2025, 1, 1))
      ..selectStatus(null);
    controller.name.text = 'Freezer';
    controller.notes.text = 'Perto da porta';

    expect(await controller.save(), isNotNull);
    final draft =
        verify(() => save(captureAny(), id: null, actorId: 'user-1'))
                .captured
                .single
            as EquipmentDraft;
    expect(draft.storeId, 's1');
    expect(draft.name, 'Freezer');
    expect(draft.category, EquipmentCategory.refrigeracao);
    expect(draft.installedAt, DateTime(2025, 1, 1));
    expect(draft.notes, 'Perto da porta');
    expect(controller.isEditing, isTrue);
  });

  test('erros de validação e de gravação viram mensagens', () async {
    when(() => watchStore('s1')).thenAnswer((_) => Stream.value(_store));
    await controller.load(storeId: 's1');

    when(
      () => save(
        any(),
        id: any(named: 'id'),
        actorId: any(named: 'actorId'),
      ),
    ).thenThrow(
      const EquipmentValidationException({
        EquipmentField.name: EquipmentFieldError.required,
      }),
    );
    expect(await controller.save(), isNull);
    expect(
      controller.errors[EquipmentField.name],
      'Informe o nome do equipamento.',
    );

    when(
      () => save(
        any(),
        id: any(named: 'id'),
        actorId: any(named: 'actorId'),
      ),
    ).thenThrow(StateError('disco'));
    expect(await controller.save(), isNull);
    expect(controller.saveError, equipmentFormSaveError);
    expect(controller.errors, isEmpty);
  });
}
