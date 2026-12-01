import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kym/modules/auth/domain/entities/user_role.dart';
import 'package:kym/modules/auth/presenter/controllers/session_controller.dart';
import 'package:kym/modules/orders/domain/entities/checklist_item.dart';
import 'package:kym/modules/orders/domain/entities/maintenance_order.dart';
import 'package:kym/modules/orders/domain/entities/maintenance_record.dart';
import 'package:kym/modules/orders/domain/entities/order_signature.dart';
import 'package:kym/modules/orders/domain/errors/signature_failure.dart';
import 'package:kym/modules/orders/domain/repositories/signature_repository.dart';
import 'package:kym/modules/orders/domain/rules/maintenance_record_rules.dart';
import 'package:kym/modules/orders/domain/usecases/maintenance_record_usecases.dart';
import 'package:kym/modules/orders/domain/usecases/signature_usecases.dart';
import 'package:kym/modules/orders/presenter/controllers/maintenance_record_controller.dart';
import 'package:kym/modules/orders/presenter/pages/maintenance_record_page.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/store_fakes.dart';

class _MockWatch extends Mock implements WatchMaintenanceRecord {}

class _MockStart extends Mock implements StartOrder {}

class _MockToggle extends Mock implements ToggleChecklistItem {}

class _MockSaveNotes extends Mock implements SaveOrderNotes {}

class _MockSubmit extends Mock implements SubmitOrderDraft {}

class _MockSignatures extends Mock implements SignatureRepository {}

final _now = DateTime(2026, 11, 28, 14);

/// O `sessionFor` dos testes loga como 'user-1'.
MaintenanceRecord _record({
  String? assignedTo = 'user-1',
  OrderStatus status = OrderStatus.emAndamento,
  String? notes,
  List<ChecklistItem> checklist = const [],
  int photos = 0,
}) => MaintenanceRecord(
  order: MaintenanceOrder(
    id: 'o1',
    equipmentId: 'e1',
    storeId: 's1',
    type: OrderType.preventiva,
    status: status,
    assignedTo: assignedTo,
    notes: notes,
    createdAt: _now,
    updatedAt: _now,
  ),
  equipmentName: 'Freezer',
  storeName: 'Loja Centro',
  checklist: checklist,
  photoCount: photos,
);

