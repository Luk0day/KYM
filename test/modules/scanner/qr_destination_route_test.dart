import 'package:flutter_test/flutter_test.dart';
import 'package:kym/modules/home/home_routes.dart';
import 'package:kym/modules/scanner/domain/entities/qr_resolution.dart';
import 'package:kym/modules/scanner/presenter/navigation/qr_destination_route.dart';
import 'package:kym/modules/scanner/presenter/utils/qr_rejection_message.dart';

void main() {
  test('equipamento abre o detalhe do equipamento', () {
    expect(
      qrDestinationRoute(const EquipmentDetailDestination('e1')),
      HomeRoutes.equipamento('e1'),
    );
  });

  test('loja abre o detalhe da loja', () {
    expect(
      qrDestinationRoute(const StoreDetailDestination('s1')),
      HomeRoutes.loja('s1'),
    );
  });

  test('check-in abre o detalhe da loja enquanto a B33 não existe', () {
    expect(
      qrDestinationRoute(const StoreVisitDestination('s1')),
      HomeRoutes.loja('s1'),
    );
  });

  test('todo motivo de recusa tem mensagem', () {
    for (final reason in QrRejection.values) {
      expect(qrRejectionMessage(reason), isNotEmpty, reason: '$reason');
    }
    expect(
      qrRejectionMessage(QrRejection.notFound),
      'Não encontrado ou sem acesso.',
    );
  });
}
