import 'package:flutter_test/flutter_test.dart';
import 'package:kym/modules/auth/domain/entities/user_role.dart';
import 'package:kym/modules/visits/domain/entities/visit_action.dart';
import 'package:kym/modules/visits/domain/usecases/visit_usecases.dart';

import '../../support/equipment_fakes.dart';
import 'visit_fakes.dart';

Matcher _failure(VisitFailureType type) =>
    throwsA(isA<VisitFailure>().having((f) => f.type, 'type', type));

void main() {
  late FakeVisitRepository visits;
  late FixedVisitClock clock;
  late FakeStoreRepository stores;
  late ResolveStoreVisit resolve;
  late CheckIn checkIn;
  late CheckOut checkOut;

  final t0 = DateTime(2026, 11, 28, 14, 2);

  setUp(() {
    visits = FakeVisitRepository();
    clock = FixedVisitClock(t0);
    stores = FakeStoreRepository([
      visitStore('1', 'Loja Centro'),
      visitStore('2', 'Loja Shopping'),
    ]);
    resolve = ResolveStoreVisit(stores, visits);
    checkIn = CheckIn(visits, clock);
    checkOut = CheckOut(visits, clock);
  });

  tearDown(() => visits.close());

  Future<void> openAt(String storeId) => checkIn(
    storeId: storeId,
    technicianId: 'tec',
    role: UserRole.tecnico,
  );

  group('ResolveStoreVisit', () {
    Future<VisitAction> call(String storeId, {UserRole role = UserRole.tecnico}) =>
        resolve(storeId: storeId, technicianId: 'tec', role: role);

    test('sem visita aberta: check-in', () async {
      final action = await call('1');

      expect(action, isA<VisitCheckIn>());
      expect(action.store.name, 'Loja Centro');
    });

    test('visita aberta nesta loja: check-out', () async {
      await openAt('1');

      final action = await call('1');

      expect(action, isA<VisitCheckOut>());
      expect((action as VisitCheckOut).visit.checkedInAt, t0);
    });

    test('visita aberta em outra loja: troca, com o nome da anterior', () async {
      await openAt('2');

      final action = await call('1');

      expect(
        action,
        isA<VisitSwitchStore>()
            .having((a) => a.openStoreName, 'openStoreName', 'Loja Shopping')
            .having((a) => a.openVisit.storeId, 'openVisit', '2'),
      );
    });

    test('loja da visita aberta fora do banco local: nome nulo', () async {
      await checkIn(storeId: '9', technicianId: 'tec', role: UserRole.tecnico);

      final action = await call('1') as VisitSwitchStore;

      expect(action.openStoreName, isNull);
    });

    test('loja inexistente', () async {
      expect(call('nada'), _failure(VisitFailureType.storeNotFound));
    });

    test('lojista e gestor não fazem check-in', () async {
      for (final role in [UserRole.lojista, UserRole.gestor]) {
        expect(
          call('1', role: role),
          _failure(VisitFailureType.notAllowed),
          reason: '$role',
        );
      }
    });
  });

  group('CheckIn', () {
    test('grava data, hora e usuário', () async {
      final visit = await checkIn(
        storeId: '1',
        technicianId: 'tec',
        role: UserRole.tecnico,
      );

      expect(visit.storeId, '1');
      expect(visit.technicianId, 'tec');
      expect(visit.checkedInAt, t0);
      expect(visit.isOpen, isTrue);
    });

    test('mesma loja de novo não duplica a visita', () async {
      final first = await checkIn(
        storeId: '1',
        technicianId: 'tec',
        role: UserRole.tecnico,
      );
      clock.value = t0.add(const Duration(minutes: 5));

      final second = await checkIn(
        storeId: '1',
        technicianId: 'tec',
        role: UserRole.tecnico,
      );

      expect(second, first);
      expect(visits.visits, hasLength(1));
    });

    test('visita aberta em outra loja é encerrada com o horário atual', () async {
      await openAt('2');
      final now = t0.add(const Duration(hours: 1));
      clock.value = now;

      final visit = await checkIn(
        storeId: '1',
        technicianId: 'tec',
        role: UserRole.tecnico,
      );

      final previous = visits.visits.first;
      expect(previous.storeId, '2');
      expect(previous.checkedOutAt, now);
      expect(visit.storeId, '1');
      expect(visit.checkedInAt, now);
      expect(visits.visits.where((v) => v.isOpen), hasLength(1));
    });

    test('visitas de outro técnico não interferem', () async {
      await checkIn(storeId: '2', technicianId: 'outro', role: UserRole.tecnico);

      await openAt('1');

      expect(visits.visits.where((v) => v.isOpen), hasLength(2));
    });

    test('lojista não faz check-in', () async {
      expect(
        checkIn(storeId: '1', technicianId: 'loj', role: UserRole.lojista),
        _failure(VisitFailureType.notAllowed),
      );
    });

    test('falha ao gravar é repassada', () async {
      visits.writeError = StateError('disco cheio');

      expect(openAt('1'), throwsStateError);
    });
  });

  group('CheckOut', () {
    test('fecha a visita certa', () async {
      await checkIn(storeId: '2', technicianId: 'outro', role: UserRole.tecnico);
      await openAt('1');
      final later = t0.add(const Duration(hours: 2));
      clock.value = later;

      final closed = await checkOut(
        storeId: '1',
        technicianId: 'tec',
        role: UserRole.tecnico,
      );

      expect(closed.storeId, '1');
      expect(closed.technicianId, 'tec');
      expect(closed.checkedOutAt, later);
      expect(
        visits.visits.firstWhere((v) => v.technicianId == 'outro').isOpen,
        isTrue,
      );
    });

    test('sem visita aberta nesta loja', () async {
      expect(
        checkOut(storeId: '1', technicianId: 'tec', role: UserRole.tecnico),
        _failure(VisitFailureType.noOpenVisit),
      );

      await openAt('2');
      expect(
        checkOut(storeId: '1', technicianId: 'tec', role: UserRole.tecnico),
        _failure(VisitFailureType.noOpenVisit),
      );
    });

    test('lojista não faz check-out', () async {
      expect(
        checkOut(storeId: '1', technicianId: 'loj', role: UserRole.lojista),
        _failure(VisitFailureType.notAllowed),
      );
    });
  });

  test('WatchCurrentVisit acompanha a visita aberta', () async {
    final watch = WatchCurrentVisit(visits);
    final emitted = <String?>[];
    final sub = watch('tec').listen((v) => emitted.add(v?.storeId));
    await pumpEventQueue();

    await openAt('1');
    await pumpEventQueue();
    await checkOut(storeId: '1', technicianId: 'tec', role: UserRole.tecnico);
    await pumpEventQueue();

    expect(emitted, [null, '1', null]);
    await sub.cancel();
  });

  test('VisitFailure descreve o tipo', () {
    expect(
      const VisitFailure(VisitFailureType.noOpenVisit).toString(),
      'VisitFailure: noOpenVisit',
    );
  });
}
