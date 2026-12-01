import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kym/modules/auth/domain/entities/user_role.dart';
import 'package:kym/modules/stores/domain/entities/assignable_user.dart';
import 'package:kym/modules/stores/domain/entities/store.dart';
import 'package:kym/modules/stores/domain/entities/store_assignments.dart';
import 'package:kym/modules/stores/domain/entities/store_draft.dart';
import 'package:kym/modules/stores/domain/errors/store_assignments_exception.dart';
import 'package:kym/modules/stores/domain/usecases/load_store_assignments.dart';
import 'package:kym/modules/stores/domain/usecases/save_store.dart';
import 'package:kym/modules/stores/domain/usecases/save_store_assignments.dart';
import 'package:kym/modules/stores/domain/usecases/set_store_active.dart';
import 'package:kym/modules/stores/domain/usecases/watch_store_code_rejected.dart';
import 'package:kym/modules/stores/domain/usecases/watch_store_detail.dart';
import 'package:kym/modules/stores/domain/rules/store_rules.dart';
import 'package:kym/modules/stores/presenter/controllers/store_assignments_controller.dart';
import 'package:kym/modules/stores/presenter/controllers/store_form_controller.dart';
import 'package:kym/modules/stores/presenter/utils/store_form_messages.dart';
import 'package:kym/shared/domain/first_value.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/store_fakes.dart';

class _MockWatchStore extends Mock implements WatchStoreDetail {}

class _MockSaveStore extends Mock implements SaveStore {}

class _MockSetActive extends Mock implements SetStoreActive {}

class _MockWatchRejected extends Mock implements WatchStoreCodeRejected {}

class _MockLoad extends Mock implements LoadStoreAssignments {}

class _MockSaveAssignments extends Mock implements SaveStoreAssignments {}

Store _store({bool active = true, double? lat = -8.05, double? lng = -34.9}) =>
    Store(
      id: 's1',
      name: 'Loja Centro',
      code: 'LJ-1',
      latitude: lat,
      longitude: lng,
      qrToken: 'qr',
      active: active,
      createdAt: DateTime(2026, 11, 28),
    );

