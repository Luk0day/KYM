import '../entities/store.dart';
import '../entities/store_draft.dart';

/// Cadastro e edição de lojas (B29). Toda gravação vai para o banco local e
/// para a outbox na mesma transação: a loja aparece na hora e sobe depois.
abstract class StoreWriteRepository {
  /// Se [code] já é de outra loja (sem diferenciar maiúsculas), ignorando a
  /// loja [exceptId].
  Future<bool> isCodeTaken(String code, {String? exceptId});

  /// Cria a loja com id e `qr_token` (uuid) gerados no aparelho, para os dois
  /// valerem também offline. [actorId] é o gestor que fez a operação.
  Future<Store> create(StoreDraft draft, {required String actorId});

  /// Lança [StateError] se a loja não existe no banco local.
  Future<Store> update(String id, StoreDraft draft, {required String actorId});

  /// Lojas não são excluídas, para preservar o histórico: desativada, some
  /// para técnicos e lojistas.
  Future<void> setActive(String id, bool active, {required String actorId});
}
