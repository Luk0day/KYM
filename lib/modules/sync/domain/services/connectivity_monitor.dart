/// Se o aparelho tem Wi-Fi ou dados móveis. Não garante que a internet
/// funcione: quem confirma é a própria sincronização (erro de rede = offline).
abstract interface class ConnectivityMonitor {
  /// O estado atual e cada mudança dele, sem repetir valores seguidos.
  Stream<bool> watchOnline();
}
