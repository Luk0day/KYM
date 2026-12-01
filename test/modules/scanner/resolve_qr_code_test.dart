import 'package:flutter_test/flutter_test.dart';
import 'package:kym/modules/auth/domain/entities/user_role.dart';
import 'package:kym/modules/equipment/domain/entities/equipment.dart';
import 'package:kym/modules/equipment/domain/entities/equipment_status.dart';
import 'package:kym/modules/equipment/domain/repositories/equipment_repository.dart';
import 'package:kym/modules/scanner/domain/entities/qr_resolution.dart';
import 'package:kym/modules/scanner/domain/usecases/resolve_qr_code.dart';
import 'package:kym/modules/stores/domain/entities/store.dart';
import 'package:kym/modules/stores/domain/repositories/store_repository.dart';
import 'package:kym/modules/stores/domain/services/store_sync_trigger.dart';
import 'package:kym/shared/domain/qr_payload.dart';
import 'package:mocktail/mocktail.dart';

class _MockStores extends Mock implements StoreRepository {}

class _MockEquipment extends Mock implements EquipmentRepository {}

class _MockSync extends Mock implements StoreSyncTrigger {}

const _storeToken = '11111111-1111-4111-8111-111111111111';
const _equipmentToken = '22222222-2222-4222-8222-222222222222';

final _created = DateTime(2026);

Store _store({bool active = true}) => Store(
  id: 'store-1',
  name: 'Loja Centro',
  qrToken: _storeToken,
  active: active,
  createdAt: _created,
);

final _equipment = Equipment(
  id: 'equipment-1',
  storeId: 'store-1',
  name: 'Câmara Fria',
  qrToken: _equipmentToken,
  status: EquipmentStatus.operando,
  createdAt: _created,
);

String _qr(QrTargetType type, String token) =>
    QrPayload(type: type, token: token).encode();

final _storeQr = _qr(QrTargetType.store, _storeToken);
final _equipmentQr = _qr(QrTargetType.equipment, _equipmentToken);

