import 'dart:async';

/// Primeiro valor de [stream], sem esperar o cancelamento da assinatura.
///
/// O `Stream.first` só completa depois que o cancelamento termina, e o Drift
/// cancela suas consultas observadas com um timer. Para ler uma vez o que a
/// tela mostra (ex.: preencher um formulário), basta o primeiro valor.
Future<T> firstValue<T>(Stream<T> stream) {
  final completer = Completer<T>();
  late final StreamSubscription<T> subscription;
  subscription = stream.listen(
    (value) {
      if (completer.isCompleted) return;
      completer.complete(value);
      unawaited(subscription.cancel());
    },
    onError: (Object error, StackTrace stack) {
      if (completer.isCompleted) return;
      completer.completeError(error, stack);
      unawaited(subscription.cancel());
    },
    onDone: () {
      if (!completer.isCompleted) {
        completer.completeError(StateError('stream terminou sem valor'));
      }
    },
    cancelOnError: true,
  );
  return completer.future;
}
