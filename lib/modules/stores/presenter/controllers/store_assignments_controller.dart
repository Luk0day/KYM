import '../../../../shared/domain/first_value.dart';

import 'package:flutter/foundation.dart';

import '../../../auth/domain/entities/user_role.dart';
import '../../../auth/presenter/controllers/session_controller.dart';
import '../../domain/entities/assignable_user.dart';
import '../../domain/errors/store_assignments_exception.dart';
import '../../domain/usecases/load_store_assignments.dart';
import '../../domain/usecases/save_store_assignments.dart';
import '../../domain/usecases/watch_store_detail.dart';

enum StoreAssignmentsStatus { loading, ready, offline, error, notFound }

/// Quem está atribuído a uma loja (B29). Funciona só online: a lista de
/// usuários vem direto do Supabase.
class StoreAssignmentsController extends ChangeNotifier {
  StoreAssignmentsController(
    this._watchStore,
    this._load,
    this._save,
    this._session,
  );

  final WatchStoreDetail _watchStore;
  final LoadStoreAssignments _load;
  final SaveStoreAssignments _save;
  final SessionController _session;

  StoreAssignmentsStatus _status = StoreAssignmentsStatus.loading;
  String? _storeId;
  String? _storeName;
  List<AssignableUser> _users = const [];
  Set<String> _assigned = const {};
  Set<String> _selected = {};
  Set<String> _failed = const {};
  bool _saving = false;
  bool _discarded = false;
  bool _saveFailed = false;
  bool _disposed = false;

  StoreAssignmentsStatus get status => _status;
  String? get storeName => _storeName;
  bool get isSaving => _saving;
  bool get saveFailed => _saveFailed;

  List<AssignableUser> usersWith(UserRole role) =>
      _users.where((u) => u.role == role).toList();

  bool isSelected(String userId) => _selected.contains(userId);

  /// A última alteração de [userId] nesta loja não subiu e não vai subir
  /// sozinha; a marcação mostra o que está no servidor.
  bool hasFailed(String userId) => _failed.contains(userId);

  /// Nomes de quem tem alteração que não subiu, na ordem da lista.
  List<String> get failedNames => [
    for (final u in _users)
      if (_failed.contains(u.id)) u.name.isEmpty ? 'Sem nome' : u.name,
  ];

  /// O último [save] só descartou alterações que não subiram.
  bool get discardedFailed => _discarded;

  bool get isDirty =>
      _status == StoreAssignmentsStatus.ready &&
      (_selected.length != _assigned.length ||
          !_selected.containsAll(_assigned));

  Future<void> load(String storeId) async {
    _storeId = storeId;
    // Chamado no initState: só avisa a tela quando volta de um erro.
    if (_status != StoreAssignmentsStatus.loading) {
      _status = StoreAssignmentsStatus.loading;
      _notify();
    }
    try {
      final store = await firstValue(_watchStore(storeId));
      if (store == null) {
        _status = StoreAssignmentsStatus.notFound;
        _notify();
        return;
      }
      _storeName = store.name;
      final result = await _load(storeId);
      _users = result.users;
      _assigned = {...result.assignedIds};
      _selected = {...result.assignedIds};
      _failed = {...result.failedIds};
      _status = StoreAssignmentsStatus.ready;
    } on StoreAssignmentsException catch (e) {
      _status = e.failure == StoreAssignmentsFailure.offline
          ? StoreAssignmentsStatus.offline
          : StoreAssignmentsStatus.error;
    } catch (_) {
      _status = StoreAssignmentsStatus.error;
    }
    _notify();
  }

  Future<void> retry() async {
    final id = _storeId;
    if (id != null) await load(id);
  }

  void toggle(String userId, bool selected) {
    if (_saving) return;
    if (selected) {
      _selected.add(userId);
    } else {
      _selected.remove(userId);
    }
    _notify();
  }

  /// Devolve quantas mudanças foram gravadas, ou `null` se falhou.
  Future<int?> save() async {
    final id = _storeId;
    final userId = _session.user?.id;
    if (id == null || userId == null || _saving) return null;
    _saving = true;
    _saveFailed = false;
    _discarded = false;
    _notify();
    try {
      final hadFailed = _failed.isNotEmpty;
      final changes = await _save(
        id,
        previous: _assigned,
        selected: _selected,
        actorId: userId,
        discardFailed: hadFailed,
      );
      _assigned = {..._selected};
      _failed = const {};
      _discarded = hadFailed && changes == 0;
      return changes;
    } catch (_) {
      _saveFailed = true;
      return null;
    } finally {
      _saving = false;
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
