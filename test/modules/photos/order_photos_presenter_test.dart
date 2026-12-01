import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/database/app_database.dart';
import 'package:kym/app/theme/app_theme.dart';
import 'package:kym/modules/photos/domain/entities/order_photo.dart';
import 'package:kym/modules/photos/domain/services/photo_capture_service.dart';
import 'package:kym/modules/photos/domain/usecases/order_photo_usecases.dart';
import 'package:kym/modules/photos/infra/repositories/order_photo_repository_impl.dart';
import 'package:kym/modules/photos/presenter/controllers/order_photos_controller.dart';
import 'package:kym/modules/photos/presenter/widgets/order_photos_section.dart';
import 'package:kym/modules/scanner/domain/services/app_settings_service.dart';
import 'package:kym/modules/scanner/domain/usecases/open_app_settings.dart';
import 'package:kym/shared/presenter/widgets/kym_photo_grid.dart';

import 'photo_fakes.dart';

class _Settings implements AppSettingsService {
  int opened = 0;

  @override
  Future<bool> open() async {
    opened++;
    return true;
  }
}

/// O Drift emite fora do relógio falso do teste.
Future<void> settle(WidgetTester tester) async {
  // Arquivo e banco são E/S de verdade: alterna espera real e quadros, sem
  // pumpAndSettle no meio (o indicador da câmera gira até terminar).
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Future<void> _expectAccessible(WidgetTester tester) async {
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
}

void main() {
  late AppDatabase db;
  late Directory dir;
  late FakePhotoCaptureService capture;
  late OrderPhotoRepositoryImpl repository;
  late _Settings settings;
  var nextId = 0;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    dir = await Directory.systemTemp.createTemp('kym_photos_ui_');
    capture = FakePhotoCaptureService(dir);
    repository = OrderPhotoRepositoryImpl(db);
    settings = _Settings();
    nextId = 0;
    await db.storesDao.upsert(
      StoresCompanion.insert(id: 's1', name: 'Loja', qrToken: 'qr-s1'),
    );
    await db.equipmentsDao.upsert(
      EquipmentsCompanion.insert(
        id: 'e1',
        storeId: 's1',
        name: 'Freezer',
        qrToken: 'qr-e1',
      ),
    );
    await db.maintenanceOrdersDao.upsert(
      MaintenanceOrdersCompanion.insert(
        id: 'o1',
        equipmentId: 'e1',
        storeId: 's1',
        type: OrderType.preventiva,
      ),
    );
  });

  tearDown(() async {
    await db.close();
    try {
      await dir.delete(recursive: true);
    } on FileSystemException {
      // No Windows a imagem aberta pode segurar o arquivo; é pasta temporária.
    }
  });

  OrderPhotosController build({String? userId = 'tec'}) {
    final controller = OrderPhotosController(
      WatchOrderPhotos(repository),
      AddOrderPhoto(capture, repository, idGenerator: () => 'p${++nextId}'),
      RemoveOrderPhoto(capture, repository),
      RecoverLostOrderPhoto(capture, repository),
      OpenAppSettings(settings),
      userId: userId,
    );
    addTearDown(controller.dispose);
    return controller;
  }

  group('OrderPhotosController', () {
    test('tira fotos com o tipo escolhido e acompanha a lista', () async {
      final c = build()..load('o1');
      await pumpEventQueue();
      expect(c.kind, ServicePhotoKind.depois);

      c.selectKind(ServicePhotoKind.antes);
      expect(await c.add(), isTrue);
      await pumpEventQueue();

      expect(c.photos.single.kind, ServicePhotoKind.antes);
      expect(c.busy, isFalse);
      expect(c.canAdd, isTrue);
    });

    test('ocupado enquanto a câmera está aberta', () async {
      final gate = Completer<void>();
      final slow = _SlowCapture(capture, gate.future);
      final c = OrderPhotosController(
        WatchOrderPhotos(repository),
        AddOrderPhoto(slow, repository, idGenerator: () => 'slow'),
        RemoveOrderPhoto(slow, repository),
        RecoverLostOrderPhoto(slow, repository),
        OpenAppSettings(settings),
        userId: 'tec',
      )..load('o1');
      addTearDown(c.dispose);

      final pending = c.add();
      expect(c.busy, isTrue);
      expect(c.canAdd, isFalse);
      expect(await c.add(), isFalse, reason: 'não abre duas câmeras');

      gate.complete();
      expect(await pending, isTrue);
    });

    test('cancelar não mostra aviso', () async {
      final c = build()..load('o1');
      capture.cancelNext = true;

      expect(await c.add(), isFalse);
      expect(c.notice, isNull);
    });

    test('cada falha da câmera vira um aviso', () async {
      final c = build()..load('o1');
      final cases = {
        PhotoCaptureFailureType.permissionDenied:
            OrderPhotosNotice.permissionDenied,
        PhotoCaptureFailureType.noSpace: OrderPhotosNotice.noSpace,
        PhotoCaptureFailureType.unavailable:
            OrderPhotosNotice.cameraUnavailable,
        PhotoCaptureFailureType.unexpected: OrderPhotosNotice.captureFailed,
      };
      for (final MapEntry(key: type, value: notice) in cases.entries) {
        capture.nextError = PhotoCaptureFailure(type);
        await c.add();
        expect(c.notice, notice, reason: '$type');
      }

      capture.nextError = StateError('x');
      await c.add();
      expect(c.notice, OrderPhotosNotice.captureFailed);

      c.dismissNotice();
      expect(c.notice, isNull);
    });

    test('limite vira aviso e esconde o botão', () async {
      final c = build()..load('o1');
      for (var i = 0; i < maxPhotosPerOrder; i++) {
        await c.add();
      }
      await pumpEventQueue();
      expect(c.canAdd, isFalse);

      await repository.remove('p1');
      await pumpEventQueue();
      await c.add();
      await c.add();

      expect(c.notice, OrderPhotosNotice.limitReached);
    });

    test('excluir, foto enviada e falha ao excluir', () async {
      final c = build()..load('o1');
      await c.add();
      await c.add();
      await pumpEventQueue();

      expect(await c.remove(c.photos.first), isTrue);
      await pumpEventQueue();
      expect(c.photos, hasLength(1));

      await db.photosDao.markUploadStatus('p2', PhotoUploadStatus.uploaded);
      await pumpEventQueue();
      expect(await c.remove(c.photos.single), isFalse);
      expect(c.notice, OrderPhotosNotice.alreadyUploaded);

      await db.photosDao.deleteById('p2');
      await pumpEventQueue();
      expect(
        await c.remove(
          OrderPhoto(
            id: 'p2',
            orderId: 'o1',
            storagePath: 'x',
            kind: ServicePhotoKind.depois,
            takenAt: DateTime(2026),
            uploaded: false,
          ),
        ),
        isFalse,
      );
      expect(c.notice, OrderPhotosNotice.deleteFailed);
    });

    test('recupera a foto perdida desta ordem ao abrir', () async {
      final file = File('${dir.path}/lost.jpg')..writeAsBytesSync([1]);
      capture.lost = CapturedPhoto(
        request: const PhotoCaptureRequest(
          photoId: 'lost',
          orderId: 'o1',
          kind: ServicePhotoKind.antes,
        ),
        localPath: file.path,
      );

      final c = build()..load('o1');
      await pumpEventQueue(times: 30);

      expect(c.photos.single.id, 'lost');
    });

    test('sem usuário não tira nem recupera', () async {
      final c = build(userId: null)..load('o1');

      expect(await c.add(), isFalse);
      expect(capture.requests, isEmpty);
    });

    test('abre as configurações', () async {
      final c = build();

      await c.openSettings();

      expect(settings.opened, 1);
    });
  });

  group('OrderPhotosSection', () {
    /// Como `testWidgets`, com a árvore de semântica ligada (para achar pelos
    /// rótulos) e desligada antes do fim.
    void photoTest(String name, Future<void> Function(WidgetTester) body) {
      testWidgets(name, (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          await body(tester);
        } finally {
          semantics.dispose();
        }
      });
    }

    Future<OrderPhotosController> pump(
      WidgetTester tester, {
      bool enabled = true,
      double textScale = 1,
    }) async {
      final controller = build()..load('o1');
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  OrderPhotosSection(controller: controller, enabled: enabled),
                ],
              ),
            ),
          ),
        ),
      );
      await settle(tester);
      return controller;
    }

    photoTest('adicionar tira a foto e mostra a miniatura', (tester) async {
      await pump(tester);
      expect(find.text('Nenhuma foto ainda.'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Adicionar foto'));
      await settle(tester);

      expect(find.text('1 foto guardada no aparelho.'), findsOneWidget);
      expect(find.bySemanticsLabel('Foto 1 de 1, Depois'), findsOneWidget);
    });

    photoTest('o seletor muda o tipo para Antes', (tester) async {
      final c = await pump(tester);

      await tester.tap(find.text('Antes'));
      await tester.pumpAndSettle();

      expect(c.kind, ServicePhotoKind.antes);
    });

    photoTest('segurar a foto pede confirmação antes de excluir', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.bySemanticsLabel('Adicionar foto'));
      await settle(tester);

      await tester.longPress(find.bySemanticsLabel('Foto 1 de 1, Depois'));
      await tester.pumpAndSettle();
      expect(find.text('Excluir foto?'), findsOneWidget);

      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(find.text('1 foto guardada no aparelho.'), findsOneWidget);

      await tester.longPress(find.bySemanticsLabel('Foto 1 de 1, Depois'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Excluir'));
      await settle(tester);

      expect(find.text('Nenhuma foto ainda.'), findsOneWidget);
    });

    photoTest('tocar amplia; Excluir foto no visualizador também pede confirmação', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.bySemanticsLabel('Adicionar foto'));
      await settle(tester);

      await tester.tap(find.bySemanticsLabel('Foto 1 de 1, Depois'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);

      await tester.tap(find.text('Excluir foto'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Excluir'));
      await settle(tester);

      expect(find.text('Nenhuma foto ainda.'), findsOneWidget);
    });

    photoTest('foto já no servidor: segurar só avisa, sem confirmação', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.bySemanticsLabel('Adicionar foto'));
      await settle(tester);
      await tester.runAsync(() async {
        final [entry] = await db.outboxDao.listPending();
        await db.outboxDao.markDoneAndSynced(entry, DateTime(2026, 11, 28));
      });
      await settle(tester);

      await tester.longPress(find.bySemanticsLabel('Foto 1 de 1, Depois'));
      await settle(tester);

      expect(find.text('Excluir foto?'), findsNothing);
      expect(
        find.text(
          orderPhotosNoticeMessage(OrderPhotosNotice.alreadyUploaded),
        ),
        findsOneWidget,
      );
      expect(find.text('1 foto guardada no aparelho.'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Foto 1 de 1, Depois'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('Excluir foto'), findsNothing);
    });

    photoTest('câmera negada explica e abre as configurações', (
      tester,
    ) async {
      await pump(tester);
      capture.nextError = const PhotoCaptureFailure(
        PhotoCaptureFailureType.permissionDenied,
      );

      await tester.tap(find.bySemanticsLabel('Adicionar foto'));
      await settle(tester);

      expect(
        find.text(orderPhotosNoticeMessage(OrderPhotosNotice.permissionDenied)),
        findsOneWidget,
      );
      await tester.tap(find.text('Abrir configurações'));
      await tester.pump();
      expect(settings.opened, 1);
    });

    photoTest('somente leitura: sem câmera, seletor nem exclusão', (
      tester,
    ) async {
      await tester.runAsync(
        () => repository.add(
          OrderPhoto(
            id: 'ro',
            orderId: 'o1',
            storagePath: 'orders/o1/ro.jpg',
            kind: ServicePhotoKind.antes,
            takenAt: DateTime(2026),
            uploaded: false,
          ),
          createdBy: 'tec',
        ),
      );
      await pump(tester, enabled: false);

      expect(find.bySemanticsLabel('Adicionar foto'), findsNothing);
      expect(find.text('Depois'), findsNothing);
      await tester.tap(find.bySemanticsLabel('Foto 1 de 1, Antes'));
      await tester.pumpAndSettle();
      expect(find.text('Excluir foto'), findsNothing);
      expect(
        find.text('Arquivo da foto indisponível no aparelho.'),
        findsOneWidget,
      );
    });

    photoTest('cada aviso tem texto', (tester) async {
      for (final notice in OrderPhotosNotice.values) {
        expect(orderPhotosNoticeMessage(notice), isNotEmpty);
      }
      expect(photoKindLabel(ServicePhotoKind.chamado), 'Chamado');
    });

    photoTest('atende às guidelines e cabe com fonte a 200%', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.bySemanticsLabel('Adicionar foto'));
      await settle(tester);
      await _expectAccessible(tester);

      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pump(tester, textScale: 2);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('KymPhotoGrid sem ações mostra só as miniaturas', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(
          body: KymPhotoGrid(
            photos: [KymPhotoTile(path: null, label: 'Depois')],
          ),
        ),
      ),
    );

    expect(find.bySemanticsLabel('Foto 1 de 1, Depois'), findsOneWidget);
    expect(find.bySemanticsLabel('Adicionar foto'), findsNothing);
    semantics.dispose();
  });
}

class _SlowCapture implements PhotoCaptureService {
  _SlowCapture(this._inner, this._gate);

  final FakePhotoCaptureService _inner;
  final Future<void> _gate;

  @override
  Future<CapturedPhoto?> capture(PhotoCaptureRequest request) async {
    await _gate;
    return _inner.capture(request);
  }

  @override
  Future<CapturedPhoto?> recoverLost() async => null;

  @override
  Future<void> delete(String localPath) => _inner.delete(localPath);
}
