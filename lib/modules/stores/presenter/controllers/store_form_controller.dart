import '../../../../shared/domain/first_value.dart';

import 'package:flutter/widgets.dart';

import '../../../auth/presenter/controllers/session_controller.dart';
import '../../domain/entities/store.dart';
import '../../domain/entities/store_draft.dart';
import '../../domain/errors/store_validation_exception.dart';
import '../../domain/rules/store_rules.dart';
import '../../domain/usecases/save_store.dart';
import '../../domain/usecases/set_store_active.dart';
import '../../domain/usecases/watch_store_code_rejected.dart';
import '../../domain/usecases/watch_store_detail.dart';
import '../utils/store_form_messages.dart';

enum StoreFormStatus { loading, ready, notFound, error }

/// Formulário de loja (B29): cria sem id, edita com id.
class StoreFormController extends ChangeNotifier {
  StoreFormController(
    this._watchStore,
    this._saveStore,
    this._setStoreActive,
    this._session,
    this._watchCodeRejected,
  ) {
    for (final field in _fields) {
      field.addListener(_onEdited);
    }
  }

  final WatchStoreDetail _watchStore;
  final SaveStore _saveStore;
  final SetStoreActive _setStoreActive;
  final SessionController _session;
  final WatchStoreCodeRejected _watchCodeRejected;

  final name = TextEditingController();
  final code = TextEditingController();
  final address = TextEditingController();
  final city = TextEditingController();
  final latitude = TextEditingController();
  final longitude = TextEditingController();

  List<TextEditingController> get _fields => [
    name,
    code,
    address,
    city,
    latitude,
    longitude,
  ];

  StoreFormStatus _status = StoreFormStatus.loading;
  String? _id;
  Store? _store;
  List<String> _initial = const [];
  Map<StoreField, String> _errors = const {};
  String? _saveError;
  bool _saving = false;
  bool _changingActive = false;
  bool _disposed = false;

  /// Preenchendo os campos por código: não é edição da pessoa.
  bool _filling = false;

  StoreFormStatus get status => _status;
  bool get isEditing => _id != null;
  Store? get store => _store;
  Map<StoreField, String> get errors => _errors;
  String? get saveError => _saveError;
  bool get isSaving => _saving;
  bool get isChangingActive => _changingActive;

  bool get isDirty {
    final current = _fields.map((f) => f.text).toList();
    for (var i = 0; i < current.length; i++) {
      if (current[i] != _initial[i]) return true;
    }
    return false;
  }

  /// Sem [id], o formulário começa vazio. Chamado no `initState`: não avisa
  /// a tela antes do primeiro `await`.
  Future<void> load(String? id) async {
    _id = id;
    if (id == null) {
      _fill(null);
      _status = StoreFormStatus.ready;
      return;
    }
    _setLoading();
    try {
      final store = await firstValue(_watchStore(id));
      _store = store;
      if (store == null) {
        _status = StoreFormStatus.notFound;
      } else {
        _fill(store);
        // O servidor recusou o código: o campo já abre apontando o problema.
        if (await firstValue(_watchCodeRejected(id))) {
          _errors = const {StoreField.code: storeCodeRejectedByServer};
        }
        _status = StoreFormStatus.ready;
      }
    } catch (_) {
      _status = StoreFormStatus.error;
    }
    _notify();
  }

  Future<void> retry() => load(_id);

  /// Devolve a loja salva, ou `null` se algum campo não passou ou a gravação
  /// falhou (o motivo fica em [errors] ou [saveError]).
  Future<Store?> save() async {
    if (_saving) return null;
    final userId = _session.user?.id;
    if (userId == null) return null;

    final lat = parseCoordinate(latitude.text);
    final lng = parseCoordinate(longitude.text);
    final parseErrors = <StoreField, String>{
      if (lat != null && lat.isNaN) StoreField.latitude: storeInvalidNumber,
      if (lng != null && lng.isNaN) StoreField.longitude: storeInvalidNumber,
    };
    _saveError = null;
    if (parseErrors.isNotEmpty) {
      _errors = parseErrors;
      _notify();
      return null;
    }

    _saving = true;
    _errors = const {};
    _notify();
    try {
      final saved = await _saveStore(
        StoreDraft(
          name: name.text,
          code: code.text,
          address: address.text,
          city: city.text,
          latitude: lat,
          longitude: lng,
        ),
        id: _id,
        actorId: userId,
      );
      _store = saved;
      _id = saved.id;
      _fill(saved);
      return saved;
    } on StoreValidationException catch (e) {
      _errors = {
        for (final MapEntry(:key, :value) in e.errors.entries)
          key: storeFieldErrorMessage(key, value),
      };
      return null;
    } catch (_) {
      _saveError = storeFormSaveError;
      return null;
    } finally {
      _saving = false;
      _notify();
    }
  }

  /// Desativa ou reativa a loja em edição. Devolve se deu certo.
  Future<bool> setActive(bool active) async {
    final id = _id;
    final userId = _session.user?.id;
    if (id == null || userId == null || _changingActive) return false;
    _changingActive = true;
    _saveError = null;
    _notify();
    try {
      await _setStoreActive(id, active: active, actorId: userId);
      _store = await firstValue(_watchStore(id));
      return true;
    } catch (_) {
      _saveError = storeActiveError;
      return false;
    } finally {
      _changingActive = false;
      _notify();
    }
  }

  void _setLoading() {
    if (_status == StoreFormStatus.loading) return;
    _status = StoreFormStatus.loading;
    _notify();
  }

  void _fill(Store? store) {
    _filling = true;
    name.text = store?.name ?? '';
    code.text = store?.code ?? '';
    address.text = store?.address ?? '';
    city.text = store?.city ?? '';
    latitude.text = formatCoordinate(store?.latitude);
    longitude.text = formatCoordinate(store?.longitude);
    _initial = _fields.map((f) => f.text).toList();
    _filling = false;
  }

  /// A cada digitação a tela reavalia [isDirty] (aviso ao sair).
  void _onEdited() {
    if (!_filling) _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final field in _fields) {
      field.dispose();
    }
    super.dispose();
  }
}
