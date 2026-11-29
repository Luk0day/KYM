import 'package:flutter/material.dart';

import '../../../auth/domain/entities/authenticated_user.dart';
import '../../../equipment/domain/entities/equipment.dart';
import '../../../equipment/domain/repositories/equipment_repository.dart';
import '../../../stores/domain/entities/store.dart';
import '../../../stores/domain/repositories/store_repository.dart';
import '../../../technicians/domain/entities/technician.dart';
import '../../../technicians/domain/errors/technician_failure.dart';
import '../../../technicians/domain/usecases/list_store_technicians.dart';
import '../../domain/entities/maintenance_order.dart';
import '../../domain/entities/order_situation.dart';
import '../../domain/errors/schedule_failure.dart';
import '../../domain/usecases/duplicate_preventive.dart';
import '../../domain/usecases/schedule_preventive.dart';

/// De onde a folha foi aberta: do equipamento (já escolhido), da agenda (a
/// gestora escolhe loja e equipamento) ou da ação Duplicar numa preventiva.
sealed class ScheduleRequest {
  const ScheduleRequest();
}

class ScheduleFromEquipment extends ScheduleRequest {
  const ScheduleFromEquipment(this.equipmentId);

  final String equipmentId;
}

class ScheduleFromAgenda extends ScheduleRequest {
  const ScheduleFromAgenda();
}

class DuplicateOrder extends ScheduleRequest {
  const DuplicateOrder(this.order);

  final MaintenanceOrder order;
}

enum ScheduleLoadStatus { loading, ready, equipmentMissing, error }

enum TechniciansStatus { idle, loading, ready, offline, error }

class SchedulePreventiveController extends ChangeNotifier {
  SchedulePreventiveController({
    required this._schedule,
    required this._duplicate,
    required this._listTechnicians,
    required this._stores,
    required this._equipment,
    required this.user,
    required this.request,
    this._clock = DateTime.now,
  });

  static const TimeOfDay defaultTime = TimeOfDay(hour: 8, minute: 0);

  final SchedulePreventive _schedule;
  final DuplicatePreventive _duplicate;
  final ListStoreTechnicians _listTechnicians;
  final StoreRepository _stores;
  final EquipmentRepository _equipment;
  final DateTime Function() _clock;

  final AuthenticatedUser user;
  final ScheduleRequest request;

  ScheduleLoadStatus _status = ScheduleLoadStatus.loading;
  List<Store> _storeOptions = const [];
  Store? _store;
  List<Equipment> _equipmentOptions = const [];
  Equipment? _selectedEquipment;
  TechniciansStatus _techniciansStatus = TechniciansStatus.idle;
  List<Technician> _technicians = const [];
  String? _technicianId;
  DateTime? _date;
  TimeOfDay _time = defaultTime;
  String _description = '';
  bool _saving = false;
  ScheduleFailureType? _failure;
  bool _saveFailed = false;
  int _techniciansRequest = 0;
  bool _disposed = false;

  ScheduleLoadStatus get status => _status;
  List<Store> get storeOptions => _storeOptions;
  Store? get store => _store;
  List<Equipment> get equipmentOptions => _equipmentOptions;
  Equipment? get equipment => _selectedEquipment;
  TechniciansStatus get techniciansStatus => _techniciansStatus;
  List<Technician> get technicians => _technicians;
  String? get technicianId => _technicianId;
  DateTime? get date => _date;
  TimeOfDay get time => _time;
  String get description => _description;
  bool get saving => _saving;
  ScheduleFailureType? get failure => _failure;
  bool get saveFailed => _saveFailed;

  bool get isDuplicate => request is DuplicateOrder;
  bool get choosesEquipment => request is ScheduleFromAgenda;
  DateTime get today => dateOnly(_clock());

  Future<void> load() async {
    _setStatus(ScheduleLoadStatus.loading);
    try {
      switch (request) {
        case ScheduleFromEquipment(:final equipmentId):
          await _loadEquipment(equipmentId);
        case DuplicateOrder(:final order):
          _description = order.description?.trim() ?? '';
          final scheduled = order.scheduledFor?.toLocal();
          if (scheduled != null) {
            _time = TimeOfDay(hour: scheduled.hour, minute: scheduled.minute);
          }
          await _loadEquipment(order.equipmentId);
        case ScheduleFromAgenda():
          final stores = await _stores.watchAll().first;
          _storeOptions = stores.where((s) => s.active).toList();
          _setStatus(ScheduleLoadStatus.ready);
      }
    } catch (_) {
      _setStatus(ScheduleLoadStatus.error);
    }
  }

