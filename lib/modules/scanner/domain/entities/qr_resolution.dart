/// Para onde o app vai depois de ler um QR do KYM.
sealed class QrDestination {
  const QrDestination();
}

/// Detalhes do equipamento (B28).
final class EquipmentDetailDestination extends QrDestination {
  const EquipmentDetailDestination(this.equipmentId);

  final String equipmentId;

  @override
  bool operator ==(Object other) =>
      other is EquipmentDetailDestination && other.equipmentId == equipmentId;

  @override
  int get hashCode => equipmentId.hashCode;
}

/// Detalhes da loja (B26).
final class StoreDetailDestination extends QrDestination {
  const StoreDetailDestination(this.storeId);

  final String storeId;

  @override
  bool operator ==(Object other) =>
      other is StoreDetailDestination && other.storeId == storeId;

  @override
  int get hashCode => storeId.hashCode;
}

/// Check-in ou check-out do técnico na loja (B33).
final class StoreVisitDestination extends QrDestination {
  const StoreVisitDestination(this.storeId);

  final String storeId;

  @override
  bool operator ==(Object other) =>
      other is StoreVisitDestination && other.storeId == storeId;

  @override
  int get hashCode => storeId.hashCode;
}

/// Por que o QR lido não leva a lugar nenhum.
enum QrRejection {
  /// QR de outro sistema (URL, texto qualquer).
  foreign,

  /// Começa como QR do KYM, mas está quebrado.
  malformed,

  /// QR do KYM numa versão que este app não conhece.
  unsupportedVersion,

  /// Não está no banco local nem depois de sincronizar: sem acesso ou removido.
  notFound,

  /// Não está no banco local e não foi possível sincronizar para conferir.
  notSynced,
}

/// Resultado de `ResolveQrCode`.
sealed class QrResolution {
  const QrResolution();
}

final class QrResolved extends QrResolution {
  const QrResolved(this.destination);

  final QrDestination destination;

  @override
  bool operator ==(Object other) =>
      other is QrResolved && other.destination == destination;

  @override
  int get hashCode => destination.hashCode;
}

final class QrRejected extends QrResolution {
  const QrRejected(this.reason);

  final QrRejection reason;

  @override
  bool operator ==(Object other) =>
      other is QrRejected && other.reason == reason;

  @override
  int get hashCode => reason.hashCode;
}
