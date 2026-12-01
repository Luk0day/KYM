/// Operações que ainda não chegaram ao servidor, divididas por dono (B16).
///
/// O `SyncService` só envia o que é do usuário logado, então o que é de
/// outro usuário deste aparelho fica parado até ele entrar de novo.
class UnsentOperations {
  const UnsentOperations({this.own = 0, this.others = 0, this.refused = 0});

  /// Do usuário logado. Itens da fila sem dono contam aqui: quem estiver
  /// logado os envia. Foto sem dono também conta aqui, mas por outro motivo:
  /// o envio dos arquivos só sobe a foto que tem dono, e é do usuário logado
  /// que a baixada a deixa ao preencher o dono. Sem sessão, tudo é próprio.
  final int own;

  /// De outro usuário: só ele pode enviar, entrando de novo.
  final int others;

  /// Das [own], as que o servidor recusou (ou foto sem dono, que o envio não
  /// sobe). Não é questão de conexão: a mensagem não manda conferir a rede.
  final int refused;

  /// Das [own], as que só esperam conexão.
  int get waiting => own - refused;

  bool get isEmpty => own == 0 && others == 0;

  @override
  bool operator ==(Object other) =>
      other is UnsentOperations &&
      other.own == own &&
      other.others == others &&
      other.refused == refused;

  @override
  int get hashCode => Object.hash(own, others, refused);

  @override
  String toString() =>
      'UnsentOperations(own: $own, others: $others, refused: $refused)';
}
