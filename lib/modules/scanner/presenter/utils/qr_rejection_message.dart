import '../../domain/entities/qr_resolution.dart';

String qrRejectionMessage(QrRejection reason) => switch (reason) {
  QrRejection.foreign => 'Este QR Code não é do KYM.',
  QrRejection.malformed =>
    'QR Code do KYM inválido. Confira se a etiqueta não está danificada.',
  QrRejection.unsupportedVersion =>
    'QR Code de uma versão mais nova do KYM. Atualize o app para ler.',
  QrRejection.notFound => 'Não encontrado ou sem acesso.',
  QrRejection.notSynced =>
    'Não encontrado ou sem acesso. Sincronize os dados com internet e '
        'tente de novo.',
};
