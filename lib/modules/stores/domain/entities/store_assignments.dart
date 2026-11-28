import 'assignable_user.dart';

/// Quem pode ser atribuído e quem já está atribuído a uma loja.
class StoreAssignments {
  const StoreAssignments({required this.users, required this.assignedIds});

  /// Técnicos e lojistas, por nome.
  final List<AssignableUser> users;

  /// Ids dos usuários atribuídos à loja, já contando as mudanças que ainda
  /// estão na fila de envio.
  final Set<String> assignedIds;
}
