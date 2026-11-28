import 'package:flutter_test/flutter_test.dart';
import 'package:kym/modules/stores/domain/entities/store.dart';
import 'package:kym/modules/stores/domain/entities/store_draft.dart';
import 'package:kym/modules/stores/domain/errors/store_validation_exception.dart';
import 'package:kym/modules/stores/domain/repositories/store_write_repository.dart';
import 'package:kym/modules/stores/domain/rules/store_rules.dart';
import 'package:kym/modules/stores/domain/usecases/save_store.dart';
import 'package:kym/modules/stores/domain/usecases/set_store_active.dart';
import 'package:mocktail/mocktail.dart';

class _MockStoreWriteRepository extends Mock implements StoreWriteRepository {}

final _saved = Store(
  id: 's1',
  name: 'Loja Centro',
  qrToken: 'qr',
  active: true,
  createdAt: DateTime(2026, 11, 28),
);

void main() {
  setUpAll(() => registerFallbackValue(const StoreDraft(name: '')));

  group('StoreDraft.normalized', () {
    test('tira espaços e transforma texto vazio em nulo', () {
      final d = const StoreDraft(
        name: '  Loja  ',
        code: ' ',
        address: ' Rua A ',
        city: '',
        latitude: 1,
      ).normalized();

      expect(d.name, 'Loja');
      expect(d.code, isNull);
      expect(d.address, 'Rua A');
      expect(d.city, isNull);
      expect(d.latitude, 1);
      expect(d.longitude, isNull);
    });
  });

  group('StoreRules', () {
    test('formulário válido não tem erros', () {
      expect(
        StoreRules.validate(
          const StoreDraft(name: 'Loja', latitude: -8.06, longitude: -34.87),
        ),
        isEmpty,
      );
      expect(StoreRules.validate(const StoreDraft(name: 'Loja')), isEmpty);
    });

    test('nome é obrigatório (só espaços também conta como vazio)', () {
      expect(StoreRules.validate(const StoreDraft(name: '   ')), {
        StoreField.name: StoreFieldError.required,
      });
    });

    test('latitude entre -90 e 90, longitude entre -180 e 180', () {
      expect(
        StoreRules.validate(
          const StoreDraft(name: 'L', latitude: 90, longitude: -180),
        ),
        isEmpty,
      );
      expect(
        StoreRules.validate(
          const StoreDraft(name: 'L', latitude: 90.1, longitude: 180.5),
        ),
        {
          StoreField.latitude: StoreFieldError.outOfRange,
          StoreField.longitude: StoreFieldError.outOfRange,
        },
      );
      expect(
        StoreRules.validate(
          const StoreDraft(name: 'L', latitude: double.nan, longitude: 0),
        ),
        {StoreField.latitude: StoreFieldError.outOfRange},
      );
    });

    test('uma coordenada sem a outra é incompleta', () {
      expect(StoreRules.validate(const StoreDraft(name: 'L', latitude: 1)), {
        StoreField.longitude: StoreFieldError.incomplete,
      });
      expect(StoreRules.validate(const StoreDraft(name: 'L', longitude: 1)), {
        StoreField.latitude: StoreFieldError.incomplete,
      });
    });
  });

  group('SaveStore', () {
    late _MockStoreWriteRepository repository;
    late SaveStore save;

    setUp(() {
      repository = _MockStoreWriteRepository();
      save = SaveStore(repository);
      when(
        () => repository.isCodeTaken(any(), exceptId: any(named: 'exceptId')),
      ).thenAnswer((_) async => false);
    });

    test('sem id cria a loja com os dados normalizados', () async {
      when(() => repository.create(any(), actorId: any(named: 'actorId')))
          .thenAnswer((_) async => _saved);

      final store = await save(
        const StoreDraft(name: ' Loja Centro ', code: ' LJ-9 '),
        actorId: 'gestor',
      );

      expect(store, same(_saved));
      final draft =
          verify(() => repository.create(captureAny(), actorId: 'gestor'))
                  .captured
                  .single
              as StoreDraft;
      expect(draft.name, 'Loja Centro');
      expect(draft.code, 'LJ-9');
      verify(() => repository.isCodeTaken('LJ-9')).called(1);
    });

    test(
      'com id edita e ignora a própria loja na checagem do código',
      () async {
        when(
          () => repository.update(any(), any(), actorId: any(named: 'actorId')),
        ).thenAnswer((_) async => _saved);

        await save(
          const StoreDraft(name: 'Loja', code: 'LJ-1'),
          id: 's1',
          actorId: 'gestor',
        );

        verify(() => repository.isCodeTaken('LJ-1', exceptId: 's1')).called(1);
        verify(() => repository.update('s1', any(), actorId: 'gestor'))
            .called(1);
        verifyNever(
          () => repository.create(any(), actorId: any(named: 'actorId')),
        );
      },
    );

    test('sem código não consulta o banco', () async {
      when(() => repository.create(any(), actorId: any(named: 'actorId')))
          .thenAnswer((_) async => _saved);

      await save(const StoreDraft(name: 'Loja'), actorId: 'g');

      verifyNever(
        () => repository.isCodeTaken(any(), exceptId: any(named: 'exceptId')),
      );
    });

    test('código repetido e nome vazio voltam juntos, sem gravar', () async {
      when(
        () => repository.isCodeTaken('LJ-1', exceptId: any(named: 'exceptId')),
      ).thenAnswer((_) async => true);

      await expectLater(
        save(
          const StoreDraft(name: '', code: 'LJ-1'),
          actorId: 'g',
        ),
        throwsA(
          isA<StoreValidationException>().having((e) => e.errors, 'errors', {
            StoreField.name: StoreFieldError.required,
            StoreField.code: StoreFieldError.duplicated,
          }),
        ),
      );
      verifyNever(
        () => repository.create(any(), actorId: any(named: 'actorId')),
      );
    });

    test('erro do banco local chega a quem chamou', () async {
      when(() => repository.create(any(), actorId: any(named: 'actorId')))
          .thenThrow(StateError('disco cheio'));

      await expectLater(
        save(const StoreDraft(name: 'Loja'), actorId: 'g'),
        throwsStateError,
      );
    });
  });

  test('SetStoreActive repassa ao repositório', () async {
    final repository = _MockStoreWriteRepository();
    when(
      () => repository.setActive(any(), any(), actorId: any(named: 'actorId')),
    ).thenAnswer((_) async {});

    await SetStoreActive(repository)('s1', active: false, actorId: 'g');

    verify(() => repository.setActive('s1', false, actorId: 'g')).called(1);
  });
}
