import '../../../../shared/domain/first_value.dart';

import 'package:flutter/widgets.dart';

import '../../../auth/presenter/controllers/session_controller.dart';
import '../../../stores/domain/usecases/watch_store_detail.dart';
import '../../domain/entities/equipment.dart';
import '../../domain/entities/equipment_category.dart';
import '../../domain/entities/equipment_draft.dart';
import '../../domain/entities/equipment_status.dart';
import '../../domain/errors/equipment_validation_exception.dart';
import '../../domain/rules/equipment_rules.dart';
import '../../domain/usecases/save_equipment.dart';
import '../../domain/usecases/watch_equipment_detail.dart';
import '../utils/equipment_form_messages.dart';

enum EquipmentFormStatus { loading, ready, notFound, error }

/// Formulário de equipamento (B29): cria na loja [load] `storeId`, edita
/// pelo `equipmentId`.
class EquipmentFormController extends ChangeNotifier {
  EquipmentFormController(
    this._watchEquipment,
    this._watchStore,
    this._saveEquipment,
    this._session,
  ) {
    for (final field in _texts) {
      field.addListener(_onEdited);
    }
  }

  final WatchEquipmentDetail _watchEquipment;
  final WatchStoreDetail _watchStore;
  final SaveEquipment _saveEquipment;
  final SessionController _session;

  final name = TextEditingController();
  final brand = TextEditingController();
  final model = TextEditingController();
  final serialNumber = TextEditingController();
  final notes = TextEditingController();

  List<TextEditingController> get _texts => [
    name,
    brand,
    model,
    serialNumber,
    notes,
  ];

  EquipmentFormStatus _status = EquipmentFormStatus.loading;
  String? _equipmentId;
  String? _storeId;
  String? _storeName;
  EquipmentCategory? _category;
  EquipmentStatus _equipmentStatus = EquipmentStatus.operando;
  DateTime? _installedAt;

  /// Categoria antiga, fora da lista fechada: fica até a pessoa escolher outra.
  String? _legacyCategory;
  List<Object?> _initial = const [];
  Map<EquipmentField, String> _errors = const {};
  String? _saveError;
  bool _saving = false;
  bool _disposed = false;
  bool _filling = false;

  EquipmentFormStatus get status => _status;
  bool get isEditing => _equipmentId != null;
  String? get storeName => _storeName;
  EquipmentCategory? get category => _category;
  String? get legacyCategory => _legacyCategory;
  EquipmentStatus get equipmentStatus => _equipmentStatus;
  DateTime? get installedAt => _installedAt;
  Map<EquipmentField, String> get errors => _errors;
  String? get saveError => _saveError;
  bool get isSaving => _saving;

  bool get isDirty {
    final current = _snapshot();
    for (var i = 0; i < current.length; i++) {
      if (current[i] != _initial[i]) return true;
    }
    return false;
  }

  /// Com [equipmentId], edita; senão cria na loja [storeId].
  Future<void> load({String? equipmentId, String? storeId}) async {
    _equipmentId = equipmentId;
    _storeId = storeId;
    // Chamado no initState: só avisa a tela quando volta de um erro.
    if (_status != EquipmentFormStatus.loading) {
      _status = EquipmentFormStatus.loading;
      _notify();
    }
    try {
      if (equipmentId != null) {
        final detail = await firstValue(_watchEquipment(equipmentId));
        if (detail == null) {
          _status = EquipmentFormStatus.notFound;
        } else {
          _storeId = detail.equipment.storeId;
          _storeName = detail.store?.name;
          _fill(detail.equipment);
          _status = EquipmentFormStatus.ready;
        }
      } else {
        final store = storeId == null
            ? null
            : await firstValue(_watchStore(storeId));
        if (store == null) {
          _status = EquipmentFormStatus.notFound;
        } else {
          _storeName = store.name;
          _fill(null);
          _status = EquipmentFormStatus.ready;
        }
      }
    } catch (_) {
      _status = EquipmentFormStatus.error;
    }
    _notify();
  }

  Future<void> retry() => load(equipmentId: _equipmentId, storeId: _storeId);

  void selectCategory(EquipmentCategory? category) {
    _category = category;
    if (category != null) _legacyCategory = null;
    _notify();
  }

  void selectStatus(EquipmentStatus? status) {
    if (status == null) return;
    _equipmentStatus = status;
    _notify();
  }

  void selectInstalledAt(DateTime? date) {
    _installedAt = date;
    _notify();
  }

  /// Devolve o equipamento salvo, ou `null` se algo não passou.
  Future<Equipment?> save() async {
    final storeId = _storeId;
    final userId = _session.user?.id;
    if (_saving || storeId == null || userId == null) return null;

    _saving = true;
    _errors = const {};
    _saveError = null;
    _notify();
    try {
      final saved = await _saveEquipment(
        EquipmentDraft(
          storeId: storeId,
          name: name.text,
          category: _category,
          brand: brand.text,
          model: model.text,
          serialNumber: serialNumber.text,
          installedAt: _installedAt,
          status: _equipmentStatus,
          notes: notes.text,
        ),
        id: _equipmentId,
        actorId: userId,
      );
      _equipmentId = saved.id;
      _fill(saved);
      return saved;
    } on EquipmentValidationException catch (e) {
      _errors = {
        for (final MapEntry(:key, :value) in e.errors.entries)
          key: equipmentFieldErrorMessage(key, value),
      };
      return null;
    } catch (_) {
      _saveError = equipmentFormSaveError;
      return null;
    } finally {
      _saving = false;
      _notify();
    }
  }

  void _fill(Equipment? e) {
    _filling = true;
    name.text = e?.name ?? '';
    brand.text = e?.brand ?? '';
    model.text = e?.model ?? '';
    serialNumber.text = e?.serialNumber ?? '';
    notes.text = e?.notes ?? '';
    _category = EquipmentCategory.fromStored(e?.category);
    final stored = e?.category?.trim();
    _legacyCategory = _category == null && stored != null && stored.isNotEmpty
        ? stored
        : null;
    _equipmentStatus = e?.status ?? EquipmentStatus.operando;
    _installedAt = e?.installedAt;
    _initial = _snapshot();
    _filling = false;
  }

  void _onEdited() {
    if (!_filling) _notify();
  }

  List<Object?> _snapshot() => [
    ..._texts.map((f) => f.text),
    _category,
    _equipmentStatus,
    _installedAt,
  ];

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final field in _texts) {
      field.dispose();
    }
    super.dispose();
  }
}
