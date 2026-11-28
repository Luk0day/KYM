import '../../../auth/infra/datasources/fake_auth_datasource.dart';
import '../../domain/entities/assignable_user.dart';
import 'store_assignment_remote_datasource.dart';

/// Modo fake (sem Supabase): os usuários são as contas do
/// `FakeAuthDataSource`, e nenhuma loja começa com atribuição. O que o gestor
/// salva fica na outbox, que o repositório aplica por cima.
class FakeStoreAssignmentDataSource implements StoreAssignmentRemoteDataSource {
  FakeStoreAssignmentDataSource({
    this._accounts = FakeAuthDataSource.defaultAccounts,
    Map<String, Set<String>>? assignments,
  }) : _assignments = assignments ?? {};

  final List<FakeAuthAccount> _accounts;
  final Map<String, Set<String>> _assignments;

  @override
  Future<List<AssignableUser>> listAssignableUsers() async {
    final users = [
      for (final account in _accounts)
        if (assignableRoleFrom(account.role) case final role?)
          AssignableUser(
            id: account.id,
            name: account.displayName ?? account.email,
            role: role,
          ),
    ]..sort((a, b) => a.name.compareTo(b.name));
    return users;
  }

  @override
  Future<Set<String>> listAssignedUserIds(String storeId) async => {
    ...?_assignments[storeId],
  };
}
