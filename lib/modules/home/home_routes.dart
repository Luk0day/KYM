import '../auth/domain/entities/user_role_permissions.dart';
import '../scanner/scanner_routes.dart';

abstract final class HomeRoutes {
  static const String root = '/home';

  static const String painelPath = '/painel';
  static const String lojasPath = '/lojas';
  static const String agendaPath = '/agenda';
  static const String qrCodesPath = '/qr-codes';
  static const String perfilPath = '/perfil';
  static const String lojaPath = '/lojas/:id';
  static const String equipamentoPath = '/equipamentos/:id';
  static const String visitaCheckInPath = '/visitas/:id/check-in';
  static const String visitaCheckOutPath = '/visitas/:id/check-out';
  static const String registroPath = '/ordens/:id/registro';
  static const String assinaturaPath = '/ordens/:id/assinatura';
  static const String qrCodesLojaPath = '/qr-codes/:id';

  // Cadastro do gestor (B29), por cima da casca.
  static const String novaLojaPath = '/gestao/lojas/nova';
  static const String editarLojaPath = '/gestao/lojas/:id/editar';
  static const String atribuicoesPath = '/gestao/lojas/:id/atribuicoes';
  static const String novoEquipamentoPath =
      '/gestao/lojas/:id/equipamentos/novo';
  static const String editarEquipamentoPath = '/gestao/equipamentos/:id/editar';

  static const String painel = '$root$painelPath';
  static const String lojas = '$root$lojasPath';
  static const String agenda = '$root$agendaPath';
  static const String qrCodes = '$root$qrCodesPath';
  static const String perfil = '$root$perfilPath';

  /// Detalhe da loja, aberto por cima da casca (mesmo modelo do leitor de QR).
  static String loja(String id) => '$root/lojas/$id';

  /// Detalhe do equipamento por id. A B32 redireciona o QR para esta rota.
  static String equipamento(String id) => '$root/equipamentos/$id';

  /// Registro de manutenção da ordem (B36), por cima da casca.
  static String registro(String orderId) => '$root/ordens/$orderId/registro';

  /// Assinatura do responsável (B39), por cima do registro.
  static String assinatura(String orderId) =>
      '$root/ordens/$orderId/assinatura';

  static const String novaLoja = '$root$novaLojaPath';
  static String editarLoja(String id) => '$root/gestao/lojas/$id/editar';
  static String atribuicoes(String id) => '$root/gestao/lojas/$id/atribuicoes';
  static String novoEquipamento(String storeId) =>
      '$root/gestao/lojas/$storeId/equipamentos/novo';
  static String editarEquipamento(String id) =>
      '$root/gestao/equipamentos/$id/editar';

  /// QR Codes de uma loja (gestor), por cima da casca.
  static String qrCodesLoja(String id) => '$qrCodes/$id';

  /// Visita do técnico na loja [storeId] (B33), só pela leitura do QR: faz o
  /// check-in.
  static String visitaCheckIn(String storeId) =>
      '$root/visitas/$storeId/check-in';

  /// Check-out da visita aberta na loja [storeId] (B33). Nunca faz check-in.
  static String visitaCheckOut(String storeId) =>
      '$root/visitas/$storeId/check-out';

  static bool isVisita(String path) => path.startsWith('$root/visitas/');

  static String of(AppDestination destination) => switch (destination) {
    AppDestination.painel => painel,
    AppDestination.lojas => lojas,
    // O leitor abre em tela cheia, fora do shell.
    AppDestination.qr => ScannerRoutes.root,
    AppDestination.agenda => agenda,
    AppDestination.qrCodes => qrCodes,
    AppDestination.perfil => perfil,
  };

  /// Destino da aba que contém [path], inclusive rotas internas dela
  /// (ex.: /home/lojas/123). Devolve null fora das abas.
  /// A rota é a de uma aba da casca, e não uma tela por cima dela (o
  /// detalhe `/lojas/<id>` é da aba Lojas em [destinationOf], mas não é aba).
  static bool isTab(String path) =>
      AppDestination.values.any((destination) => of(destination) == path);

  static AppDestination? destinationOf(String path) {
    for (final destination in AppDestination.values) {
      final route = of(destination);
      if (path == route || path.startsWith('$route/')) return destination;
    }
    return null;
  }
}
