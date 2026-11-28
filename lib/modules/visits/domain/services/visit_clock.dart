/// Hora do check-in e do check-out. É o relógio do aparelho: offline não há
/// outra fonte. Injetável para os testes.
class VisitClock {
  const VisitClock();

  DateTime now() => DateTime.now();
}
