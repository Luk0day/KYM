import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/theme/app_theme.dart';
import 'package:kym/modules/auth/domain/entities/user_role.dart';
import 'package:kym/modules/orders/domain/entities/checklist_item.dart';
import 'package:kym/modules/orders/domain/entities/maintenance_order.dart';
import 'package:kym/modules/orders/domain/entities/maintenance_record.dart';
import 'package:kym/modules/orders/domain/entities/order_signature.dart';
import 'package:kym/modules/orders/domain/errors/signature_failure.dart';
import 'package:kym/modules/orders/domain/repositories/signature_repository.dart';
import 'package:kym/modules/orders/domain/usecases/maintenance_record_usecases.dart';
import 'package:kym/modules/orders/domain/usecases/signature_usecases.dart';
import 'package:kym/modules/orders/presenter/controllers/signature_capture_controller.dart';
import 'package:kym/modules/orders/presenter/pages/signature_capture_page.dart';
import 'package:mocktail/mocktail.dart';
import 'package:signature/signature.dart';

import '../../support/store_fakes.dart';

class _MockWatchRecord extends Mock implements WatchMaintenanceRecord {}

class _MockRepository extends Mock implements SignatureRepository {}

final _now = DateTime(2026, 12, 1, 14, 48);
final _png = Uint8List.fromList([137, 80, 78, 71]);

MaintenanceRecord _record({int photos = 2}) => MaintenanceRecord(
  order: MaintenanceOrder(
    id: 'o1',
    equipmentId: 'e1',
    storeId: 's1',
    type: OrderType.preventiva,
    status: OrderStatus.emAndamento,
    assignedTo: 'user-1',
    notes: 'Dreno não se aplica a este modelo.',
    startedAt: DateTime(2026, 12, 1, 14, 2),
    createdAt: _now,
    updatedAt: _now,
  ),
  equipmentName: 'Ar-condicionado Split 12k',
  storeName: 'Loja Centro',
  checklist: [
    for (var i = 0; i < 4; i++)
      ChecklistItem(
        id: 'c$i',
        orderId: 'o1',
        description: 'Item $i',
        done: i < 3,
        position: i,
      ),
  ],
  photoCount: photos,
);

