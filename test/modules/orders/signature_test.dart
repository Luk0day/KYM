import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/database/app_database.dart' as local;
import 'package:kym/app/sync/infra/outbox_mapper.dart';
import 'package:kym/modules/auth/domain/entities/user_role.dart';
import 'package:kym/modules/orders/domain/entities/checklist_item.dart';
import 'package:kym/modules/orders/domain/entities/maintenance_order.dart';
import 'package:kym/modules/orders/domain/entities/maintenance_record.dart';
import 'package:kym/modules/orders/domain/entities/order_signature.dart';
import 'package:kym/modules/orders/domain/errors/signature_failure.dart';
import 'package:kym/modules/orders/domain/repositories/signature_repository.dart';
import 'package:kym/modules/orders/domain/rules/signature_rules.dart';
import 'package:kym/modules/orders/domain/services/signature_image_store.dart';
import 'package:kym/modules/orders/domain/usecases/signature_usecases.dart';
import 'package:kym/modules/orders/external/services/documents_signature_image_store.dart';
import 'package:kym/modules/orders/infra/repositories/signature_repository_impl.dart';
import 'package:mocktail/mocktail.dart';

class _MockRepository extends Mock implements SignatureRepository {}

/// Pasta de mentira: cada gravação vai para um arquivo novo, como a real.
class MemorySignatureImageStore implements SignatureImageStore {
  final Map<String, Uint8List> files = {};
  final List<String> deleted = [];
  bool fail = false;
  var _next = 0;

  @override
  Future<String> save(String orderId, Uint8List png) async {
    if (fail) throw const FileSystemException('disco cheio');
    final path = '/docs/signatures/$orderId-${_next++}.png';
    files[path] = png;
    return path;
  }

  @override
  Future<void> delete(String path) async {
    files.remove(path);
    deleted.add(path);
  }
}

final _now = DateTime.utc(2026, 12, 1, 14, 48);
final _png = Uint8List.fromList([137, 80, 78, 71]);

MaintenanceOrder _order({
  OrderStatus status = OrderStatus.emAndamento,
  String? assignedTo = 'tec-1',
}) => MaintenanceOrder(
  id: 'o1',
  equipmentId: 'e1',
  storeId: 's1',
  type: OrderType.preventiva,
  status: status,
  assignedTo: assignedTo,
  startedAt: _now.subtract(const Duration(minutes: 46)),
  createdAt: _now,
  updatedAt: _now,
);

MaintenanceRecord _record({MaintenanceOrder? order, int photos = 1}) =>
    MaintenanceRecord(
      order: order ?? _order(),
      equipmentName: 'Ar-condicionado Split 12k',
      storeName: 'Loja Centro',
      checklist: const [
        ChecklistItem(
          id: 'c1',
          orderId: 'o1',
          description: 'Limpar filtros',
          done: true,
          position: 0,
        ),
      ],
      photoCount: photos,
    );

