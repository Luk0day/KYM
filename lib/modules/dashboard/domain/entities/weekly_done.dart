/// Ordens concluídas numa semana, de segunda a domingo.
class WeeklyDone {
  const WeeklyDone({
    required this.weekStart,
    this.preventive = 0,
    this.corrective = 0,
  });

  final DateTime weekStart;
  final int preventive;
  final int corrective;

  int get total => preventive + corrective;

  DateTime get weekEnd =>
      DateTime(weekStart.year, weekStart.month, weekStart.day + 6);
}