void main() {
  late _MockStores stores;
  late _MockEquipment equipment;
  late _MockSync sync;
  late ResolveQrCode resolve;

  setUp(() {
    stores = _MockStores();
    equipment = _MockEquipment();
    sync = _MockSync();
    when(() => stores.findByQrToken(any())).thenAnswer((_) async => null);
    when(() => stores.findById(any())).thenAnswer((_) async => null);
    when(() => stores.findById('store-1')).thenAnswer((_) async => _store());
    when(() => equipment.findByQrToken(any())).thenAnswer((_) async => null);
    when(() => sync.sync()).thenAnswer((_) async => true);
    resolve = ResolveQrCode(stores, equipment, sync);
  });

  group('equipamento', () {
    setUp(() {
      when(() => equipment.findByQrToken(_equipmentToken))
          .thenAnswer((_) async => _equipment);
    });

    for (final role in [UserRole.tecnico, UserRole.lojista]) {
      test('${role.name} abre os detalhes do equipamento', () async {
        expect(
          await resolve(_equipmentQr, role),
          const QrResolved(EquipmentDetailDestination('equipment-1')),
        );
        verifyNever(() => sync.sync());
      });
    }

    for (final role in [UserRole.tecnico, UserRole.lojista]) {
      test('${role.name} não entra no equipamento de loja inativa', () async {
        when(() => stores.findById('store-1'))
            .thenAnswer((_) async => _store(active: false));

        expect(
          await resolve(_equipmentQr, role),
          const QrRejected(QrRejection.inactiveStore),
        );
        verifyNever(() => sync.sync());
      });
    }

    test('gestor enxerga o equipamento de loja inativa', () async {
      when(() => stores.findById('store-1'))
          .thenAnswer((_) async => _store(active: false));

      expect(
        await resolve(_equipmentQr, UserRole.gestor),
        const QrResolved(EquipmentDetailDestination('equipment-1')),
      );
    });

    test('loja do equipamento fora do banco local pede sincronização', () async {
      when(() => stores.findById('store-1')).thenAnswer((_) async => null);
      when(() => sync.sync())
          .thenThrow(const SyncFailure(SyncFailureType.offline));

      expect(
        await resolve(_equipmentQr, UserRole.tecnico),
        const QrRejected(QrRejection.notSynced),
      );
    });

    test('busca pelo token mesmo com maiúsculas e espaços no QR', () async {
      final raw = '  ${_equipmentQr.toUpperCase()}\n';

      expect(
        await resolve(raw, UserRole.tecnico),
        const QrResolved(EquipmentDetailDestination('equipment-1')),
      );
    });
  });

  group('loja', () {
    test('técnico vai para o check-in ou check-out', () async {
      when(() => stores.findByQrToken(_storeToken))
          .thenAnswer((_) async => _store());

      expect(
        await resolve(_storeQr, UserRole.tecnico),
        const QrResolved(StoreVisitDestination('store-1')),
      );
    });

    for (final role in [UserRole.lojista, UserRole.gestor]) {
      test('${role.name} não lê o QR da loja', () async {
        when(() => stores.findByQrToken(_storeToken))
            .thenAnswer((_) async => _store());

        expect(
          await resolve(_storeQr, role),
          const QrRejected(QrRejection.storeQrNotAllowed),
        );
        // Recusa antes de consultar: não revela se a loja existe.
        verifyNever(() => stores.findByQrToken(any()));
        verifyNever(() => sync.sync());
      });
    }

    test('loja inativa avisa, sem pedir sincronização', () async {
      when(() => stores.findByQrToken(_storeToken))
          .thenAnswer((_) async => _store(active: false));
      when(() => sync.sync())
          .thenThrow(const SyncFailure(SyncFailureType.offline));

      expect(
        await resolve(_storeQr, UserRole.tecnico),
        const QrRejected(QrRejection.inactiveStore),
      );
      verifyNever(() => sync.sync());
    });

    test('QR de loja não procura entre os equipamentos', () async {
      await resolve(_storeQr, UserRole.tecnico);

      verifyNever(() => equipment.findByQrToken(any()));
    });
  });

  group('QR inválido', () {
    final cases = {
      'URL': 'https://exemplo.com/produto/1',
      'texto qualquer': 'bom dia',
    };
    for (final entry in cases.entries) {
      for (final role in [UserRole.tecnico, UserRole.lojista]) {
        test('${entry.key} é de outro sistema (${role.name})', () async {
          expect(
            await resolve(entry.value, role),
            const QrRejected(QrRejection.foreign),
          );
        });
      }
    }

    test('QR do KYM quebrado é recusado como inválido', () async {
      expect(
        await resolve('kym:1:E:nao-e-uuid', UserRole.tecnico),
        const QrRejected(QrRejection.malformed),
      );
    });

    test('versão futura pede para atualizar o app', () async {
      expect(
        await resolve('kym:2:E:$_equipmentToken', UserRole.lojista),
        const QrRejected(QrRejection.unsupportedVersion),
      );
    });

    test('QR inválido não consulta o banco nem sincroniza', () async {
      await resolve('https://exemplo.com', UserRole.tecnico);

      verifyNever(() => stores.findByQrToken(any()));
      verifyNever(() => equipment.findByQrToken(any()));
      verifyNever(() => sync.sync());
    });
  });

  group('válido, mas não encontrado', () {
    for (final role in [UserRole.tecnico, UserRole.lojista]) {
      test(
        '${role.name}: sincroniza uma vez e avisa se continuar sem achar',
        () async {
          expect(
            await resolve(_equipmentQr, role),
            const QrRejected(QrRejection.notFound),
          );
          verify(() => sync.sync()).called(1);
          verify(() => equipment.findByQrToken(_equipmentToken)).called(2);
        },
      );
    }

    test('acha depois de sincronizar', () async {
      var synced = false;
      when(() => sync.sync()).thenAnswer((_) async => synced = true);
      when(() => equipment.findByQrToken(_equipmentToken))
          .thenAnswer((_) async => synced ? _equipment : null);

      expect(
        await resolve(_equipmentQr, UserRole.lojista),
        const QrResolved(EquipmentDetailDestination('equipment-1')),
      );
    });

    test('sem internet sugere sincronizar', () async {
      when(() => sync.sync())
          .thenThrow(const SyncFailure(SyncFailureType.offline));

      expect(
        await resolve(_storeQr, UserRole.tecnico),
        const QrRejected(QrRejection.notSynced),
      );
      verify(() => stores.findByQrToken(_storeToken)).called(1);
    });

    test('erro do servidor ao sincronizar também sugere sincronizar', () async {
      when(() => sync.sync())
          .thenThrow(const SyncFailure(SyncFailureType.server));

      expect(
        await resolve(_equipmentQr, UserRole.lojista),
        const QrRejected(QrRejection.notSynced),
      );
    });

    test('sem sincronização real sugere sincronizar', () async {
      when(() => sync.sync()).thenAnswer((_) async => false);

      expect(
        await resolve(_equipmentQr, UserRole.tecnico),
        const QrRejected(QrRejection.notSynced),
      );
      verify(() => equipment.findByQrToken(_equipmentToken)).called(1);
    });
  });

  test('erro do banco local é repassado', () async {
    when(() => equipment.findByQrToken(any()))
        .thenThrow(StateError('banco fechado'));

    await expectLater(
      resolve(_equipmentQr, UserRole.tecnico),
      throwsStateError,
    );
  });
}
