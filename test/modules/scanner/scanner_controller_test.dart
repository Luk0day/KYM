import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kym/modules/auth/domain/entities/user_role.dart';
import 'package:kym/modules/scanner/domain/entities/qr_resolution.dart';
import 'package:kym/modules/scanner/domain/services/app_settings_service.dart';
import 'package:kym/modules/scanner/domain/services/scan_feedback.dart';
import 'package:kym/modules/scanner/domain/usecases/open_app_settings.dart';
import 'package:kym/modules/scanner/domain/usecases/process_scanned_code.dart';
import 'package:kym/modules/scanner/domain/usecases/resolve_qr_code.dart';
import 'package:kym/modules/scanner/presenter/controllers/scanner_controller.dart';
import 'package:mocktail/mocktail.dart';

class _MockFeedback extends Mock implements ScanFeedback {}

class _MockResolve extends Mock implements ResolveQrCode {}

class _MockSettings extends Mock implements AppSettingsService {}

const _destination = EquipmentDetailDestination('e1');

void main() {
  late _MockFeedback feedback;
  late _MockResolve resolve;
  late _MockSettings settings;
  late ScannerController controller;

  late DateTime now;

  ScannerController build(UserRole role) => ScannerController(
    ProcessScannedCode(feedback, resolve),
    OpenAppSettings(settings),
    role,
    clock: () => now,
  );

  void rejectWith(QrRejection reason) =>
      when(() => resolve(any(), any()))
          .thenAnswer((_) async => QrRejected(reason));

  setUpAll(() => registerFallbackValue(UserRole.tecnico));

  setUp(() {
    now = DateTime(2026, 11, 30, 9);
    feedback = _MockFeedback();
    resolve = _MockResolve();
    settings = _MockSettings();
    when(() => feedback.confirm()).thenAnswer((_) async {});
    when(() => resolve(any(), any()))
        .thenAnswer((_) async => const QrResolved(_destination));
    when(() => settings.open()).thenAnswer((_) async => true);
    controller = build(UserRole.tecnico);
  });

  tearDown(() => controller.dispose());

  test('começa lendo, com a câmera ativa e sem avisos', () {
    expect(controller.status, ScannerStatus.scanning);
    expect(controller.isCameraActive, isTrue);
    expect(controller.destination, isNull);
    expect(controller.rejection, isNull);
    expect(controller.lastReadFailed, isFalse);
  });

  test('código com destino para a câmera e expõe o destino', () async {
    final statuses = <ScannerStatus>[];
    controller.addListener(() => statuses.add(controller.status));

    await controller.onDetect(' abc ');

    expect(statuses, [ScannerStatus.processing, ScannerStatus.redirecting]);
    expect(controller.destination, _destination);
    expect(controller.isCameraActive, isFalse);
    verify(() => resolve('abc', UserRole.tecnico)).called(1);
  });

  test('resolve com o perfil do usuário', () async {
    final local = build(UserRole.lojista);
    addTearDown(local.dispose);

    await local.onDetect('abc');

    verify(() => resolve('abc', UserRole.lojista)).called(1);
  });

  test('ignora novas leituras enquanto a anterior é tratada', () async {
    final gate = Completer<QrResolution>();
    when(() => resolve(any(), any())).thenAnswer((_) => gate.future);

    final first = controller.onDetect('primeiro');
    await controller.onDetect('segundo');

    expect(controller.status, ScannerStatus.processing);
    gate.complete(const QrResolved(_destination));
    await first;

    verify(() => resolve('primeiro', any())).called(1);
    verifyNever(() => resolve('segundo', any()));
  });

  test('ignora leituras depois de achar o destino', () async {
    await controller.onDetect('abc');
    await controller.onDetect('outro');

    verifyNever(() => resolve('outro', any()));
    expect(controller.status, ScannerStatus.redirecting);
  });

  test('QR recusado mostra o motivo e continua lendo', () async {
    rejectWith(QrRejection.foreign);

    await controller.onDetect('https://x');

    expect(controller.rejection, QrRejection.foreign);
    expect(controller.status, ScannerStatus.scanning);
    expect(controller.isCameraActive, isTrue);
    expect(controller.destination, isNull);
    expect(controller.lastReadFailed, isFalse);
  });

  test('o mesmo QR recusado não é tratado de novo a cada quadro', () async {
    rejectWith(QrRejection.notFound);

    await controller.onDetect('kym:1:E:x');
    await controller.onDetect('kym:1:E:x');
    await controller.onDetect(' kym:1:E:x ');

    verify(() => resolve(any(), any())).called(1);
    verify(() => feedback.confirm()).called(1);
    expect(controller.rejection, QrRejection.notFound);
  });

  test('o mesmo QR recusado pode ser lido de novo depois da espera', () async {
    rejectWith(QrRejection.notSynced);
    await controller.onDetect('kym:1:E:x');
    // O aparelho ficou online e os dados chegaram.
    when(() => resolve(any(), any()))
        .thenAnswer((_) async => const QrResolved(_destination));

    now = now.add(
      ScannerController.rereadDelay - const Duration(milliseconds: 1),
    );
    await controller.onDetect('kym:1:E:x');
    expect(controller.rejection, QrRejection.notSynced);

    now = now.add(const Duration(milliseconds: 1));
    await controller.onDetect('kym:1:E:x');
    expect(controller.rejection, isNull);
    expect(controller.destination, _destination);
  });

  for (final reason in QrRejection.values) {
    test('espera vale para todo motivo: ${reason.name}', () async {
      rejectWith(reason);
      await controller.onDetect('abc');
      now = now.add(ScannerController.rereadDelay);

      await controller.onDetect('abc');

      verify(() => resolve('abc', any())).called(2);
      expect(controller.rejection, reason);
    });
  }

  test('recusado de novo volta a esperar', () async {
    rejectWith(QrRejection.foreign);
    await controller.onDetect('abc');
    now = now.add(ScannerController.rereadDelay);
    await controller.onDetect('abc');

    await controller.onDetect('abc');

    verify(() => resolve('abc', any())).called(2);
  });

  test('outro QR depois de um recusado é tratado e limpa o aviso', () async {
    rejectWith(QrRejection.foreign);
    await controller.onDetect('https://x');
    when(() => resolve(any(), any()))
        .thenAnswer((_) async => const QrResolved(_destination));

    await controller.onDetect('kym:1:E:y');

    expect(controller.rejection, isNull);
    expect(controller.destination, _destination);
  });

  test('leitura vazia volta a ler sem marcar erro', () async {
    await controller.onDetect('   ');

    expect(controller.status, ScannerStatus.scanning);
    expect(controller.lastReadFailed, isFalse);
    expect(controller.rejection, isNull);
  });

  test('falha no tratamento volta a ler e marca o erro', () async {
    when(() => resolve(any(), any())).thenThrow(Exception('banco'));

    await controller.onDetect('abc');

    expect(controller.status, ScannerStatus.scanning);
    expect(controller.lastReadFailed, isTrue);
    expect(controller.isCameraActive, isTrue);
  });

  test('o mesmo código pode ser tentado de novo depois de uma falha', () async {
    when(() => resolve(any(), any())).thenThrow(Exception('banco'));
    await controller.onDetect('abc');
    when(() => resolve(any(), any()))
        .thenAnswer((_) async => const QrResolved(_destination));

    await controller.onDetect('abc');

    expect(controller.lastReadFailed, isFalse);
    expect(controller.status, ScannerStatus.redirecting);
  });

  test('openSettings devolve o resultado do caso de uso', () async {
    expect(await controller.openSettings(), isTrue);

    when(() => settings.open()).thenAnswer((_) async => false);
    expect(await controller.openSettings(), isFalse);
  });

  test(
    'falha ao abrir as configurações é sinalizada e some ao conseguir',
    () async {
      when(() => settings.open()).thenAnswer((_) async => false);
      var notified = 0;
      controller.addListener(() => notified++);

      expect(await controller.openSettings(), isFalse);
      expect(controller.settingsFailed, isTrue);
      expect(notified, 1);

      when(() => settings.open()).thenAnswer((_) async => true);
      expect(await controller.openSettings(), isTrue);
      expect(controller.settingsFailed, isFalse);
      expect(notified, 2);
    },
  );

  test('abrir as configurações com sucesso não notifica à toa', () async {
    var notified = 0;
    controller.addListener(() => notified++);

    await controller.openSettings();

    expect(controller.settingsFailed, isFalse);
    expect(notified, 0);
  });

  test('erro ao abrir as configurações conta como falha', () async {
    when(() => settings.open()).thenThrow(Exception('sem tela'));

    expect(await controller.openSettings(), isFalse);
    expect(controller.settingsFailed, isTrue);
  });

  test('dispose durante o tratamento não notifica depois', () async {
    final gate = Completer<QrResolution>();
    when(() => resolve(any(), any())).thenAnswer((_) => gate.future);
    final local = build(UserRole.tecnico);

    final pending = local.onDetect('abc');
    local.dispose();
    gate.complete(const QrResolved(_destination));

    await expectLater(pending, completes);
  });
}