void main() {
  setUpAll(() => registerFallbackValue(const StoreDraft(name: '')));

  group('utilitários do formulário', () {
    test('parseCoordinate aceita vírgula, ponto e vazio', () {
      expect(parseCoordinate(' -8,05 '), -8.05);
      expect(parseCoordinate('-34.9'), -34.9);
      expect(parseCoordinate(''), isNull);
      expect(parseCoordinate('abc')!.isNaN, isTrue);
      expect(formatCoordinate(-8.05), '-8,05');
      expect(formatCoordinate(null), '');
    });

    test('toda combinação de campo e erro tem mensagem', () {
      for (final field in StoreField.values) {
        for (final error in StoreFieldError.values) {
          expect(storeFieldErrorMessage(field, error), isNotEmpty);
        }
      }
    });

    test('firstValue devolve o primeiro valor e repassa erros', () async {
      expect(await firstValue(Stream.fromIterable([1, 2])), 1);
      await expectLater(
        firstValue(Stream<int>.error(StateError('x'))),
        throwsStateError,
      );
      await expectLater(
        firstValue(const Stream<int>.empty()),
        throwsStateError,
      );
    });
  });

  group('StoreFormController', () {
    late _MockWatchStore watch;
    late _MockSaveStore save;
    late _MockSetActive setActive;
    late _MockWatchRejected rejected;
    late StoreFormController controller;

    setUp(() {
      watch = _MockWatchStore();
      save = _MockSaveStore();
      setActive = _MockSetActive();
      rejected = _MockWatchRejected();
      when(() => rejected(any())).thenAnswer((_) => Stream.value(false));
      controller = StoreFormController(
        watch,
        save,
        setActive,
        sessionFor(UserRole.gestor),
        rejected,
      );
    });

    tearDown(() => controller.dispose());

    test('edição preenche os campos com a vírgula decimal', () async {
      when(() => watch('s1')).thenAnswer((_) => Stream.value(_store()));

      await controller.load('s1');

      expect(controller.status, StoreFormStatus.ready);
      expect(controller.isEditing, isTrue);
      expect(controller.name.text, 'Loja Centro');
      expect(controller.latitude.text, '-8,05');
      expect(controller.isDirty, isFalse);
      controller.name.text = 'Outra';
      expect(controller.isDirty, isTrue);
    });

    test(
      'código recusado pelo servidor abre o formulário apontando o campo',
      () async {
        when(() => watch('s1')).thenAnswer((_) => Stream.value(_store()));
        when(() => rejected('s1')).thenAnswer((_) => Stream.value(true));

        await controller.load('s1');

        expect(controller.status, StoreFormStatus.ready);
        expect(controller.errors, {
          StoreField.code: storeCodeRejectedByServer,
        });
        expect(controller.isDirty, isFalse);
      },
    );

    test('loja inexistente e erro ao carregar', () async {
      when(() => watch('nope')).thenAnswer((_) => Stream.value(null));
      await controller.load('nope');
      expect(controller.status, StoreFormStatus.notFound);

      when(() => watch('erro')).thenAnswer((_) => Stream.error(Exception()));
      await controller.load('erro');
      expect(controller.status, StoreFormStatus.error);
    });

    test('número inválido não chega ao caso de uso', () async {
      await controller.load(null);
      controller.name.text = 'Loja';
      controller.latitude.text = 'abc';
      controller.longitude.text = '1';

      expect(await controller.save(), isNull);
      expect(controller.errors[StoreField.latitude], storeInvalidNumber);
      verifyNever(
        () => save(
          any(),
          id: any(named: 'id'),
          actorId: any(named: 'actorId'),
        ),
      );
    });

    test('salva com as coordenadas convertidas e o usuário logado', () async {
      when(
        () => save(
          any(),
          id: any(named: 'id'),
          actorId: any(named: 'actorId'),
        ),
      ).thenAnswer((_) async => _store());
      await controller.load(null);
      controller.name.text = 'Loja Centro';
      controller.latitude.text = '-8,05';
      controller.longitude.text = '-34,9';

      expect((await controller.save())?.id, 's1');

      final draft =
          verify(() => save(captureAny(), id: null, actorId: 'user-1'))
                  .captured
                  .single
              as StoreDraft;
      expect(draft.latitude, -8.05);
      expect(draft.longitude, -34.9);
      expect(controller.isEditing, isTrue);
      expect(controller.isDirty, isFalse);
    });

    test('erro inesperado ao salvar mostra o aviso', () async {
      when(
        () => save(
          any(),
          id: any(named: 'id'),
          actorId: any(named: 'actorId'),
        ),
      ).thenThrow(StateError('disco'));
      await controller.load(null);
      controller.name.text = 'Loja';

      expect(await controller.save(), isNull);
      expect(controller.saveError, storeFormSaveError);
      expect(controller.isSaving, isFalse);
    });

    test('desativar atualiza a loja; falha mostra o aviso', () async {
      var active = true;
      when(() => watch('s1'))
          .thenAnswer((_) => Stream.value(_store(active: active)));
      when(
        () => setActive(
          's1',
          active: any(named: 'active'),
          actorId: any(named: 'actorId'),
        ),
      ).thenAnswer((_) async => active = false);
      await controller.load('s1');

      expect(await controller.setActive(false), isTrue);
      expect(controller.store?.active, isFalse);

      when(
        () => setActive(
          's1',
          active: any(named: 'active'),
          actorId: any(named: 'actorId'),
        ),
      ).thenThrow(StateError('x'));
      expect(await controller.setActive(true), isFalse);
      expect(controller.saveError, storeActiveError);
    });

    test('loja nova não pode ser desativada', () async {
      await controller.load(null);
      expect(await controller.setActive(false), isFalse);
    });
  });

  group('StoreAssignmentsController', () {
    late _MockWatchStore watch;
    late _MockLoad load;
    late _MockSaveAssignments save;
    late StoreAssignmentsController controller;

    const users = [
      AssignableUser(id: 't1', name: 'Ana', role: UserRole.tecnico),
      AssignableUser(id: 'l1', name: 'Bruno', role: UserRole.lojista),
    ];

    setUp(() {
      watch = _MockWatchStore();
      load = _MockLoad();
      save = _MockSaveAssignments();
      controller = StoreAssignmentsController(
        watch,
        load,
        save,
        sessionFor(UserRole.gestor),
      );
      when(() => watch('s1')).thenAnswer((_) => Stream.value(_store()));
    });

    tearDown(() => controller.dispose());

    test('carrega, separa por papel e grava a diferença', () async {
      when(() => load('s1')).thenAnswer(
        (_) async => const StoreAssignments(users: users, assignedIds: {'t1'}),
      );
      when(
        () => save(
          's1',
          previous: any(named: 'previous'),
          selected: any(named: 'selected'),
          actorId: any(named: 'actorId'),
          discardFailed: any(named: 'discardFailed'),
        ),
      ).thenAnswer((_) async => 2);

      await controller.load('s1');
      expect(controller.status, StoreAssignmentsStatus.ready);
      expect(controller.storeName, 'Loja Centro');
      expect(controller.usersWith(UserRole.tecnico).single.id, 't1');
      expect(controller.isSelected('t1'), isTrue);
      expect(controller.isDirty, isFalse);

      controller
        ..toggle('t1', false)
        ..toggle('l1', true);
      expect(controller.isDirty, isTrue);

      expect(await controller.save(), 2);
      verify(
        () => save(
          's1',
          previous: {'t1'},
          selected: {'l1'},
          actorId: 'user-1',
          discardFailed: false,
        ),
      ).called(1);
      expect(controller.isDirty, isFalse);
      expect(controller.discardedFailed, isFalse);
    });

    test(
      'alteração que não subiu aparece e salvar de novo a descarta',
      () async {
        when(() => load('s1')).thenAnswer(
          (_) async => const StoreAssignments(
            users: users,
            assignedIds: {'t1'},
            failedIds: {'t1'},
          ),
        );
        when(
          () => save(
            's1',
            previous: any(named: 'previous'),
            selected: any(named: 'selected'),
            actorId: any(named: 'actorId'),
            discardFailed: any(named: 'discardFailed'),
          ),
        ).thenAnswer((_) async => 0);

        await controller.load('s1');
        expect(controller.hasFailed('t1'), isTrue);
        expect(controller.hasFailed('l1'), isFalse);
        expect(controller.failedNames, ['Ana']);

        // Sem mexer na lista: salvar só descarta o que falhou.
        expect(await controller.save(), 0);
        verify(
          () => save(
            's1',
            previous: {'t1'},
            selected: {'t1'},
            actorId: 'user-1',
            discardFailed: true,
          ),
        ).called(1);
        expect(controller.discardedFailed, isTrue);
        expect(controller.failedNames, isEmpty);
      },
    );

    test('sem internet, erro do servidor e loja inexistente', () async {
      when(() => load('s1')).thenThrow(
        const StoreAssignmentsException(StoreAssignmentsFailure.offline),
      );
      await controller.load('s1');
      expect(controller.status, StoreAssignmentsStatus.offline);

      when(() => load('s1')).thenThrow(
        const StoreAssignmentsException(StoreAssignmentsFailure.server),
      );
      await controller.retry();
      expect(controller.status, StoreAssignmentsStatus.error);

      when(() => watch('s2')).thenAnswer((_) => Stream.value(null));
      await controller.load('s2');
      expect(controller.status, StoreAssignmentsStatus.notFound);
    });

    test('falha ao salvar fica marcada e a seleção não se perde', () async {
      when(() => load('s1')).thenAnswer(
        (_) async => const StoreAssignments(users: users, assignedIds: {}),
      );
      when(
        () => save(
          any(),
          previous: any(named: 'previous'),
          selected: any(named: 'selected'),
          actorId: any(named: 'actorId'),
          discardFailed: any(named: 'discardFailed'),
        ),
      ).thenThrow(StateError('x'));
      await controller.load('s1');
      controller.toggle('t1', true);

      expect(await controller.save(), isNull);
      expect(controller.saveFailed, isTrue);
      expect(controller.isSelected('t1'), isTrue);
      expect(controller.isDirty, isTrue);
    });
  });
}
