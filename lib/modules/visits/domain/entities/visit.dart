/// Visita do técnico a uma loja: do check-in ao check-out. Dart puro.
class Visit {
  const Visit({
    required this.id,
    required this.storeId,
    required this.technicianId,
    required this.checkedInAt,
    this.checkedOutAt,
  });

  final String id;
  final String storeId;
  final String technicianId;
  final DateTime checkedInAt;

  /// Nulo enquanto o técnico está em atendimento.
  final DateTime? checkedOutAt;

  bool get isOpen => checkedOutAt == null;

  @override
  bool operator ==(Object other) =>
      other is Visit &&
      other.id == id &&
      other.storeId == storeId &&
      other.technicianId == technicianId &&
      other.checkedInAt == checkedInAt &&
      other.checkedOutAt == checkedOutAt;

  @override
  int get hashCode =>
      Object.hash(id, storeId, technicianId, checkedInAt, checkedOutAt);
}
