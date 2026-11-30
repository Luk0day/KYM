import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kym/modules/qr_codes/domain/entities/store_qr_sheet.dart';
import 'package:kym/modules/qr_codes/domain/usecases/watch_qr_stores.dart';
import 'package:kym/modules/qr_codes/domain/usecases/watch_store_qr_sheet.dart';
import 'package:kym/modules/qr_codes/presenter/controllers/qr_stores_controller.dart';
import 'package:kym/modules/qr_codes/presenter/controllers/store_qr_codes_controller.dart';
import 'package:kym/modules/stores/domain/entities/store.dart';
import 'package:mocktail/mocktail.dart';

import 'qr_codes_fixtures.dart';

class _MockWatchStores extends Mock implements WatchQrStores {}

class _MockWatchSheet extends Mock implements WatchStoreQrSheet {}

void main() {
  group('QrStoresController', () {
    late _MockWatchStores watch;
    late StreamController<List<Store>> stream;
    late QrStoresController controller;

    setUp(() {
      watch = _MockWatchStores();
      stream = StreamController<List<Store>>.broadcast();
      when(() => watch()).thenAnswer((_) => stream.stream);
      controller = QrStoresController(watch, const FilterQrStores());
    });

    tearDown(() {
      controller.dispose();
      stream.close();
    });

    test('começa carregando e fica pronto com as lojas', () async {
      expect(controller.status, QrStoresStatus.loading);

      controller.load();
      stream.add([store(), store(id: 's2', name: 'Loja Shopping')]);
      await pumpEventQueue();

      expect(controller.status, QrStoresStatus.ready);
      expect(controller.total, 2);
      expect(controller.stores, hasLength(2));
    });

    test('load duas vezes assina uma vez só', () {
      controller
        ..load()
        ..load();

      verify(() => watch()).called(1);
    });

    test('a busca filtra sem mudar o total', () async {
      controller.load();
      stream.add([store(), store(id: 's2', name: 'Loja Shopping')]);
      await pumpEventQueue();

      controller.setQuery('shopping');

      expect(controller.stores.map((s) => s.id), ['s2']);
      expect(controller.total, 2);
      expect(controller.query, 'shopping');
    });

    test('mesma busca não notifica de novo', () {
      var notified = 0;
      controller.addListener(() => notified++);

      controller
        ..setQuery('a')
        ..setQuery('a');

      expect(notified, 1);
    });

    test('erro e tentar de novo', () async {
      controller.load();
      stream.addError(StateError('banco'));
      await pumpEventQueue();
      expect(controller.status, QrStoresStatus.error);

      controller.retry();
      expect(controller.status, QrStoresStatus.loading);
      stream.add([store()]);
      await pumpEventQueue();

      expect(controller.status, QrStoresStatus.ready);
    });

    test('dispose antes de emitir não notifica', () async {
      final local = QrStoresController(watch, const FilterQrStores())..load();
      var notified = 0;
      local.addListener(() => notified++);
      local.dispose();

      stream.add([store()]);
      await pumpEventQueue();

      expect(notified, 0);
    });
  });

  group('StoreQrCodesController', () {
    late _MockWatchSheet watch;
    late StreamController<StoreQrSheet?> stream;
    late StoreQrCodesController controller;

    setUp(() {
      watch = _MockWatchSheet();
      stream = StreamController<StoreQrSheet?>.broadcast();
      when(() => watch(any())).thenAnswer((_) => stream.stream);
      controller = StoreQrCodesController(watch);
    });

    tearDown(() {
      controller.dispose();
      stream.close();
    });

    test('pronto com a folha da loja', () async {
      controller.load('s1');
      stream.add(sheet(equipmentCount: 2));
      await pumpEventQueue();

      expect(controller.status, StoreQrCodesStatus.ready);
      expect(controller.sheet!.equipment, hasLength(2));
      verify(() => watch('s1')).called(1);
    });

    test('mesma loja não assina de novo', () {
      controller
        ..load('s1')
        ..load('s1');

      verify(() => watch('s1')).called(1);
    });

    test('loja inexistente vira notFound', () async {
      controller.load('s1');
      stream.add(null);
      await pumpEventQueue();

      expect(controller.status, StoreQrCodesStatus.notFound);
    });

    test('erro e tentar de novo', () async {
      controller.load('s1');
      stream.addError(StateError('banco'));
      await pumpEventQueue();
      expect(controller.status, StoreQrCodesStatus.error);

      controller.retry();
      stream.add(sheet());
      await pumpEventQueue();

      expect(controller.status, StoreQrCodesStatus.ready);
    });

    test('retry sem loja não faz nada', () {
      var notified = 0;
      controller.addListener(() => notified++);

      controller.retry();

      expect(notified, 0);
      verifyNever(() => watch(any()));
    });
  });
}
