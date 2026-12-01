import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kym/modules/stores/external/datasources/supabase_store_code_datasource.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late List<http.Request> requests;
  late Object body;
  late SupabaseClient client;
  late SupabaseStoreCodeDataSource dataSource;

  setUp(() {
    requests = [];
    body = [];
    client = SupabaseClient(
      'http://localhost:54321',
      'chave-publica',
      httpClient: MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode(body),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    dataSource = SupabaseStoreCodeDataSource(client);
  });

  tearDown(() => client.dispose());

  test('procura o código sem diferenciar maiúsculas', () async {
    body = [
      {'id': 's9'},
    ];

    expect(await dataSource.isCodeTaken('LJ-1'), isTrue);

    final query = requests.single.url.queryParameters;
    expect(requests.single.url.path, endsWith('/stores'));
    expect(query['code'], 'ilike.LJ-1');
    expect(query['limit'], '1');
    expect(query.containsKey('id'), isFalse);
  });

  test('na edição ignora a própria loja', () async {
    expect(await dataSource.isCodeTaken('LJ-1', exceptId: 's1'), isFalse);

    expect(requests.single.url.queryParameters['id'], 'neq.s1');
  });

  test('curingas do LIKE são comparados literalmente', () {
    expect(escapeLikePattern('LJ_1%'), r'LJ\_1\%');
    expect(escapeLikePattern(r'A\B'), r'A\\B');
    expect(escapeLikePattern('LJ-001'), 'LJ-001');
  });
}
