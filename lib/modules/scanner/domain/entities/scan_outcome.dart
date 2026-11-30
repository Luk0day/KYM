import 'qr_resolution.dart';

/// Resultado do tratamento de um código lido pela câmera.
sealed class ScanOutcome {
  const ScanOutcome();
}

/// Leitura vazia: não há nada a tratar e a câmera pode continuar.
final class ScanIgnored extends ScanOutcome {
  const ScanIgnored();
}

/// O tratamento falhou (por exemplo, erro no banco local); a câmera volta a
/// ler para uma nova tentativa.
final class ScanFailed extends ScanOutcome {
  const ScanFailed();
}

/// O código foi interpretado: leva a um destino ou foi recusado.
final class ScanResolved extends ScanOutcome {
  const ScanResolved(this.resolution);

  final QrResolution resolution;
}
