import '../../../../shared/domain/qr_payload.dart';
import '../../../equipment/domain/entities/equipment.dart';
import '../../../stores/domain/entities/store.dart';

/// Etiqueta de QR Code: o texto gravado no QR e o que vai escrito ao lado.
class QrLabel {
  const QrLabel({
    required this.type,
    required this.name,
    required this.content,
    this.code,
  });

  /// O conteúdo vem sempre de [QrPayload.encode], nunca montado à mão.
  factory QrLabel.store(Store store) => QrLabel(
    type: QrTargetType.store,
    name: store.name,
    code: store.code,
    content: QrPayload(type: QrTargetType.store, token: store.qrToken).encode(),
  );

  /// O equipamento não tem código próprio: usa o número de série.
  factory QrLabel.equipment(Equipment equipment) => QrLabel(
    type: QrTargetType.equipment,
    name: equipment.name,
    code: equipment.serialNumber,
    content: QrPayload(
      type: QrTargetType.equipment,
      token: equipment.qrToken,
    ).encode(),
  );

  final QrTargetType type;
  final String name;
  final String? code;

  /// Texto gravado no QR Code.
  final String content;
}
