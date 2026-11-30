import '../entities/visit.dart';

/// Grava no banco local e enfileira na outbox; a sincronização envia depois.
abstract interface class VisitRepository {
  /// Visita aberta do técnico, em qualquer loja.
  Future<Visit?> findOpen(String technicianId);

  Stream<Visit?> watchOpen(String technicianId);

  /// Abre uma visita na loja, numa transação só: encerra antes, com o mesmo
  /// horário, a que estiver aberta em outra loja. Se já houver uma aberta
  /// nesta loja, devolve essa, sem gravar nada.
  Future<Visit> checkIn({
    required String storeId,
    required String technicianId,
    required DateTime at,
  });

  /// Fecha a visita aberta [visit].
  Future<Visit> checkOut(Visit visit, DateTime at);
}