  Future<void> _loadEquipment(String equipmentId) async {
    final found = await _equipment.findById(equipmentId);
    if (found == null) {
      _setStatus(ScheduleLoadStatus.equipmentMissing);
      return;
    }
    _selectedEquipment = found;
    _store = await _stores.findById(found.storeId);
    _setStatus(ScheduleLoadStatus.ready);
    await loadTechnicians();
  }

  Future<void> selectStore(Store? store) async {
    if (store?.id == _store?.id) return;
    _store = store;
    _selectedEquipment = null;
    _equipmentOptions = const [];
    _technicians = const [];
    _technicianId = null;
    _techniciansStatus = TechniciansStatus.idle;
    _clearFailure();
    _notify();
    if (store == null) return;

    try {
      final items = await _equipment.watchByStore(store.id).first;
      if (_store?.id != store.id) return;
      _equipmentOptions = items;
      _notify();
    } catch (_) {
      _setStatus(ScheduleLoadStatus.error);
      return;
    }
    await loadTechnicians();
  }

  void selectEquipment(Equipment? equipment) {
    _selectedEquipment = equipment;
    _clearFailure();
    _notify();
  }

  /// A lista vem do Supabase. Sem internet, a folha mostra o aviso para
  /// conectar e o botão de tentar de novo chama este método.
  Future<void> loadTechnicians() async {
    final storeId = _store?.id ?? _selectedEquipment?.storeId;
    if (storeId == null) return;
    final call = ++_techniciansRequest;
    _techniciansStatus = TechniciansStatus.loading;
    _notify();
    try {
      final list = await _listTechnicians(storeId);
      if (call != _techniciansRequest) return;
      _technicians = list;
      _techniciansStatus = TechniciansStatus.ready;
      final wanted = _technicianId ?? _originalTechnician;
      _technicianId = list.any((t) => t.id == wanted) ? wanted : null;
      if (_technicianId == null && list.length == 1) {
        _technicianId = list.single.id;
      }
    } on TechnicianFailure catch (failure) {
      if (call != _techniciansRequest) return;
      _techniciansStatus = failure.type == TechnicianFailureType.network
          ? TechniciansStatus.offline
          : TechniciansStatus.error;
    }
    _notify();
  }

  String? get _originalTechnician => switch (request) {
    DuplicateOrder(:final order) => order.assignedTo,
    _ => null,
  };

  void selectTechnician(String id) {
    _technicianId = id;
    _clearFailure();
    _notify();
  }

  void selectDate(DateTime value) {
    _date = dateOnly(value);
    _clearFailure();
    _notify();
  }

  void selectTime(TimeOfDay value) {
    _time = value;
    _notify();
  }

  void changeDescription(String value) => _description = value;

  DateTime? get scheduledFor {
    final day = _date;
    if (day == null) return null;
    return DateTime(day.year, day.month, day.day, _time.hour, _time.minute);
  }

  /// Devolve a ordem criada, ou null quando a validação ou a gravação falha
  /// (o motivo fica em [failure] ou [saveFailed]).
  Future<MaintenanceOrder?> submit() async {
    if (_saving) return null;
    _saving = true;
    _clearFailure();
    _notify();
    try {
      final created = switch (request) {
        DuplicateOrder(:final order) => await _duplicate(
          scheduler: user,
          orderId: order.id,
          scheduledFor: scheduledFor,
          technicianId: _technicianId,
          description: _description,
        ),
        _ => await _schedule(
          scheduler: user,
          equipmentId: _selectedEquipment?.id,
          scheduledFor: scheduledFor,
          technicianId: _technicianId,
          description: _description,
        ),
      };
      return created;
    } on ScheduleFailure catch (failure) {
      _failure = failure.type;
      return null;
    } catch (_) {
      _saveFailed = true;
      return null;
    } finally {
      _saving = false;
      _notify();
    }
  }

  void _clearFailure() {
    _failure = null;
    _saveFailed = false;
  }

  void _setStatus(ScheduleLoadStatus value) {
    _status = value;
    _notify();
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
