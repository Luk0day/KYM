import '../../../auth/domain/entities/user_role.dart';
import '../entities/maintenance_order.dart';
import '../entities/maintenance_record.dart';

/// Por que o registro abre só para leitura.
enum ReadOnlyReason {
  /// A ordem é de outro técnico (ou de ninguém).
  notAssignee,

  /// Gestor e lojista só acompanham; quem registra é o técnico.
  notTechnician,

  /// Concluída ou cancelada: a ordem é final.
  closed,

  /// O responsável já assinou (B39): a assinatura aprova o resumo que ele
  /// viu, então o registro não muda mais. Enquanto ela não subiu, o técnico
  /// pode descartá-la para corrigir e coletar de novo. Não vem de
  /// [MaintenanceRecordRules.readOnlyReason]: quem mostra o registro junta a
  /// assinatura.
  signed,
}

/// O que ainda falta para concluir a ordem.
enum CompletionRequirement {
  /// Marcar todo o checklist ou explicar nas observações o que não se aplica.
  checklistOrNotes,

  /// Ao menos uma foto do serviço.
  photo,
}

/// Regras do registro de manutenção (B36).
abstract final class MaintenanceRecordRules {
  static const Set<OrderStatus> _closed = {
    OrderStatus.concluida,
    OrderStatus.cancelada,
  };

  /// `null` se [userId] pode registrar a ordem.
  static ReadOnlyReason? readOnlyReason(
    MaintenanceOrder order, {
    required String? userId,
    required UserRole? role,
  }) {
    if (_closed.contains(order.status)) return ReadOnlyReason.closed;
    if (role != UserRole.tecnico) return ReadOnlyReason.notTechnician;
    if (userId == null || order.assignedTo != userId) {
      return ReadOnlyReason.notAssignee;
    }
    return null;
  }

  /// Ainda não começou: abrir o registro passa a ordem para em andamento.
  static bool needsStart(MaintenanceOrder order) =>
      order.status == OrderStatus.aberta ||
      order.status == OrderStatus.agendada;

  /// O que falta para o botão de concluir. Regras recomendadas na B40: o
  /// checklist pode ficar incompleto se houver observação, e a ordem precisa
  /// de ao menos uma foto. A assinatura vem depois do botão (B39).
  ///
  /// TODO(B40): mover para `OrderCompletionRules` quando a conclusão existir.
  ///
  /// [currentNotes] é o texto que está no campo, ainda não salvo no rascunho.
  static List<CompletionRequirement> missingForCompletion(
    MaintenanceRecord record, {
    String? currentNotes,
  }) {
    final hasNotes = currentNotes == null
        ? record.hasNotes
        : currentNotes.trim().isNotEmpty;
    return [
      if (!record.checklistComplete && !hasNotes)
        CompletionRequirement.checklistOrNotes,
      if (record.photoCount == 0) CompletionRequirement.photo,
    ];
  }
}
