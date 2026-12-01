import '../../domain/entities/technician.dart';

abstract final class TechnicianModel {
  /// Linha de `profiles` (`id`, `full_name`). Nome vazio vira "Técnico sem
  /// nome" para o seletor não mostrar uma opção em branco.
  static Technician fromProfile(Map<String, dynamic> row) {
    final id = row['id'];
    if (id is! String || id.isEmpty) {
      throw const FormatException('perfil sem id');
    }
    final name = (row['full_name'] as String?)?.trim() ?? '';
    return Technician(id: id, name: name.isEmpty ? 'Técnico sem nome' : name);
  }
}
