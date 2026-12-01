import '../services/local_data_cleaner.dart';

/// Limpa o banco local e os arquivos do usuário que saiu (B16).
class ClearLocalData {
  ClearLocalData(this._cleaner);

  final LocalDataCleaner _cleaner;

  Future<void> call() => _cleaner.clearAll();

  /// A limpeza de um logout anterior não terminou: refaz antes de alguém
  /// entrar, para o próximo usuário não ver os dados do anterior.
  Future<void> resumePending() => _cleaner.clearIfPending();
}
