enum StoreAssignmentsFailure {
  /// Sem internet: a lista de usuários só existe no servidor.
  offline,

  /// O servidor recusou ou respondeu com erro.
  server,
}

/// Falha ao ler as atribuições, que funcionam só online.
class StoreAssignmentsException implements Exception {
  const StoreAssignmentsException(this.failure, [this.message]);

  final StoreAssignmentsFailure failure;
  final String? message;

  @override
  String toString() => 'StoreAssignmentsException(${failure.name}, $message)';
}