void main() {
  group('SignatureRules', () {
    test('nome precisa de ao menos 3 letras, sem contar espaços', () {
      expect(SignatureRules.isNameValid('Ana'), isTrue);
      expect(SignatureRules.isNameValid('  Al  '), isFalse);
      expect(SignatureRules.isNameValid(''), isFalse);
    });

    test('aponta nome curto e quadro vazio', () {
      expect(SignatureRules.validate(signerName: 'Jo', hasDrawing: false), [
        SignatureProblem.nameTooShort,
        SignatureProblem.emptyDrawing,
      ]);
      expect(
        SignatureRules.validate(signerName: 'Carlos', hasDrawing: true),
        isEmpty,
      );
    });
  });

  group('SaveSignature', () {
    late _MockRepository repository;
    late SaveSignature save;

    setUpAll(() => registerFallbackValue(Uint8List(0)));

    setUp(() {
      repository = _MockRepository();
      save = SaveSignature(repository, clock: () => _now);
      when(() => repository.find(any())).thenAnswer((_) async => null);
      when(
        () => repository.save(
          any(),
          signerName: any(named: 'signerName'),
          png: any(named: 'png'),
          signedAt: any(named: 'signedAt'),
          actorId: any(named: 'actorId'),
        ),
      ).thenAnswer((_) async {});
    });

    Future<void> call({
      MaintenanceRecord? record,
      String name = 'Carlos Menezes',
      Uint8List? png,
      String userId = 'tec-1',
      UserRole role = UserRole.tecnico,
    }) => save(
      record ?? _record(),
      signerName: name,
      png: png ?? _png,
      userId: userId,
      role: role,
    );

    Matcher failsWith(SignatureFailure failure) => throwsA(
      isA<SignatureException>().having((e) => e.failure, 'failure', failure),
    );

    test('grava com o nome sem espaços nas pontas e a hora do aparelho', () {
      return call(name: '  Carlos Menezes ').then((_) {
        verify(
          () => repository.save(
            'o1',
            signerName: 'Carlos Menezes',
            png: _png,
            signedAt: _now,
            actorId: 'tec-1',
          ),
        ).called(1);
      });
    });

    test('outro técnico, gestor ou ordem encerrada não assinam', () async {
      await expectLater(
        call(userId: 'tec-2'),
        failsWith(SignatureFailure.notAllowed),
      );
      await expectLater(
        call(role: UserRole.gestor),
        failsWith(SignatureFailure.notAllowed),
      );
      await expectLater(
        call(
          record: _record(order: _order(status: OrderStatus.concluida)),
        ),
        failsWith(SignatureFailure.notAllowed),
      );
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

    test('registro sem foto ainda não está pronto para assinar', () {
      expect(
        call(record: _record(photos: 0)),
        failsWith(SignatureFailure.notReady),
      );
    });

    test('nome curto ou quadro vazio dizem o que falta', () async {
      await expectLater(
        call(name: 'Jo', png: Uint8List(0)),
        throwsA(
          isA<SignatureException>()
              .having((e) => e.failure, 'failure', SignatureFailure.invalid)
              .having((e) => e.problems, 'problems', [
                SignatureProblem.nameTooShort,
                SignatureProblem.emptyDrawing,
              ]),
        ),
      );
    });

    test('assinatura que já chegou ao servidor não muda', () {
      when(() => repository.find('o1')).thenAnswer(
        (_) async => OrderSignature(
          orderId: 'o1',
          signerName: 'Ana',
          signedAt: _now,
          sent: true,
        ),
      );
      expect(call(), failsWith(SignatureFailure.alreadySent));
    });

    test('assinatura ainda não enviada pode ser refeita', () async {
      when(() => repository.find('o1')).thenAnswer(
        (_) async => OrderSignature(
          orderId: 'o1',
          signerName: 'Ana',
          signedAt: _now,
          sent: false,
        ),
      );
      await call();
      verify(
        () => repository.save(
          'o1',
          signerName: 'Carlos Menezes',
          png: _png,
          signedAt: _now,
          actorId: 'tec-1',
        ),
      ).called(1);
    });

    test('desenho que não chegou ao servidor: coleta só o desenho', () async {
      when(() => repository.find('o1')).thenAnswer(
        (_) async => OrderSignature(
          orderId: 'o1',
          signerName: 'Carlos Menezes',
          signedAt: _now,
          sent: true,
          needsRedraw: true,
        ),
      );
      when(
        () => repository.redraw(any(), png: any(named: 'png')),
      ).thenAnswer((_) async {});

      // O nome digitado não vale: o do servidor fica.
      await call(name: 'Outra Pessoa');

      verify(() => repository.redraw('o1', png: _png)).called(1);
      verifyNever(
        () => repository.save(
          any(),
          signerName: any(named: 'signerName'),
          png: any(named: 'png'),
          signedAt: any(named: 'signedAt'),
          actorId: any(named: 'actorId'),
        ),
      );
      await expectLater(
        save(
          _record(),
          signerName: 'Carlos Menezes',
          png: Uint8List(0),
          userId: 'tec-1',
          role: UserRole.tecnico,
        ),
        failsWith(SignatureFailure.invalid),
      );
    });

    test('falha ao gravar no aparelho vira erro de armazenamento', () {
      when(
        () => repository.save(
          any(),
          signerName: any(named: 'signerName'),
          png: any(named: 'png'),
          signedAt: any(named: 'signedAt'),
          actorId: any(named: 'actorId'),
        ),
      ).thenThrow(const FileSystemException('disco cheio'));
      expect(call(), failsWith(SignatureFailure.storage));
    });

    test('WatchOrderSignature repassa o repositório', () {
      final signature = OrderSignature(
        orderId: 'o1',
        signerName: 'Ana',
        signedAt: _now,
        sent: false,
      );
      when(() => repository.watch('o1'))
          .thenAnswer((_) => Stream.value(signature));
      expect(WatchOrderSignature(repository)('o1'), emits(same(signature)));
    });
  });

  group('SignatureRepositoryImpl', () {
    late local.AppDatabase db;
    late MemorySignatureImageStore images;
    late SignatureRepositoryImpl repository;
    final id = SignatureRepositoryImpl.signatureIdFor('o1');

    setUp(() async {
      db = local.AppDatabase.forTesting(NativeDatabase.memory());
      images = MemorySignatureImageStore();
      repository = SignatureRepositoryImpl(db, images);
      await db.storesDao.upsert(
        local.StoresCompanion.insert(id: 's1', name: 'Loja', qrToken: 'q'),
      );
      await db.equipmentsDao.upsert(
        local.EquipmentsCompanion.insert(
          id: 'e1',
          storeId: 's1',
          name: 'Split',
          qrToken: 'qe',
        ),
      );
      await db.maintenanceOrdersDao.upsert(
        local.MaintenanceOrdersCompanion.insert(
          id: 'o1',
          equipmentId: 'e1',
          storeId: 's1',
          type: local.OrderType.preventiva,
          status: const Value(local.OrderStatus.emAndamento),
        ),
      );
    });

    tearDown(() => db.close());

    Future<List<local.OutboxEntry>> queue() =>
        db.outboxDao.listUnsent(local.OutboxEntity.signature);

    test('grava o PNG, a linha e um insert na fila', () async {
      await repository.save(
        'o1',
        signerName: 'Carlos Menezes',
        png: _png,
        signedAt: _now,
        actorId: 'tec-1',
      );

      final row = await db.signaturesDao.findByOrder('o1');
      expect(row?.id, id);
      expect(row?.storagePath, 'signatures/o1.png');
      expect(images.files[row?.localPath], _png);
      expect(row?.createdBy, 'tec-1');
      expect(row?.uploadStatus, local.PhotoUploadStatus.pending);

      final items = await queue();
      expect(items, hasLength(1));
      expect(items.single.operation, local.OutboxOperation.insert);
      expect(items.single.userId, 'tec-1');
      expect(jsonDecode(items.single.payload), {
        'id': id,
        'order_id': 'o1',
        'signer_name': 'Carlos Menezes',
        'storage_path': 'signatures/o1.png',
        'signed_at': _now.toIso8601String(),
      });

      final op = const OutboxMapper().toRemote(items.single);
      expect(op.table, 'signatures');
      expect(op.data['signer_name'], 'Carlos Menezes');
    });

    test('refazer antes do envio troca a fila em vez de somar', () async {
      await repository.save(
        'o1',
        signerName: 'Ana',
        png: _png,
        signedAt: _now,
        actorId: 'tec-1',
      );
      final later = _now.add(const Duration(minutes: 2));
      await repository.save(
        'o1',
        signerName: 'Carlos Menezes',
        png: Uint8List.fromList([1, 2, 3]),
        signedAt: later,
        actorId: 'tec-1',
      );

      final items = await queue();
      expect(items, hasLength(1));
      final payload = jsonDecode(items.single.payload) as Map<String, dynamic>;
      expect(payload['signer_name'], 'Carlos Menezes');
      expect(payload['signed_at'], later.toIso8601String());
      expect((await repository.find('o1'))?.signerName, 'Carlos Menezes');
      final row = await db.signaturesDao.findByOrder('o1');
      expect(images.files[row?.localPath], [1, 2, 3]);
      // O PNG anterior sai depois que o banco aponta para o novo.
      expect(images.files, hasLength(1));
      expect(images.deleted, hasLength(1));
    });

    test('assinatura sendo enviada não é trocada', () async {
      await repository.save(
        'o1',
        signerName: 'Maria',
        png: _png,
        signedAt: _now,
        actorId: 'tec-1',
      );
      await db.outboxDao.markProcessing((await queue()).single.id);

      await expectLater(
        repository.save(
          'o1',
          signerName: 'João',
          png: Uint8List.fromList([1, 2, 3]),
          signedAt: _now,
          actorId: 'tec-1',
        ),
        throwsA(
          isA<SignatureException>().having(
            (e) => e.failure,
            'failure',
            SignatureFailure.sending,
          ),
        ),
      );

      final row = await db.signaturesDao.findByOrder('o1');
      expect(row?.signerName, 'Maria');
      expect(images.files[row?.localPath], _png);
      expect(images.files, hasLength(1), reason: 'o PNG novo é apagado');
      final items = await db.select(db.outbox).get();
      expect(items, hasLength(1), reason: 'nenhum insert novo na fila');
    });

    test('assinatura já enviada não é trocada, nem pela checagem tardia',
        () async {
      await repository.save(
        'o1',
        signerName: 'Maria',
        png: _png,
        signedAt: _now,
        actorId: 'tec-1',
      );
      await db.outboxDao.markDoneAndSynced((await queue()).single, _now);

      await expectLater(
        repository.save(
          'o1',
          signerName: 'João',
          png: Uint8List.fromList([1, 2, 3]),
          signedAt: _now,
          actorId: 'tec-1',
        ),
        throwsA(
          isA<SignatureException>().having(
            (e) => e.failure,
            'failure',
            SignatureFailure.alreadySent,
          ),
        ),
      );
      expect((await repository.find('o1'))?.signerName, 'Maria');
    });

    test('transação que falha não troca o desenho da assinatura anterior',
        () async {
      await repository.save(
        'o1',
        signerName: 'Maria',
        png: _png,
        signedAt: _now,
        actorId: 'tec-1',
      );
      final before = await db.signaturesDao.findByOrder('o1');
      // A ordem sumiu (por exemplo, pela baixada): a chave estrangeira recusa.
      await db.customStatement('PRAGMA foreign_keys = OFF');
      await db.customStatement("DELETE FROM maintenance_orders WHERE id = 'o1'");
      await db.customStatement('PRAGMA foreign_keys = ON');

      await expectLater(
        repository.save(
          'o1',
          signerName: 'João',
          png: Uint8List.fromList([1, 2, 3]),
          signedAt: _now,
          actorId: 'tec-1',
        ),
        throwsA(anything),
      );

      final row = await db.signaturesDao.findByOrder('o1');
      expect(row?.signerName, 'Maria');
      expect(row?.localPath, before?.localPath);
      expect(images.files[row?.localPath], _png);
      expect(images.files, hasLength(1), reason: 'o PNG novo é apagado');
    });

    test('descartar antes do envio tira linha, fila e PNG', () async {
      await repository.save(
        'o1',
        signerName: 'Maria',
        png: _png,
        signedAt: _now,
        actorId: 'tec-1',
      );

      await repository.discard('o1');

      expect(await repository.find('o1'), isNull);
      expect(await queue(), isEmpty);
      expect(images.files, isEmpty);
      expect(await db.photosDao.listOrphanFiles(), isEmpty);
    });

    test('descartar depois do envio é recusado', () async {
      await repository.save(
        'o1',
        signerName: 'Maria',
        png: _png,
        signedAt: _now,
        actorId: 'tec-1',
      );
      await db.outboxDao.markDoneAndSynced((await queue()).single, _now);

      await expectLater(
        repository.discard('o1'),
        throwsA(
          isA<SignatureException>().having(
            (e) => e.failure,
            'failure',
            SignatureFailure.alreadySent,
          ),
        ),
      );
      expect(await repository.find('o1'), isNotNull);
    });

    test('depois do envio da linha a assinatura conta como enviada', () async {
      await repository.save(
        'o1',
        signerName: 'Ana',
        png: _png,
        signedAt: _now,
        actorId: 'tec-1',
      );
      expect((await repository.find('o1'))?.sent, isFalse);
      await db.outboxDao.markDoneAndSynced((await queue()).single, _now);

      expect((await repository.find('o1'))?.sent, isTrue);
      await expectLater(
        repository.watch('o1'),
        emits(isA<OrderSignature>().having((s) => s.sent, 'sent', isTrue)),
      );
    });

    Future<void> sentWithUpload(local.PhotoUploadStatus status) async {
      await repository.save(
        'o1',
        signerName: 'Carlos Menezes',
        png: _png,
        signedAt: _now,
        actorId: 'tec-1',
      );
      await db.outboxDao.markDoneAndSynced((await queue()).single, _now);
      await db.signaturesDao.markUploadFinal(id, status, 'x', at: _now);
    }

    for (final status in [
      local.PhotoUploadStatus.missing,
      local.PhotoUploadStatus.rejected,
    ]) {
      test(
        'linha enviada e PNG ${status.name}: pede e aceita só um desenho novo',
        () async {
          await sentWithUpload(status);
          final before = (await db.signaturesDao.findByOrder('o1'))!;

          final signature = (await repository.find('o1'))!;
          expect(signature.sent, isTrue);
          expect(signature.needsRedraw, isTrue);

          await repository.redraw('o1', png: Uint8List.fromList([1, 2]));

          final after = (await db.signaturesDao.findByOrder('o1'))!;
          expect(after.signerName, 'Carlos Menezes');
          expect(after.signedAt, before.signedAt);
          expect(after.localPath, isNot(before.localPath));
          expect(after.uploadStatus, local.PhotoUploadStatus.pending);
          expect(after.uploadAttempts, 0);
          expect(images.files[after.localPath], [1, 2]);
          expect(images.deleted, contains(before.localPath));
          // A linha do servidor não muda: nada volta à fila.
          expect(await queue(), isEmpty);
          expect((await repository.find('o1'))!.needsRedraw, isFalse);
        },
      );
    }

    test('desenho que subiu não é refeito', () async {
      await sentWithUpload(local.PhotoUploadStatus.uploaded);

      expect((await repository.find('o1'))!.needsRedraw, isFalse);
      await expectLater(
        repository.redraw('o1', png: _png),
        throwsA(
          isA<SignatureException>().having(
            (e) => e.failure,
            'failure',
            SignatureFailure.alreadySent,
          ),
        ),
      );
      expect(images.files, hasLength(1));
    });

    test('falha ao gravar o PNG não deixa linha nem fila', () async {
      images.fail = true;
      await expectLater(
        repository.save(
          'o1',
          signerName: 'Ana',
          png: _png,
          signedAt: _now,
          actorId: 'tec-1',
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(await repository.find('o1'), isNull);
      expect(await queue(), isEmpty);
    });

    test('ordem apagada leva a assinatura e marca o PNG como órfão', () async {
      await repository.save(
        'o1',
        signerName: 'Ana',
        png: _png,
        signedAt: _now,
        actorId: 'tec-1',
      );
      await db.customStatement(
        "DELETE FROM maintenance_orders WHERE id = 'o1'",
      );

      expect(await repository.find('o1'), isNull);
      final orphans = await db.photosDao.listOrphanFiles();
      expect(orphans.map((o) => o.path), ['/docs/signatures/o1-0.png']);
    });

    test('caminho de assinatura em uso não é apagado como órfão', () async {
      await repository.save(
        'o1',
        signerName: 'Ana',
        png: _png,
        signedAt: _now,
        actorId: 'tec-1',
      );
      final path = (await db.signaturesDao.findByOrder('o1'))!.localPath!;
      // Um órfão antigo (já enviado) com o mesmo caminho.
      await db.into(db.orphanFiles).insert(
            local.OrphanFilesCompanion.insert(
              path: path,
              uploaded: const Value(true),
            ),
          );

      final releasable = await db.photosDao.listReleasableOrphanFiles(
        unsentBefore: _now,
      );

      expect(releasable, isEmpty);
      expect(await db.photosDao.listOrphanFiles(), isEmpty);
    });
  });

  test(
    'DocumentsSignatureImageStore grava cada assinatura num arquivo novo',
    () async {
      final dir = await Directory.systemTemp.createTemp('kym_signature');
      addTearDown(() => dir.delete(recursive: true));
      final store = DocumentsSignatureImageStore(
        documents: () async => dir,
        clock: () => _now,
      );

      final first = await store.save('o1', _png);
      final second = await store.save('o1', Uint8List.fromList([9]));

      // Relativo à pasta de documentos, que no iOS muda de lugar.
      expect(first, startsWith('signatures/o1-'));
      expect(second, isNot(first));
      File inDocs(String relative) => File(
        '${dir.path}${Platform.pathSeparator}'
        '${relative.replaceAll('/', Platform.pathSeparator)}',
      );
      expect(await inDocs(first).readAsBytes(), _png);
      expect(await inDocs(second).readAsBytes(), [9]);

      await store.delete(first);
      await store.delete(first);
      expect(await inDocs(first).exists(), isFalse);
    },
  );

  test(
    'migração da v8 para a v9 cria as assinaturas sem perder dados',
    () async {
      final dir = await Directory.systemTemp.createTemp('kym_migration');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/kym.sqlite');

      final v8 = local.AppDatabase.forTesting(NativeDatabase(file));
      await v8.storesDao.upsert(
        local.StoresCompanion.insert(id: 's1', name: 'Loja', qrToken: 'q'),
      );
      await v8.customStatement('DROP TRIGGER signatures_orphan_file');
      await v8.customStatement('DROP TABLE signatures');
      await v8.customStatement('PRAGMA user_version = 8');
      await v8.close();

      final v9 = local.AppDatabase.forTesting(NativeDatabase(file));
      addTearDown(v9.close);

      expect((await v9.storesDao.findById('s1'))?.name, 'Loja');
      expect(await v9.signaturesDao.findByOrder('o1'), isNull);
      final triggers = await v9
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'trigger' "
            "AND name = 'signatures_orphan_file'",
          )
          .get();
      expect(triggers, hasLength(1));
    },
  );
}
