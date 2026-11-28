import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kym/app/database/app_database.dart' as local;
import 'package:kym/app/sync/infra/outbox_mapper.dart';
import 'package:kym/modules/auth/domain/entities/user_role.dart';
import 'package:kym/modules/auth/infra/datasources/fake_auth_datasource.dart';
import 'package:kym/modules/stores/domain/entities/store_assignments.dart';
import 'package:kym/modules/stores/domain/errors/store_assignments_exception.dart';
import 'package:kym/modules/stores/domain/repositories/store_assignment_repository.dart';
import 'package:kym/modules/stores/domain/usecases/load_store_assignments.dart';
import 'package:kym/modules/stores/domain/usecases/save_store_assignments.dart';
import 'package:kym/modules/stores/external/datasources/supabase_store_assignment_datasource.dart';
import 'package:kym/modules/stores/infra/datasources/fake_store_assignment_datasource.dart';
import 'package:kym/modules/stores/infra/datasources/store_assignment_remote_datasource.dart';
import 'package:kym/modules/stores/infra/repositories/store_assignment_repository_impl.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _MockRepository extends Mock implements StoreAssignmentRepository {}

void main() {
  group('SaveStoreAssignments', () {
    late _MockRepository repository;

    setUp(() {
      repository = _MockRepository();
      when(
        () => repository.save(
          any(),
          added: any(named: 'added'),
          removed: any(named: 'removed'),
          actorId: any(named: 'actorId'),
        ),
      ).thenAnswer((_) async {});
    });

    test('grava só a diferença', () async {
      final changes = await SaveStoreAssignments(repository)(
        's1',
        previous: {'a', 'b'},
        selected: {'b', 'c'},
        actorId: 'g',
      );

      expect(changes, 2);
      verify(
        () => repository.save('s1', added: {'c'}, removed: {'a'}, actorId: 'g'),
      ).called(1);
    });

    test('sem mudança não grava nada', () async {
      final changes = await SaveStoreAssignments(repository)(
        's1',
        previous: {'a'},
        selected: {'a'},
        actorId: 'g',
      );

      expect(changes, 0);
      verifyNever(
        () => repository.save(
          any(),
          added: any(named: 'added'),
          removed: any(named: 'removed'),
          actorId: any(named: 'actorId'),
        ),
      );
    });

    test('LoadStoreAssignments repassa ao repositório', () async {
      const result = StoreAssignments(users: [], assignedIds: {});
      when(() => repository.load('s1')).thenAnswer((_) async => result);

      expect(await LoadStoreAssignments(repository)('s1'), same(result));
    });
  });

  group('StoreAssignmentRepositoryImpl', () {
    late local.AppDatabase db;
    late StoreAssignmentRepositoryImpl repository;

    setUp(() {
      db = local.AppDatabase.forTesting(NativeDatabase.memory());
      repository = StoreAssignmentRepositoryImpl(
        FakeStoreAssignmentDataSource(
          assignments: {
            's1': {FakeAuthDataSource.defaultAccounts.first.id},
          },
        ),
        db.outboxDao,
      );
    });

    tearDown(() => db.close());

    test(
      'lista técnicos e lojistas (sem gestor) e quem está atribuído',
      () async {
        final result = await repository.load('s1');

        expect(result.users.map((u) => u.role), [
          UserRole.lojista,
          UserRole.tecnico,
        ]);
        expect(result.assignedIds, {'fake-tecnico-id'});
        expect((await repository.load('s2')).assignedIds, isEmpty);
      },
    );

    test(
      'salvar enfileira inclusões e remoções com a chave composta',
      () async {
        await repository.save(
          's1',
          added: {'fake-lojista-id'},
          removed: {'fake-tecnico-id'},
          actorId: 'gestor',
        );

        final queue = await db.outboxDao.listPending();
        expect(queue.map((e) => e.operation), [
          local.OutboxOperation.insert,
          local.OutboxOperation.delete,
        ]);
        expect(queue.map((e) => e.entityId), [
          's1:fake-lojista-id',
          's1:fake-tecnico-id',
        ]);
        expect(queue.every((e) => e.userId == 'gestor'), isTrue);
        expect(jsonDecode(queue.first.payload), {
          'store_id': 's1',
          'user_id': 'fake-lojista-id',
        });
        final op = const OutboxMapper().toRemote(queue.first);
        expect(op.key, {'store_id': 's1', 'user_id': 'fake-lojista-id'});
      },
    );

    test('o que ainda não subiu vale por cima do servidor', () async {
      await repository.save(
        's1',
        added: {'fake-lojista-id'},
        removed: {'fake-tecnico-id'},
        actorId: 'g',
      );
      // Outra loja e item já enviado não entram na conta.
      await repository.save('s2', added: {'x'}, removed: {}, actorId: 'g');

      expect((await repository.load('s1')).assignedIds, {'fake-lojista-id'});

      for (final entry in await db.outboxDao.listPending()) {
        await db.outboxDao.markDone(entry.id);
      }
      expect((await repository.load('s1')).assignedIds, {'fake-tecnico-id'});
    });
  });

  group('SupabaseStoreAssignmentDataSource', () {
    late Future<http.Response> Function(http.Request) respond;
    late List<http.Request> requests;
    late SupabaseClient client;
    late StoreAssignmentRemoteDataSource dataSource;

    setUp(() {
      requests = [];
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
      dataSource = SupabaseStoreAssignmentDataSource(
        client,
        timeout: const Duration(milliseconds: 200),
      );
    });

    tearDown(() => client.dispose());

    http.Response json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

    test('lista técnicos e lojistas de profiles', () async {
      respond = (_) async => json([
        {'id': 'u1', 'full_name': ' Ana ', 'role': 'tecnico'},
        {'id': 'u2', 'full_name': null, 'role': 'lojista'},
        {'id': 'u3', 'full_name': 'Gestor', 'role': 'gestor'},
      ]);

      final users = await dataSource.listAssignableUsers();

      expect(users.map((u) => (u.id, u.name, u.role)), [
        ('u1', 'Ana', UserRole.tecnico),
        ('u2', '', UserRole.lojista),
      ]);
      final query = requests.single.url.queryParameters;
      expect(requests.single.url.path, '/rest/v1/profiles');
      expect(query['role'], 'in.("tecnico","lojista")');
      expect(query['order'], startsWith('full_name'));
    });

    test('lê os ids atribuídos à loja', () async {
      respond = (_) async => json([
        {'user_id': 'u1'},
        {'user_id': 'u2'},
      ]);

      expect(await dataSource.listAssignedUserIds('s1'), {'u1', 'u2'});
      expect(requests.single.url.path, '/rest/v1/store_assignments');
      expect(requests.single.url.queryParameters['store_id'], 'eq.s1');
    });

    test('sem internet vira falha offline', () async {
      respond = (_) async => throw const SocketException('sem rede');

      await expectLater(
        dataSource.listAssignableUsers(),
        throwsA(
          isA<StoreAssignmentsException>().having(
            (e) => e.failure,
            'failure',
            StoreAssignmentsFailure.offline,
          ),
        ),
      );
    });

    test('demora demais conta como offline', () async {
      respond = (_) => Completer<http.Response>().future;

      await expectLater(
        dataSource.listAssignedUserIds('s1'),
        throwsA(
          isA<StoreAssignmentsException>().having(
            (e) => e.failure,
            'failure',
            StoreAssignmentsFailure.offline,
          ),
        ),
      );
    });

    test('recusa do servidor vira falha do servidor', () async {
      respond = (_) async =>
          json({'code': '42501', 'message': 'permission denied'}, 403);

      await expectLater(
        dataSource.listAssignedUserIds('s1'),
        throwsA(
          isA<StoreAssignmentsException>()
              .having(
                (e) => e.failure,
                'failure',
                StoreAssignmentsFailure.server,
              )
              .having((e) => e.toString(), 'toString', contains('server')),
        ),
      );
    });
  });
}
