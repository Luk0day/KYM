import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kym/app/sync/external/io_local_file_store.dart';
import 'package:kym/app/sync/external/supabase_remote_file_storage.dart';
import 'package:kym/app/sync/sync_exception.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('classifyStorageError', () {
    StorageException storage(String? status) =>
        StorageException('falhou', statusCode: status);

    test('sem conexão, sessão, limite e servidor fora: falha de rede', () {
      for (final status in [
        'SocketException',
        'ClientException',
        'HttpException',
        'HandshakeException',
        '401',
        '429',
        '500',
        '503',
      ]) {
        final error = classifyStorageError(storage(status));
        expect(error, isA<SyncNetworkException>(), reason: status);
        expect(error, isNot(isA<SyncTimeoutException>()), reason: status);
      }
    });

    test('prazo esgotado: tempo esgotado, que gasta tentativa', () {
      for (final status in ['TimeoutException', '408']) {
        expect(
          classifyStorageError(storage(status)),
          isA<SyncTimeoutException>(),
          reason: status,
        );
      }
      expect(
        classifyStorageError(TimeoutException('x')),
        isA<SyncTimeoutException>(),
      );
    });

    test('defeito sem resposta HTTP não é falha de rede', () {
      for (final status in [null, 'TypeError', 'FormatException']) {
        final error = classifyStorageError(storage(status));
        expect(error, isA<SyncServerException>(), reason: '$status');
        expect((error as SyncServerException).code, status);
      }
    });

    test('recusas do servidor: erro com o código', () {
      for (final status in ['400', '403', '404', '409', '413', '415']) {
        final error = classifyStorageError(storage(status));
        expect(error, isA<SyncServerException>(), reason: status);
        expect((error as SyncServerException).code, status);
      }
    });

    test('outros erros seguem a regra da fila', () {
      expect(
        classifyStorageError(const SocketException('x')),
        isA<SyncNetworkException>(),
      );
      expect(
        classifyStorageError(StateError('bug')),
        isA<SyncServerException>(),
      );
    });
  });

  group('IoLocalFileStore', () {
    late Directory dir;
    const store = IoLocalFileStore();

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('kym_files_');
    });

    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('lê, apaga e trata o arquivo ausente', () async {
      final path = '${dir.path}${Platform.pathSeparator}p1.jpg';
      await File(path).writeAsBytes([1, 2, 3]);

      expect(await store.read(path), Uint8List.fromList([1, 2, 3]));

      await store.delete(path);
      expect(await File(path).exists(), isFalse);
      expect(await store.read(path), isNull);
      await store.delete(path);
    });

    test('caminho relativo é resolvido na pasta de documentos', () async {
      // No iOS a pasta do app muda de lugar numa atualização: o banco guarda
      // o caminho relativo, e o arquivo é achado na pasta do momento.
      final relative = IoLocalFileStore(documents: () async => dir);
      await Directory('${dir.path}${Platform.pathSeparator}signatures')
          .create();
      final file = File(
        '${dir.path}${Platform.pathSeparator}signatures'
        '${Platform.pathSeparator}o1-1.png',
      );
      await file.writeAsBytes([7]);

      expect(await relative.read('signatures/o1-1.png'), [7]);

      await relative.delete('signatures/o1-1.png');
      expect(await file.exists(), isFalse);
    });
  });

  group('SupabaseRemoteFileStorage', () {
    late List<http.Request> requests;
    late Future<http.Response> Function(http.Request) respond;
    late SupabaseClient client;
    late SupabaseRemoteFileStorage storage;

    setUp(() {
      requests = [];
      respond = (_) async => http.Response('{"Key":"order-files/x"}', 200);
      client = SupabaseClient(
        'http://localhost:54321',
        'chave-publica',
        httpClient: MockClient((request) async {
          requests.add(request);
          final response = await respond(request);
          return http.Response.bytes(
            response.bodyBytes,
            response.statusCode,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      storage = SupabaseRemoteFileStorage(
        client,
        timeout: const Duration(milliseconds: 200),
      );
    });

    tearDown(() => client.dispose());

    Future<void> upload() => storage.upload(
          'orders/o1/p1.jpg',
          Uint8List.fromList([1, 2, 3]),
          contentType: 'image/jpeg',
        );

    test('envia para o bucket, no caminho da foto, substituindo', () async {
      await upload();

      final request = requests.single;
      expect(request.method, 'POST');
      expect(
        request.url.path,
        '/storage/v1/object/order-files/orders/o1/p1.jpg',
      );
      expect(request.headers['x-upsert'], 'true');
    });

    test('recusa do servidor vira erro com o código', () async {
      respond = (_) async => http.Response(
            '{"statusCode":"403","error":"Unauthorized",'
            '"message":"new row violates row-level security policy"}',
            403,
          );

      await expectLater(
        upload(),
        throwsA(
          isA<SyncServerException>().having((e) => e.code, 'code', '403'),
        ),
      );
    });

    test('servidor fora do ar vira falha de rede; demora, tempo esgotado',
        () async {
      respond = (_) async => http.Response('{"message":"down"}', 503);
      await expectLater(
        upload(),
        throwsA(
          allOf(
            isA<SyncNetworkException>(),
            isNot(isA<SyncTimeoutException>()),
          ),
        ),
      );

      respond = (_) => Completer<http.Response>().future;
      await expectLater(upload(), throwsA(isA<SyncTimeoutException>()));
    });

    test('arquivo grande recusado pelo limite do bucket', () async {
      respond = (_) async => http.Response(
            '{"statusCode":"413","error":"Payload too large",'
            '"message":"The object exceeded the maximum allowed size"}',
            413,
          );

      await expectLater(
        upload(),
        throwsA(
          isA<SyncServerException>().having((e) => e.code, 'code', '413'),
        ),
      );
    });

    test('o prazo cresce com o tamanho do arquivo', () {
      final slow = SupabaseRemoteFileStorage(
        client,
        timeout: const Duration(seconds: 60),
        minBytesPerSecond: 64 * 1024,
      );
      expect(slow.timeoutFor(0), const Duration(seconds: 60));
      expect(slow.timeoutFor(9 * 1024 * 1024), const Duration(seconds: 204));
    });
  });
}
