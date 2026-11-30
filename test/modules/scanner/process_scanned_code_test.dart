import 'package:flutter_test/flutter_test.dart';
import 'package:kym/modules/auth/domain/entities/user_role.dart';
import 'package:kym/modules/scanner/domain/entities/qr_resolution.dart';
import 'package:kym/modules/scanner/domain/entities/scan_outcome.dart';
import 'package:kym/modules/scanner/domain/services/scan_feedback.dart';
import 'package:kym/modules/scanner/domain/usecases/process_scanned_code.dart';
import 'package:kym/modules/scanner/domain/usecases/resolve_qr_code.dart';
import 'package:mocktail/mocktail.dart';

class _MockFeedback extends Mock implements ScanFeedback {}

class _MockResolve extends Mock implements ResolveQrCode {}

const _destination = EquipmentDetailDestination('e1');

void main() {
  late _MockFeedback feedback;
  late _MockResolve resolve;
  late ProcessScannedCode useCase;

  setUpAll(() => registerFallbackValue(UserRole.tecnico));

  setUp(() {
    feedback = _MockFeedback();
    resolve = _MockResolve();
    when(() => feedback.confirm()).thenAnswer((_) async {});
    when(() => resolve(any(), any()))
        .thenAnswer((_) async => const QrResolved(_destination));
    useCase = ProcessScannedCode(feedback, resolve);
  });

  test(
    'vibra e resolve o texto sem espaços nas pontas, com o perfil',
    () async {
      final outcome = await useCase('  kym:1:E:abc  ', UserRole.lojista);

      expect(
        outcome,
        isA<ScanResolved>().having(
          (o) => o.resolution,
          'resolution',
          const QrResolved(_destination),
        ),
      );
      verify(() => feedback.confirm()).called(1);
      verify(() => resolve('kym:1:E:abc', UserRole.lojista)).called(1);
    },
  );

  test('QR recusado também é um resultado, não uma falha', () async {
    when(() => resolve(any(), any()))
        .thenAnswer((_) async => const QrRejected(QrRejection.foreign));

    final outcome = await useCase('https://x', UserRole.tecnico);

    expect(
      outcome,
      isA<ScanResolved>().having(
        (o) => o.resolution,
        'resolution',
        const QrRejected(QrRejection.foreign),
      ),
    );
  });

  test('leitura nula ou vazia é ignorada sem vibrar nem resolver', () async {
    for (final raw in [null, '', '   ']) {
      expect(
        await useCase(raw, UserRole.tecnico),
        isA<ScanIgnored>(),
        reason: '$raw',
      );
    }

    verifyNever(() => feedback.confirm());
    verifyNever(() => resolve(any(), any()));
  });

  test('erro ao resolver vira ScanFailed', () async {
    when(() => resolve(any(), any())).thenThrow(Exception('banco'));

    expect(await useCase('abc', UserRole.tecnico), isA<ScanFailed>());
  });

  test('falha da vibração não impede a resolução', () async {
    when(() => feedback.confirm()).thenThrow(Exception('sem vibração'));

    expect(await useCase('abc', UserRole.tecnico), isA<ScanResolved>());
    verify(() => resolve('abc', UserRole.tecnico)).called(1);
  });
}
