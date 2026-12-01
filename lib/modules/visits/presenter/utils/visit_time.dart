String _two(int n) => n.toString().padLeft(2, '0');

/// "14:02" no mesmo dia de [now]; "27/11 às 14:02" em outro dia (visita
/// esquecida aberta de um dia para o outro).
String visitTime(DateTime at, DateTime now) {
  final local = at.toLocal();
  final today = now.toLocal();
  final time = '${_two(local.hour)}:${_two(local.minute)}';
  final sameDay =
      local.year == today.year &&
      local.month == today.month &&
      local.day == today.day;
  return sameDay ? time : '${_two(local.day)}/${_two(local.month)} às $time';
}
