import '../entities/maintenance_order.dart';

/// Modelo de checklist de uma ordem: os itens copiados para
/// `checklist_items` quando o técnico inicia a ordem (B36). Depois de
/// copiados, mudar o modelo não altera ordens em andamento.
abstract interface class ChecklistTemplates {
  /// Descrições dos itens, na ordem em que aparecem.
  List<String> itemsFor({required OrderType type, String? equipmentCategory});
}

/// Modelo genérico, o mesmo para qualquer categoria.
///
/// TODO(B37): trocar pelos modelos por categoria de equipamento.
class GenericChecklistTemplates implements ChecklistTemplates {
  const GenericChecklistTemplates();

  static const List<String> preventive = [
    'Inspecionar o equipamento e anotar o estado inicial',
    'Limpar filtros e componentes',
    'Verificar conexões elétricas e fixações',
    'Testar o funcionamento após o serviço',
  ];

  static const List<String> corrective = [
    'Diagnosticar a falha',
    'Corrigir ou substituir a peça com defeito',
    'Testar o funcionamento após o reparo',
  ];

  @override
  List<String> itemsFor({required OrderType type, String? equipmentCategory}) =>
      switch (type) {
        OrderType.preventiva => preventive,
        OrderType.corretiva => corrective,
      };
}
