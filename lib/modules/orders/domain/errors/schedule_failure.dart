enum ScheduleFailureType {
  notAllowed,
  missingEquipment,
  equipmentNotFound,
  missingDate,
  pastDate,
  missingTechnician,
  orderNotFound,
  notPreventive,
}

class ScheduleFailure implements Exception {
  const ScheduleFailure(this.type);

  final ScheduleFailureType type;

  @override
  String toString() => 'ScheduleFailure: ${type.name}';
}
