import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/modules/sync/external/connectivity_plus_monitor.dart';
import 'package:mocktail/mocktail.dart';

class MockConnectivity extends Mock implements Connectivity {}

void main() {
  late MockConnectivity connectivity;
  late StreamController<List<ConnectivityResult>> changes;

  setUp(() {
    connectivity = MockConnectivity();
    changes = StreamController<List<ConnectivityResult>>.broadcast();
    when(() => connectivity.onConnectivityChanged)
        .thenAnswer((_) => changes.stream);
  });

  tearDown(() => changes.close());

  Future<List<bool>> collect(void Function() act) async {
    final values = <bool>[];
    final sub =
        ConnectivityPlusMonitor(connectivity).watchOnline().listen(values.add);
    await pumpEventQueue();
    act();
    await pumpEventQueue();
    await sub.cancel();
    return values;
  }

  test('qualquer conexão conta como online', () {
    expect(ConnectivityPlusMonitor.isOnline([ConnectivityResult.wifi]), isTrue);
    expect(
      ConnectivityPlusMonitor.isOnline(
        [ConnectivityResult.none, ConnectivityResult.mobile],
      ),
      isTrue,
    );
    expect(ConnectivityPlusMonitor.isOnline([ConnectivityResult.none]), isFalse);
    expect(ConnectivityPlusMonitor.isOnline([]), isFalse);
  });

  test('emite o estado atual e as mudanças, sem repetir', () async {
    when(() => connectivity.checkConnectivity())
        .thenAnswer((_) async => [ConnectivityResult.wifi]);

    final values = await collect(() {
      changes
        ..add([ConnectivityResult.mobile])
        ..add([ConnectivityResult.none])
        ..add([ConnectivityResult.none])
        ..add([ConnectivityResult.wifi]);
    });

    expect(values, [true, false, true]);
  });

  test('mudança que chega antes da consulta vale mais que ela', () async {
    final check = Completer<List<ConnectivityResult>>();
    when(() => connectivity.checkConnectivity())
        .thenAnswer((_) => check.future);

    final values = await collect(() {
      changes.add([ConnectivityResult.none]);
      check.complete([ConnectivityResult.wifi]);
    });

    expect(values, [false]);
  });

  test('plugin com erro: supõe online em vez de quebrar', () async {
    when(() => connectivity.checkConnectivity())
        .thenAnswer((_) => Future.error(Exception('sem plugin')));

    final values = await collect(() {
      changes.addError(Exception('canal fechado'));
    });

    expect(values, [true]);
  });
}
