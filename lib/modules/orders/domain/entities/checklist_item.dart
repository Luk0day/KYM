/// Item do checklist de uma ordem (B36). Só marcado ou não marcado.
class ChecklistItem {
  const ChecklistItem({
    required this.id,
    required this.orderId,
    required this.description,
    required this.done,
    required this.position,
  });

  final String id;
  final String orderId;
  final String description;
  final bool done;

  /// Ordem do item no modelo.
  final int position;
}
