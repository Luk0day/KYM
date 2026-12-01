/// Que tipo de registro teve a alteração local descartada.
enum ConflictSubject { order, store, equipment, photo, visit }

/// Aviso de uma alteração local descartada porque outra pessoa mudou o
/// registro antes (B22). Fica no indicador até o usuário tocar em "Entendi".
class SyncConflictNotice {
  const SyncConflictNotice({
    required this.id,
    required this.subject,
    required this.detectedAt,
    this.label,
  });

  final int id;
  final ConflictSubject subject;

  /// Como o registro aparece para o usuário (equipamento e loja da ordem).
  /// Nulo se ele não estava no aparelho.
  final String? label;
  final DateTime detectedAt;

  @override
  bool operator ==(Object other) =>
      other is SyncConflictNotice &&
      other.id == id &&
      other.subject == subject &&
      other.label == label &&
      other.detectedAt == detectedAt;

  @override
  int get hashCode => Object.hash(id, subject, label, detectedAt);
}
