import 'equipment_category.dart';
import 'equipment_status.dart';

/// Dados do formulário de equipamento (B29), antes de validar e salvar.
class EquipmentDraft {
  const EquipmentDraft({
    required this.storeId,
    required this.name,
    this.category,
    this.brand,
    this.model,
    this.serialNumber,
    this.installedAt,
    this.status = EquipmentStatus.operando,
    this.notes,
  });

  final String storeId;
  final String name;
  final EquipmentCategory? category;
  final String? brand;
  final String? model;
  final String? serialNumber;

  /// Só a data conta (no Postgres a coluna é `date`).
  final DateTime? installedAt;
  final EquipmentStatus status;
  final String? notes;

  EquipmentDraft normalized() {
    final date = installedAt;
    return EquipmentDraft(
      storeId: storeId,
      name: name.trim(),
      category: category,
      brand: _clean(brand),
      model: _clean(model),
      serialNumber: _clean(serialNumber),
      installedAt: date == null
          ? null
          : DateTime(date.year, date.month, date.day),
      status: status,
      notes: _clean(notes),
    );
  }

  static String? _clean(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }
}
