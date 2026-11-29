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

    test('sem resposta, sessão, limite e servidor fora: falha de rede', () {
      for (final status in [
        null,
        'SocketException',
        'ClientException',
        '401',
        '408',
        '429',
        '500',
        '503',
      ]) {
        expect(
          classifyStorageError(storage(status)),
          isA<SyncNetworkException>(),
          reason: '$status',
        );
      }
    });

    test('recusas do servidor: erro com o código', () {
      for (final status in ['400', '403', '404', '409', '413']) {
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

    test('servidor fora do ar e demora viram falha de rede', () async {
      respond = (_) async => http.Response('{"message":"down"}', 503);
      await expectLater(upload(), throwsA(isA<SyncNetworkException>()));

      respond = (_) => Completer<http.Response>().future;
      await expectLater(upload(), throwsA(isA<SyncNetworkException>()));
    });
  });
}