void main() {
  setUpAll(() {
    registerFallbackValue(_record());
    registerFallbackValue(UserRole.tecnico);
  });

  late _MockWatch watch;
  late _MockStart start;
  late _MockToggle toggle;
  late _MockSaveNotes saveNotes;
  late _MockSubmit submit;
  late StreamController<MaintenanceRecord?> records;

  MaintenanceRecordController create({
    UserRole role = UserRole.tecnico,
    SessionController? session,
  }) => MaintenanceRecordController(
    watch,
    start,
    toggle,
    saveNotes,
    submit,
    session ?? sessionFor(role),
    notesDebounce: const Duration(milliseconds: 50),
  );

  setUp(() {
    watch = _MockWatch();
    start = _MockStart();
    toggle = _MockToggle();
    saveNotes = _MockSaveNotes();
    submit = _MockSubmit();
    records = StreamController<MaintenanceRecord?>.broadcast();
    when(() => watch('o1')).thenAnswer((_) => records.stream);
    when(
      () => start(
        any(),
        userId: any(named: 'userId'),
        role: any(named: 'role'),
      ),
    ).thenAnswer((_) async => true);
    when(() => toggle(any(), done: any(named: 'done')))
        .thenAnswer((_) async {});
    when(() => saveNotes(any(), any())).thenAnswer((_) async {});
    when(() => submit(any(), actorId: any(named: 'actorId')))
        .thenAnswer((_) async => 1);
  });

  tearDown(() => records.close());

  test(
    'primeira leitura inicia a ordem uma vez e carrega as observações',
    () async {
      final controller = create()..load('o1');
      expect(controller.status, MaintenanceRecordStatus.loading);

      records.add(_record(notes: 'Anotado antes'));
      await pumpEventQueue();
      records.add(_record(notes: 'Outro valor do banco'));
      await pumpEventQueue();

      expect(controller.status, MaintenanceRecordStatus.ready);
      expect(controller.isReadOnly, isFalse);
      // O campo não é sobrescrito enquanto a pessoa está na tela.
      expect(controller.notes.text, 'Anotado antes');
      verify(() => start(any(), userId: 'user-1', role: UserRole.tecnico))
          .called(1);
      controller.dispose();
    },
  );

  test('observações são salvas depois de parar de digitar', () async {
    final controller = create()..load('o1');
    records.add(_record());
    await pumpEventQueue();

    controller.notes.text = 'Fil';
    controller.notes.text = 'Filtro trocado';
    await Future<void>.delayed(const Duration(milliseconds: 80));

    verify(() => saveNotes('o1', 'Filtro trocado')).called(1);
    verifyNever(() => saveNotes('o1', 'Fil'));
    controller.dispose();
  });

  test('flush grava o que falta e leva o rascunho à fila', () async {
    final controller = create()..load('o1');
    records.add(_record());
    await pumpEventQueue();

    controller.notes.text = 'Sem tempo de esperar';
    await controller.flush();

    verify(() => saveNotes('o1', 'Sem tempo de esperar')).called(1);
    verify(() => submit('o1', actorId: 'user-1')).called(1);

    // Sem mudança, o flush seguinte não regrava as observações.
    await controller.flush();
    verifyNever(() => saveNotes('o1', any()));
    controller.dispose();
  });

  test('sair sem passar pelo voltar também envia o rascunho', () async {
    final controller = create()..load('o1');
    records.add(_record());
    await pumpEventQueue();

    controller.notes.text = 'Fechou o app';
    controller.dispose();
    await pumpEventQueue();

    verify(() => saveNotes('o1', 'Fechou o app')).called(1);
    verify(() => submit('o1', actorId: 'user-1')).called(1);
  });

  test(
    'sair da conta com o registro aberto ainda enfileira o rascunho',
    () async {
      final session = sessionFor(UserRole.tecnico);
      final controller = create(session: session)..load('o1');
      records.add(_record());
      await pumpEventQueue();
      controller.notes.text = 'Saiu da conta';

      // O logout esvazia a sessão antes de a tela ser descartada.
      await session.signOut();
      expect(session.user, isNull);
      controller.dispose();
      await pumpEventQueue();

      verify(() => saveNotes('o1', 'Saiu da conta')).called(1);
      verify(() => submit('o1', actorId: 'user-1')).called(1);
    },
  );

  test(
    'início que falha oferece tentar de novo, sem repetir sozinho',
    () async {
      var calls = 0;
      when(
        () => start(
          any(),
          userId: any(named: 'userId'),
          role: any(named: 'role'),
        ),
      ).thenAnswer((_) async {
        calls++;
        if (calls == 1) throw StateError('disco cheio');
        return true;
      });
      final controller = create()..load('o1');

      records.add(_record(status: OrderStatus.aberta));
      await pumpEventQueue();
      expect(controller.startFailed, isTrue);

      // Outra emissão do banco não tenta de novo por conta própria.
      records.add(_record(status: OrderStatus.aberta, notes: 'x'));
      await pumpEventQueue();
      expect(calls, 1);

      controller.retryStart();
      await pumpEventQueue();
      expect(calls, 2);
      expect(controller.startFailed, isFalse);
      expect(controller.actionFailed, isFalse);
      controller.dispose();
    },
  );

  test('marcar item repassa; falha mostra o aviso até dar certo', () async {
    final controller = create()..load('o1');
    records.add(_record());
    await pumpEventQueue();

    when(() => toggle('i1', done: true)).thenThrow(StateError('disco'));
    await controller.toggle('i1', true);
    expect(controller.actionFailed, isTrue);

    when(() => toggle('i1', done: true)).thenAnswer((_) async {});
    await controller.toggle('i1', true);
    expect(controller.actionFailed, isFalse);
    controller.dispose();
  });

  group('depois de assinado (B39)', () {
    late _MockSignatures signatures;
    late StreamController<OrderSignature?> signature;

    setUp(() {
      signatures = _MockSignatures();
      signature = StreamController<OrderSignature?>.broadcast();
      when(() => signatures.watch('o1')).thenAnswer((_) => signature.stream);
      when(() => signatures.discard('o1')).thenAnswer((_) async {});
    });

    tearDown(() => signature.close());

    MaintenanceRecordController signedController() =>
        MaintenanceRecordController(
          watch,
          start,
          toggle,
          saveNotes,
          submit,
          sessionFor(UserRole.tecnico),
          watchSignature: WatchOrderSignature(signatures),
          discardSignature: DiscardSignature(signatures),
          notesDebounce: const Duration(milliseconds: 50),
        );

    OrderSignature signed({bool sent = false}) => OrderSignature(
      orderId: 'o1',
      signerName: 'Maria',
      signedAt: _now,
      sent: sent,
    );

    test('o registro fica só leitura e nada é gravado', () async {
      final controller = signedController()..load('o1');
      addTearDown(controller.dispose);
      records.add(_record());
      signature.add(signed());
      await pumpEventQueue();

      expect(controller.readOnlyReason, ReadOnlyReason.signed);
      await controller.toggle('i1', true);
      verifyNever(() => toggle(any(), done: any(named: 'done')));
      expect(controller.canDiscardSignature, isTrue);
    });

    test('descartar antes do envio chama o repositório', () async {
      final controller = signedController()..load('o1');
      addTearDown(controller.dispose);
      records.add(_record());
      signature.add(signed());
      await pumpEventQueue();

      expect(await controller.discardSignature(), isTrue);
      verify(() => signatures.discard('o1')).called(1);

      // A assinatura some do banco: o registro volta a ser editado.
      signature.add(null);
      await pumpEventQueue();
      expect(controller.readOnlyReason, isNull);
    });

    test('enviada: não oferece descartar', () async {
      final controller = signedController()..load('o1');
      addTearDown(controller.dispose);
      records.add(_record());
      signature.add(signed(sent: true));
      await pumpEventQueue();

      expect(controller.readOnlyReason, ReadOnlyReason.signed);
      expect(controller.canDiscardSignature, isFalse);
    });

    test('descarte recusado mostra o motivo', () async {
      when(() => signatures.discard('o1')).thenThrow(
        const SignatureException(SignatureFailure.sending),
      );
      final controller = signedController()..load('o1');
      addTearDown(controller.dispose);
      records.add(_record());
      signature.add(signed());
      await pumpEventQueue();

      expect(await controller.discardSignature(), isFalse);
      expect(controller.discardFailure, SignatureFailure.sending);
    });
  });

  test('ordem de outro técnico: só leitura, nada é gravado', () async {
    final controller = create()..load('o1');
    records.add(_record(assignedTo: 'outro'));
    await pumpEventQueue();

    expect(controller.readOnlyReason, ReadOnlyReason.notAssignee);
    controller.notes.text = 'tentativa';
    await controller.toggle('i1', true);
    await controller.flush();
    controller.dispose();
    await pumpEventQueue();

    verifyNever(
      () => start(
        any(),
        userId: any(named: 'userId'),
        role: any(named: 'role'),
      ),
    );
    verifyNever(() => toggle(any(), done: any(named: 'done')));
    verifyNever(() => saveNotes(any(), any()));
    verifyNever(() => submit(any(), actorId: any(named: 'actorId')));
  });

  test('o que falta para concluir considera o texto ainda não salvo', () async {
    final controller = create()..load('o1');
    records.add(_record(photos: 1));
    await pumpEventQueue();

    expect(controller.missingForCompletion, [
      CompletionRequirement.checklistOrNotes,
    ]);
    controller.notes.text = 'Item não se aplica';
    expect(controller.missingForCompletion, isEmpty);
    controller.dispose();
  });

  test('ordem inexistente, erro e nova tentativa', () async {
    final controller = create()..load('o1');
    records.add(null);
    await pumpEventQueue();
    expect(controller.status, MaintenanceRecordStatus.notFound);
    expect(controller.isReadOnly, isTrue);
    expect(controller.missingForCompletion, isEmpty);

    records.addError(Exception('banco'));
    await pumpEventQueue();
    expect(controller.status, MaintenanceRecordStatus.error);

    controller.retry();
    expect(controller.status, MaintenanceRecordStatus.loading);
    records.add(_record());
    await pumpEventQueue();
    expect(controller.status, MaintenanceRecordStatus.ready);
    controller.dispose();
  });

  test('mensagens de leitura e do que falta existem para cada caso', () {
    for (final reason in ReadOnlyReason.values) {
      expect(readOnlyMessage(reason), startsWith('Somente leitura'));
    }
    for (final requirement in CompletionRequirement.values) {
      expect(completionRequirementMessage(requirement), isNotEmpty);
    }
  });
}
