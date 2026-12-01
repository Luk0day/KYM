import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kym/modules/technicians/domain/entities/technician.dart';
import 'package:kym/modules/technicians/domain/errors/technician_failure.dart';
import 'package:kym/modules/technicians/domain/repositories/technician_repository.dart';
import 'package:kym/modules/technicians/domain/usecases/list_store_technicians.dart';
import 'package:kym/modules/technicians/external/datasources/supabase_technician_datasource.dart';
import 'package:kym/modules/technicians/infra/datasources/fake_technician_datasource.dart';
import 'package:kym/modules/technicians/infra/datasources/technician_datasource.dart';
import 'package:kym/modules/technicians/infra/repositories/technician_repository_impl.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class MockTechnicianRepository extends Mock implements TechnicianRepository {}

class MockTechnicianDataSource extends Mock implements TechnicianDataSource {}

Matcher isTechnicianFailure(TechnicianFailureType type) =>
    isA<TechnicianFailure>().having((failure) => failure.type, 'type', type);

void main() {
  group('ListStoreTechnicians', () {
    test('devolve em ordem alfabética, sem diferenciar maiúsculas', () async {
      final repository = MockTechnicianRepository();
      when(() => repository.listByStore('loja-1')).thenAnswer(
        (_) async => const [
          Technician(id: '3', name: 'carla'),
          Technician(id: '1', name: 'Bruno'),
          Technician(id: '2', name: 'Ana'),
        ],
      );

      final technicians = await ListStoreTechnicians(repository)('loja-1');

      expect(technicians.map((t) => t.name), ['Ana', 'Bruno', 'carla']);
    });

    test('repassa a falha da consulta', () async {
      final repository = MockTechnicianRepository();
      when(() => repository.listByStore(any()))
          .thenThrow(const TechnicianFailure(TechnicianFailureType.network));

      await expectLater(
        ListStoreTechnicians(repository)('loja-1'),
        throwsA(isTechnicianFailure(TechnicianFailureType.network)),
      );
    });
  });

  group('TechnicianRepositoryImpl', () {
    late MockTechnicianDataSource dataSource;
    late TechnicianRepositoryImpl repository;

    setUp(() {
      dataSource = MockTechnicianDataSource();
      repository = TechnicianRepositoryImpl(dataSource);
    });

    test('converte as linhas de profiles em técnicos', () async {
      when(() => dataSource.fetchByStore('loja-1')).thenAnswer(
        (_) async => [
          {'id': 'tec-1', 'full_name': ' Lucas Gomes '},
          {'id': 'tec-2', 'full_name': ''},
          {'id': 'tec-3', 'full_name': null},
        ],
      );

      expect(await repository.listByStore('loja-1'), const [
        Technician(id: 'tec-1', name: 'Lucas Gomes'),
        Technician(id: 'tec-2', name: 'Técnico sem nome'),
        Technician(id: 'tec-3', name: 'Técnico sem nome'),
      ]);
    });

    test('loja sem técnicos devolve lista vazia', () async {
      when(() => dataSource.fetchByStore(any())).thenAnswer((_) async => []);

      expect(await repository.listByStore('loja-1'), isEmpty);
    });

    test('mantém a falha de rede ou do servidor', () async {
      when(() => dataSource.fetchByStore(any()))
          .thenThrow(const TechnicianFailure(TechnicianFailureType.server));

      await expectLater(
        repository.listByStore('loja-1'),
        throwsA(isTechnicianFailure(TechnicianFailureType.server)),
      );
    });

    test('linha sem id vira falha inesperada', () async {
      when(() => dataSource.fetchByStore(any())).thenAnswer(
        (_) async => [
          {'full_name': 'Sem id'},
        ],
      );

      await expectLater(
        repository.listByStore('loja-1'),
        throwsA(isTechnicianFailure(TechnicianFailureType.unexpected)),
      );
    });

    test('qualquer outro erro vira falha inesperada', () async {
      when(() => dataSource.fetchByStore(any())).thenThrow(StateError('x'));

      await expectLater(
        repository.listByStore('loja-1'),
        throwsA(isTechnicianFailure(TechnicianFailureType.unexpected)),
      );
    });
  });

  test('o modo fake oferece o técnico de teste em qualquer loja', () async {
    final technicians = await TechnicianRepositoryImpl(
      const FakeTechnicianDataSource(),
    ).listByStore('qualquer');

    expect(technicians, const [
      Technician(id: 'fake-tecnico-id', name: 'Técnico Teste'),
    ]);
  });

  test('a falha descreve o tipo', () {
    expect(
      const TechnicianFailure(TechnicianFailureType.network).toString(),
      'TechnicianFailure: network',
    );
  });

  group('SupabaseTechnicianDataSource', () {
    late List<http.Request> requests;
    late Future<http.Response> Function(http.Request) respond;
    late SupabaseClient client;
    late SupabaseTechnicianDataSource dataSource;

    http.Response jsonResponse(Object body, int status) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

    setUp(() {
      requests = [];
      respond = (_) async => jsonResponse([], 200);
      client = SupabaseClient(
        'http://localhost:54321',
        'chave-publica',
        httpClient: MockClient((request) async {
          requests.add(request);
          final response = await respond(request);
          return http.Response.bytes(
            response.bodyBytes,
            response.statusCode,
            headers: response.headers,
            request: request,
          );
        }),
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      dataSource = SupabaseTechnicianDataSource(
        client,
        timeout: const Duration(milliseconds: 200),
      );
    });

    tearDown(() => client.dispose());

    test('lê os técnicos atribuídos à loja pelo store_assignments', () async {
      respond = (_) async => jsonResponse([
        {
          'profiles': {
            'id': 'tec-1',
            'full_name': 'Lucas Gomes',
            'role': 'tecnico',
          },
        },
        {'profiles': null},
      ], 200);

      final rows = await dataSource.fetchByStore('loja-1');

      expect(rows, [
        {'id': 'tec-1', 'full_name': 'Lucas Gomes', 'role': 'tecnico'},
      ]);
      final query = requests.single.url;
      expect(query.path, '/rest/v1/store_assignments');
      expect(
        query.queryParameters['select'],
        'profiles!inner(id,full_name,role)',
      );
      expect(query.queryParameters['store_id'], 'eq.loja-1');
      expect(query.queryParameters['profiles.role'], 'eq.tecnico');
    });

    test('erro do servidor vira falha de servidor', () async {
      respond = (_) async =>
          jsonResponse({'code': '42501', 'message': 'permission denied'}, 403);

      await expectLater(
        dataSource.fetchByStore('loja-1'),
        throwsA(isTechnicianFailure(TechnicianFailureType.server)),
      );
    });

    test('sem internet vira falha de rede', () async {
      respond = (_) async => throw const SocketException('sem rede');

      await expectLater(
        dataSource.fetchByStore('loja-1'),
        throwsA(isTechnicianFailure(TechnicianFailureType.network)),
      );
    });

    test('falha do cliente http vira falha de rede', () async {
      respond = (_) async => throw http.ClientException('conexão fechada');

      await expectLater(
        dataSource.fetchByStore('loja-1'),
        throwsA(isTechnicianFailure(TechnicianFailureType.network)),
      );
    });

    test('sem resposta no prazo vira falha de rede', () async {
      respond = (_) => Completer<http.Response>().future;

      await expectLater(
        dataSource.fetchByStore('loja-1'),
        throwsA(isTechnicianFailure(TechnicianFailureType.network)),
      );
    });
  });
}
