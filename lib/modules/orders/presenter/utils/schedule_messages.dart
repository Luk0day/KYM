import '../../domain/errors/schedule_failure.dart';

const String scheduleSaveErrorMessage =
    'Não foi possível salvar no aparelho. Tente novamente.';
const String scheduleLoadErrorMessage =
    'Não foi possível carregar os dados do agendamento.';
const String scheduleEquipmentMissingMessage =
    'Equipamento não encontrado no aparelho.';
const String techniciansOfflineTitle = 'Conecte-se para agendar';
const String techniciansOfflineMessage =
    'A lista de técnicos da loja só carrega com internet.';
const String techniciansErrorMessage =
    'Não foi possível carregar os técnicos da loja.';
const String techniciansEmptyMessage = 'Nenhum técnico atribuído a esta loja.';

String scheduleFailureMessage(ScheduleFailureType type) => switch (type) {
  ScheduleFailureType.notAllowed => 'Só o gestor agenda preventivas.',
  ScheduleFailureType.missingEquipment => 'Escolha o equipamento.',
  ScheduleFailureType.equipmentNotFound => scheduleEquipmentMissingMessage,
  ScheduleFailureType.missingDate => 'Escolha a data.',
  ScheduleFailureType.pastDate => 'Escolha hoje ou uma data futura.',
  ScheduleFailureType.missingTechnician => 'Escolha o técnico.',
  ScheduleFailureType.orderNotFound =>
    'A preventiva original não está mais no aparelho.',
  ScheduleFailureType.notPreventive => 'Só preventivas podem ser duplicadas.',
};

String technicianInitials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
  if (parts.isEmpty) return '';
  final first = parts.first[0];
  final last = parts.length > 1 ? parts.last[0] : '';
  return '$first$last'.toUpperCase();
}

String twoDigits(int value) => value.toString().padLeft(2, '0');
