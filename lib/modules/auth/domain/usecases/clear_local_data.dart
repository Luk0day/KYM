import '../services/local_data_cleaner.dart';

/// Limpa o banco local e os arquivos do usuário que saiu (B16).
class ClearLocalData {
  ClearLocalData(this._cleaner);

  final LocalDataCleaner _cleaner;

  Future<void> call() => _cleaner.clearAll();
}
