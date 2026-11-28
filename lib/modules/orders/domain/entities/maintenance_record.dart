import 'checklist_item.dart';
import 'maintenance_order.dart';

/// Tudo o que a tela de registro de manutenção (B36) mostra, lido do banco
/// local: a ordem com o equipamento e a loja, o checklist e as fotos.
class MaintenanceRecord {
  const MaintenanceRecord({
    required this.order,
    required this.equipmentName,
    required this.storeName,
    required this.checklist,
    required this.photoCount,
    this.equipmentCategory,
  });

  final MaintenanceOrder order;
  final String equipmentName;

  /// Categoria do equipamento, que escolhe o modelo do checklist (B37).
  final String? equipmentCategory;
  final String storeName;
  final List<ChecklistItem> checklist;
  final int photoCount;

  int get doneCount => checklist.where((i) => i.done).length;

  bool get checklistComplete =>
      checklist.isNotEmpty && doneCount == checklist.length;

  bool get hasNotes => order.notes?.trim().isNotEmpty ?? false;
}
