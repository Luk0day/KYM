import 'dart:async';

import 'sync_exception.dart';

/// Pedido de parada de uma rodada de sincronização (a pausa do logout, B16).
///
/// As chamadas de rede da rodada passam por [guard]. Quando a parada é pedida,
/// quem espera recebe [SyncPausedException] na hora, sem esperar a resposta do
/// servidor: um envio de foto lento não segura a saída. A resposta que chegar
/// depois é ignorada, então nada dela é gravado. Como a exceção é uma
/// [SyncNetworkException], a fila, a baixada e o envio dos arquivos já sabem
/// parar sem gastar tentativa.
class SyncCancellation {
  final _stopped = Completer<void>();

  bool get isCancelled => _stopped.isCompleted;

  void cancel() {
    if (!_stopped.isCompleted) _stopped.complete();
  }

  /// [call] ou, se a parada vier antes da resposta, [SyncPausedException].
  Future<T> guard<T>(Future<T> call) {
    if (isCancelled) {
      call.ignore();
      return Future.error(const SyncPausedException());
    }
    return Future.any([
      call,
      _stopped.future.then<T>((_) => throw const SyncPausedException()),
    ]);
  }
}
