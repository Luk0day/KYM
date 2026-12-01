import '../../../auth/domain/entities/user_role.dart';
import '../../domain/entities/assignable_user.dart';

/// Leitura online das atribuições (B29): `profiles` e `store_assignments` só
/// existem no Supabase, e a RLS libera as duas tabelas ao gestor.
///
/// As implementações lançam `StoreAssignmentsException`.
abstract interface class StoreAssignmentRemoteDataSource {
  /// Técnicos e lojistas, por nome.
  Future<List<AssignableUser>> listAssignableUsers();

  /// Ids de quem está atribuído à loja no servidor.
  Future<Set<String>> listAssignedUserIds(String storeId);
}

/// Perfis que podem ser atribuídos a uma loja (o gestor já vê todas).
const List<UserRole> assignableRoles = [UserRole.tecnico, UserRole.lojista];

/// Papel vindo de `profiles.role`; `null` para o gestor ou valor desconhecido.
UserRole? assignableRoleFrom(Object? value) {
  for (final role in assignableRoles) {
    if (role.name == value) return role;
  }
  return null;
}
