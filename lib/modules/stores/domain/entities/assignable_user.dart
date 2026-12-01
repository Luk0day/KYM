import '../../../auth/domain/entities/user_role.dart';

/// Técnico ou lojista que pode ser atribuído a uma loja (B29).
class AssignableUser {
  const AssignableUser({
    required this.id,
    required this.name,
    required this.role,
  });

  final String id;

  /// Nome do perfil; pode vir vazio do cadastro.
  final String name;
  final UserRole role;
}
