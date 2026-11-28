import 'package:flutter_test/flutter_test.dart';
import 'package:kym/modules/qr_codes/domain/entities/qr_label.dart';
import 'package:kym/modules/qr_codes/domain/entities/store_qr_sheet.dart';
import 'package:kym/modules/qr_codes/domain/usecases/watch_qr_stores.dart';
import 'package:kym/modules/qr_codes/domain/usecases/watch_store_qr_sheet.dart';
import 'package:kym/shared/domain/qr_payload.dart';

import '../../support/equipment_fakes.dart';
import 'qr_codes_fixtures.dart';

void main() {
  group('QrLabel', () {
    test('loja: conteúdo pelo QrPayload, com nome e código', () {
      final label = QrLabel.store(store());

      expect(label.type, QrTargetType.store);
      expect(label.name, 'Loja Centro');
      expect(label.code, 'LJ-001');
      expect(label.content, 'kym:1:S:00000000-0000-4000-8000-0000000001a1');
    });

    test('equipamento: usa o número de série como código', () {
      final label = QrLabel.equipment(equipment());

      expect(label.type, QrTargetType.equipment);
      expect(label.code, 'SN-123');
      expect(label.content, 'kym:1:E:00000000-0000-4000-8000-0000000001e1');
    });

    test('o conteúdo é lido de volta pelo parser da B31', () {
      for (final label in [
        QrLabel.store(store()),
        QrLabel.equipment(equipment()),
      ]) {
        final parsed = QrPayload.parse(label.content);
        expect(parsed, isA<QrValid>(), reason: label.content);
        expect((parsed as QrValid).payload.type, label.type);
      }
    });

    test('token em maiúsculas é gravado em minúsculas', () {
      final label = QrLabel.store(
        store(token: '00000000-0000-4000-8000-0000000001A1'),
      );

      expect(label.content, endsWith('0000000001a1'));
    });

    test('token que não é uuid é recusado (não gera QR inválido)', () {
      expect(() => QrLabel.store(store(token: 'abc')), throwsArgumentError);
    });
  });

  group('FilterQrStores', () {
    const filter = FilterQrStores();
    final stores = [
      store(id: 'a', name: 'Loja Centro', code: 'LJ-001', city: 'Recife'),
      store(id: 'b', name: 'Pão de Açúcar', code: 'LJ-002', city: 'Olinda'),
      store(id: 'c', name: 'Loja Shopping', code: null, city: null),
    ];

    List<String> ids(String q) => [for (final s in filter(stores, q)) s.id];

    test('busca vazia devolve todas, na ordem', () {
      expect(ids(''), ['a', 'b', 'c']);
      expect(ids('   '), ['a', 'b', 'c']);
    });

    test('busca por nome sem acento e sem diferenciar maiúsculas', () {
      expect(ids('ACUCAR'), ['b']);
    });

    test('busca por código e por cidade', () {
      expect(ids('lj-001'), ['a']);
      expect(ids('olinda'), ['b']);
    });

    test('nada encontrado', () {
      expect(ids('zzz'), isEmpty);
    });
  });

  test('WatchQrStores lista todas as lojas, inclusive desativadas', () async {
    final repo = FakeStoreRepository([store(), store(id: 's2', active: false)]);

    final stores = await WatchQrStores(repo)().first;

    expect(stores.map((s) => s.id), ['s1', 's2']);
  });

  group('WatchStoreQrSheet', () {
    test('QR da loja e dos equipamentos dela', () async {
      final useCase = WatchStoreQrSheet(
        FakeStoreRepository([store()]),
        FakeEquipmentRepository([
          equipment(),
          equipment(
            id: 'e2',
            name: 'Nobreak',
            token: '00000000-0000-4000-8000-0000000001e2',
          ),
          equipment(
            id: 'e9',
            storeId: 'outra',
            token: '00000000-0000-4000-8000-0000000001e9',
          ),
        ]),
      );

      final sheet = (await useCase('s1').first)!;

      expect(sheet.storeId, 's1');
      expect(sheet.store.name, 'Loja Centro');
      expect(sheet.storeActive, isTrue);
      expect(sheet.equipment.map((e) => e.name), ['Freezer 03', 'Nobreak']);
    });

    test('loja inexistente emite null', () async {
      final useCase = WatchStoreQrSheet(
        FakeStoreRepository(),
        FakeEquipmentRepository(),
      );

      expect(await useCase('nada').first, isNull);
    });

    test('reemite quando os equipamentos mudam', () async {
      final equipmentRepo = FakeEquipmentRepository([equipment()]);
      final useCase = WatchStoreQrSheet(
        FakeStoreRepository([store()]),
        equipmentRepo,
      );
      final sheets = <StoreQrSheet?>[];
      final sub = useCase('s1').listen(sheets.add);
      await pumpEventQueue();

      equipmentRepo.emit(const []);
      await pumpEventQueue();

      expect(sheets.map((s) => s!.equipment.length), [1, 0]);
      await sub.cancel();
    });

    test('erro do banco passa adiante', () async {
      final equipmentRepo = FakeEquipmentRepository()..error = StateError('x');
      final useCase = WatchStoreQrSheet(
        FakeStoreRepository([store()]),
        equipmentRepo,
      );

      await expectLater(useCase('s1'), emitsError(isStateError));
    });
  });
}
