import '../../../stores/domain/utils/text_normalizer.dart';

/// Lista fechada de categorias de equipamento (B29), a mesma que os modelos
/// de checklist da B37 vão usar. O banco guarda [code].
enum EquipmentCategory {
  arCondicionado('ar_condicionado', ['climatizacao', 'ar-condicionado']),
  refrigeracao('refrigeracao', []),
  camaraFria('camara_fria', ['camara fria']),
  iluminacao('iluminacao', []),
  eletrica('eletrica', []),
  ventilacao('ventilacao', ['exaustao']),
  outros('outros', ['outro']);

  const EquipmentCategory(this.code, this._aliases);

  /// Valor gravado em `equipment.category`.
  final String code;

  /// Nomes antigos (texto livre do seed e do painel), já normalizados.
  final List<String> _aliases;

  /// Reconhece o código e os nomes antigos ("Climatização", "Refrigeração"),
  /// sem diferenciar acentos nem maiúsculas. `null` se vazio ou desconhecido.
  static EquipmentCategory? fromStored(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    final normalized = TextNormalizer.normalize(value);
    for (final category in values) {
      if (category.code == normalized ||
          category.code.replaceAll('_', ' ') == normalized ||
          category._aliases.contains(normalized)) {
        return category;
      }
    }
    return null;
  }
}
