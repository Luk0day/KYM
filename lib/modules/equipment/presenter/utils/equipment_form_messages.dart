import '../../domain/entities/equipment_category.dart';
import '../../domain/rules/equipment_rules.dart';

const String equipmentFormNewTitle = 'Novo equipamento';
const String equipmentFormEditTitle = 'Editar equipamento';
const String equipmentFormSaveLabel = 'Salvar equipamento';
const String equipmentFormLoadError =
    'Não foi possível carregar o equipamento. Tente novamente.';
const String equipmentFormSaveError =
    'Não foi possível salvar o equipamento. Tente novamente.';
const String equipmentFormNotFound =
    'Equipamento ou loja não encontrado. Pode ter sido removido.';
const String equipmentSavedMessage =
    'Equipamento salvo. Ele sobe para a nuvem na próxima sincronização.';

String equipmentCategoryLabel(EquipmentCategory category) => switch (category) {
  EquipmentCategory.arCondicionado => 'Ar-condicionado',
  EquipmentCategory.refrigeracao => 'Refrigeração',
  EquipmentCategory.camaraFria => 'Câmara fria',
  EquipmentCategory.iluminacao => 'Iluminação',
  EquipmentCategory.eletrica => 'Elétrica',
  EquipmentCategory.ventilacao => 'Ventilação',
  EquipmentCategory.outros => 'Outros',
};

/// Rótulo da categoria gravada: o nome da lista fechada ou, para um valor
/// fora dela (texto livre antigo), o próprio texto.
String? storedCategoryLabel(String? stored) {
  final category = EquipmentCategory.fromStored(stored);
  if (category != null) return equipmentCategoryLabel(category);
  final trimmed = stored?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

String equipmentFieldErrorMessage(
  EquipmentField field,
  EquipmentFieldError error,
) => switch ((field, error)) {
  (EquipmentField.name, EquipmentFieldError.required) =>
    'Informe o nome do equipamento.',
  (EquipmentField.installedAt, EquipmentFieldError.inFuture) =>
    'A instalação não pode ser depois de hoje.',
  _ => 'Valor inválido.',
};
