import 'assignable_user.dart';

/// Quem pode ser atribuído e quem já está atribuído a uma loja.
class StoreAssignments {
  const StoreAssignments({
    required this.users,
    required this.assignedIds,
    this.failedIds = const {},
  });

  /// Técnicos e lojistas, por nome.
  final List<AssignableUser> users;

  /// Ids dos usuários atribuídos à loja, já contando as mudanças que ainda
  /// estão na fila de envio.
  final Set<String> assignedIds;

  /// Usuários cuja última alteração nesta loja esgotou as tentativas de envio
  /// e não vai subir sozinha. Em [assignedIds] eles aparecem como estão no
  /// servidor; salvar de novo substitui a alteração que falhou.
  final Set<String> failedIds;
}