void main() {
  setUpAll(() => registerFallbackValue(Uint8List(0)));

  late _MockWatchRecord watchRecord;
  late _MockRepository repository;
  late StreamController<OrderSignature?> signatures;
  late SignatureCaptureController controller;
  late int saved;

  setUp(() {
    watchRecord = _MockWatchRecord();
    repository = _MockRepository();
    signatures = StreamController<OrderSignature?>.broadcast();
    saved = 0;
    when(() => watchRecord('o1')).thenAnswer((_) => Stream.value(_record()));
    when(() => repository.watch('o1')).thenAnswer(
      (_) => Stream.multi((c) {
        c.add(null);
        final sub = signatures.stream.listen(c.add);
        c.onCancel = sub.cancel;
      }),
    );
    when(() => repository.find('o1')).thenAnswer((_) async => null);
    when(
      () => repository.save(
        any(),
        signerName: any(named: 'signerName'),
        png: any(named: 'png'),
        signedAt: any(named: 'signedAt'),
        actorId: any(named: 'actorId'),
      ),
    ).thenAnswer((_) async {});
    controller = SignatureCaptureController(
      watchRecord,
      WatchOrderSignature(repository),
      SaveSignature(repository, clock: () => _now),
      sessionFor(UserRole.tecnico),
      exporter: (_) async => _png,
    );
  });

  tearDown(() => signatures.close());

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: SignatureCapturePage(
            orderId: 'o1',
            controller: controller,
            onBack: () {},
            onSaved: () => saved++,
            clock: () => _now,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> draw(WidgetTester tester) async {
    final pad = find.byType(Signature);
    await tester.ensureVisible(pad);
    await tester.pumpAndSettle();
    await tester.drag(pad, const Offset(120, 20));
    await tester.pumpAndSettle();
  }

  Future<void> confirm(WidgetTester tester) async {
    await tester.tap(find.text(confirmSignatureLabel));
    await tester.pumpAndSettle();
  }

  testWidgets('mostra o resumo do serviço como no Figma', (tester) async {
    await pump(tester);

    expect(find.text(signatureTitle), findsOneWidget);
    expect(find.text(signatureSubtitle), findsOneWidget);
    expect(
      find.textContaining('Ar-condicionado Split 12k', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining('Loja Centro', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('3 de 4 itens'), findsOneWidget);
    expect(find.text('2 fotos'), findsOneWidget);
    expect(find.text('Início 14:02'), findsOneWidget);
    expect(find.text('46 min'), findsOneWidget);
    expect(find.text(signaturePadHint), findsOneWidget);
    expect(find.text(signatureSyncNote), findsOneWidget);
  });

  testWidgets('não confirma sem nome nem desenho', (tester) async {
    await pump(tester);

    await confirm(tester);

    expect(find.text(signerNameError), findsOneWidget);
    expect(find.text(signaturePadMissing), findsOneWidget);
    expect(saved, 0);
    verifyNever(
      () => repository.save(
        any(),
        signerName: any(named: 'signerName'),
        png: any(named: 'png'),
        signedAt: any(named: 'signedAt'),
        actorId: any(named: 'actorId'),
      ),
    );
  });

  testWidgets('não confirma com nome mas sem desenho', (tester) async {
    await pump(tester);
    await tester.enterText(find.byType(TextFormField), 'Carlos Menezes');
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check_circle_outline), findsNWidgets(2));

    await confirm(tester);

    expect(find.text(signerNameError), findsNothing);
    expect(find.text(signaturePadMissing), findsOneWidget);
    expect(saved, 0);
  });

  testWidgets('com nome e assinatura grava e volta ao registro', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(find.byType(TextFormField), 'Carlos Menezes');
    await draw(tester);
    expect(controller.hasDrawing, isTrue);

    await confirm(tester);

    expect(saved, 1);
    verify(
      () => repository.save(
        'o1',
        signerName: 'Carlos Menezes',
        png: _png,
        signedAt: _now,
        actorId: 'user-1',
      ),
    ).called(1);
  });

  testWidgets('Limpar apaga o desenho', (tester) async {
    await pump(tester);
    await draw(tester);

    await tester.tap(find.text(signatureClearLabel));
    await tester.pumpAndSettle();

    expect(controller.hasDrawing, isFalse);
    expect(find.text(signaturePadHint), findsOneWidget);
  });

  testWidgets('girar a tela limpa o quadro e avisa', (tester) async {
    await pump(tester);
    await draw(tester);

    tester.view.physicalSize = const Size(844, 390);
    await tester.pumpAndSettle();

    expect(controller.hasDrawing, isFalse);
    expect(find.text(signaturePadReset), findsOneWidget);
  });

  testWidgets('falha ao gravar mostra o aviso e não sai da tela', (
    tester,
  ) async {
    when(
      () => repository.save(
        any(),
        signerName: any(named: 'signerName'),
        png: any(named: 'png'),
        signedAt: any(named: 'signedAt'),
        actorId: any(named: 'actorId'),
      ),
    ).thenThrow(Exception('disco'));
    await pump(tester);
    await tester.enterText(find.byType(TextFormField), 'Carlos Menezes');
    await draw(tester);

    await confirm(tester);

    expect(saved, 0);
    expect(
      find.text(signatureFailureMessage(SignatureFailure.storage)),
      findsOneWidget,
    );
  });

  testWidgets('assinatura já enviada só mostra quem assinou', (tester) async {
    await pump(tester);
    signatures.add(
      OrderSignature(
        orderId: 'o1',
        signerName: 'Ana Souza',
        signedAt: _now,
        sent: true,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(signatureSentMessage('Ana Souza')), findsOneWidget);
    expect(find.text(confirmSignatureLabel), findsNothing);
    expect(find.byType(Signature), findsNothing);
  });

  testWidgets('assinatura ainda não enviada abre com o nome preenchido', (
    tester,
  ) async {
    when(() => repository.watch('o1')).thenAnswer(
      (_) => Stream.value(
        OrderSignature(
          orderId: 'o1',
          signerName: 'Ana Souza',
          signedAt: _now,
          sent: false,
        ),
      ),
    );
    await pump(tester);

    expect(controller.name.text, 'Ana Souza');
    expect(find.text(confirmSignatureLabel), findsOneWidget);
  });

  testWidgets('desenho que não chegou ao servidor: pede só o desenho', (
    tester,
  ) async {
    final lost = OrderSignature(
      orderId: 'o1',
      signerName: 'Ana Souza',
      signedAt: _now,
      sent: true,
      needsRedraw: true,
    );
    when(() => repository.watch('o1')).thenAnswer((_) => Stream.value(lost));
    when(() => repository.find('o1')).thenAnswer((_) async => lost);
    when(
      () => repository.redraw(any(), png: any(named: 'png')),
    ).thenAnswer((_) async {});
    await pump(tester);

    expect(find.text(signatureRedrawMessage('Ana Souza')), findsOneWidget);
    expect(find.text(signatureSentMessage('Ana Souza')), findsNothing);
    // O nome é o que já está no servidor e não se edita.
    expect(controller.name.text, 'Ana Souza');
    expect(
      tester.widget<TextFormField>(find.byType(TextFormField)).enabled,
      isFalse,
    );

    await draw(tester);
    await confirm(tester);

    expect(saved, 1);
    verify(() => repository.redraw('o1', png: _png)).called(1);
  });

  testWidgets('gestor vê o motivo no lugar do formulário', (tester) async {
    controller = SignatureCaptureController(
      watchRecord,
      WatchOrderSignature(repository),
      SaveSignature(repository, clock: () => _now),
      sessionFor(UserRole.gestor),
      exporter: (_) async => _png,
    );
    await pump(tester);

    expect(
      find.text(signatureFailureMessage(SignatureFailure.notAllowed)),
      findsOneWidget,
    );
    expect(find.byType(Signature), findsNothing);
    expect(find.text(confirmSignatureLabel), findsNothing);
  });

  testWidgets('sem sessão, confirmar avisa em vez de não fazer nada', (
    tester,
  ) async {
    final noSession = sessionFor(UserRole.tecnico);
    await tester.runAsync(noSession.signOut);
    controller = SignatureCaptureController(
      watchRecord,
      WatchOrderSignature(repository),
      SaveSignature(repository, clock: () => _now),
      noSession,
      exporter: (_) async => _png,
    );
    controller.load('o1');
    await tester.runAsync(pumpEventQueue);

    expect(await controller.confirm(), isFalse);
    expect(controller.failure, SignatureFailure.notAllowed);
  });

  testWidgets('ordem que sumiu mostra a mensagem e o voltar', (tester) async {
    when(() => watchRecord('o1')).thenAnswer((_) => Stream.value(null));
    await pump(tester);

    expect(find.text(signatureNotFoundMessage), findsOneWidget);
    expect(find.text(confirmSignatureLabel), findsNothing);
  });

  testWidgets('erro ao carregar oferece tentar de novo', (tester) async {
    when(() => watchRecord('o1'))
        .thenAnswer((_) => Stream.error(Exception('banco')));
    await pump(tester);
    expect(find.text(signatureLoadErrorMessage), findsOneWidget);

    when(() => watchRecord('o1')).thenAnswer((_) => Stream.value(_record()));
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();

    expect(find.text(signatureTitle), findsOneWidget);
  });

  testWidgets('atende às regras de acessibilidade', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester);
    await tester.enterText(find.byType(TextFormField), 'Carlos Menezes');
    await draw(tester);

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    semantics.dispose();
  });

  for (final (name, size) in [
    ('tela pequena', const Size(320, 568)),
    ('paisagem', const Size(844, 390)),
  ]) {
    testWidgets('fonte em 200% em $name não estoura e o botão aparece', (
      tester,
    ) async {
      await pump(tester, size: size, textScale: 2);

      expect(tester.takeException(), isNull);
      expect(find.text(confirmSignatureLabel), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byType(Signature),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.takeException(), isNull);
    });
  }

  test('formatElapsed segue o Figma', () {
    expect(formatElapsed(const Duration(minutes: 46)), '46 min');
    expect(formatElapsed(const Duration(minutes: 65)), '1 h 05 min');
    expect(formatElapsed(const Duration(minutes: -3)), '0 min');
  });
}
