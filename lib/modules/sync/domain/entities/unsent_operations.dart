/// Operações que ainda não chegaram ao servidor, divididas por dono (B16).
///
/// O `SyncService` só envia o que é do usuário logado, então o que é de
/// outro usuário deste aparelho fica parado até ele entrar de novo.
class UnsentOperations {
  const UnsentOperations({this.own = 0, this.others = 0});

  /// Do usuário logado. Itens da fila sem dono contam aqui: quem estiver
  /// logado os envia. Foto sem dono também conta aqui, mas por outro motivo:
  /// o envio dos arquivos só sobe a foto que tem dono, e é do usuário logado
  /// que a baixada a deixa ao preencher o dono. Sem sessão, tudo é próprio.
  final int own;

  /// De outro usuário: só ele pode enviar, entrando de novo.
  final int others;

  bool get isEmpty => own == 0 && others == 0;

  @override
  bool operator ==(Object other) =>
      other is UnsentOperations && other.own == own && other.others == others;

  @override
  int get hashCode => Object.hash(own, others);

  @override
  String toString() => 'UnsentOperations(own: $own, others: $others)';
}
