/// O que abrir quando a pessoa toca no lembrete.
sealed class ReminderTarget {
  const ReminderTarget();
}

/// Lembrete de uma ordem (técnico).
final class OrderReminderTarget extends ReminderTarget {
  const OrderReminderTarget({required this.orderId, required this.equipmentId});

  final String orderId;
  final String equipmentId;

  @override
  bool operator ==(Object other) =>
      other is OrderReminderTarget &&
      other.orderId == orderId &&
      other.equipmentId == equipmentId;

  @override
  int get hashCode => Object.hash(orderId, equipmentId);

  @override
  String toString() => 'OrderReminderTarget($orderId, $equipmentId)';
}

/// Resumo diário de ordens atrasadas (gestor).
final class OverdueOrdersTarget extends ReminderTarget {
  const OverdueOrdersTarget();

  @override
  bool operator ==(Object other) => other is OverdueOrdersTarget;

  @override
  int get hashCode => 0x0D;

  @override
  String toString() => 'OverdueOrdersTarget()';
}

/// O lembrete que a pessoa tocou: o que abrir e de quem ele é. [userId] nulo
/// é o de um payload agendado antes de ele levar o dono; não dá para saber
/// de quem é, então não deve abrir.
final class OpenedReminder {
  const OpenedReminder({required this.target, required this.userId});

  final ReminderTarget target;
  final String? userId;

  @override
  bool operator ==(Object other) =>
      other is OpenedReminder &&
      other.target == target &&
      other.userId == userId;

  @override
  int get hashCode => Object.hash(target, userId);

  @override
  String toString() => 'OpenedReminder($target, $userId)';
}

/// Notificação local agendada no aparelho (B49).
class Reminder {
  const Reminder({
    required this.id,
    required this.title,
    required this.body,
    required this.at,
    required this.target,
    required this.userId,
  });

  /// Vem do id da ordem e do momento (ver [ReminderIds]): reagendar substitui,
  /// e cancelar acerta o lembrete certo. Não é fixo: se outra ordem colide no
  /// mesmo par, a `BuildReminders` pode mover um deles, e o id muda quando
  /// essa outra ordem entra ou sai do conjunto.
  final int id;
  final String title;
  final String body;

  /// Data e hora no relógio de parede (fuso do app, America/Recife).
  final DateTime at;
  final ReminderTarget target;

  /// Dono do lembrete: o usuário para quem foi montado. Vai no payload da
  /// notificação, para o toque só abrir para ele.
  final String userId;

  @override
  bool operator ==(Object other) =>
      other is Reminder &&
      other.id == id &&
      other.title == title &&
      other.body == body &&
      other.at == at &&
      other.target == target &&
      other.userId == userId;

  @override
  int get hashCode => Object.hash(id, title, body, at, target, userId);

  @override
  String toString() => 'Reminder($id, $at, $title, $body, $target, $userId)';
}

/// Ids das notificações (inteiros de 32 bits, como o Android exige).
///
/// - Ordens: de 0 a 2^30, dois por ordem (véspera e dia), a partir de um hash
///   FNV-1a do id da ordem. O `String.hashCode` do Dart não serve, porque
///   muda entre execuções. É o par inicial: em caso de colisão entre ordens,
///   a `BuildReminders` pode mover o par de uma delas.
/// - Resumo do gestor: 2^30 + dias desde 2020, um por data.
/// - Lembrete de teste (modo debug): fixo, fora das duas faixas.
abstract final class ReminderIds {
  static const int _summaryBase = 1 << 30;

  /// Usado só pelo lembrete de teste; o reagendamento nunca o cancela.
  static const int test = 0x7FFFFFFF;

  static int orderDayBefore(String orderId) => _orderBase(orderId);

  static int orderDayOf(String orderId) => _orderBase(orderId) + 1;

  static int overdueSummary(DateTime day) =>
      _summaryBase +
      DateTime.utc(
        day.year,
        day.month,
        day.day,
      ).difference(DateTime.utc(2020)).inDays;

  static int _orderBase(String orderId) => (fnv1a32(orderId) & 0x1FFFFFFF) * 2;

  /// FNV-1a de 32 bits sobre as unidades UTF-16 do texto.
  static int fnv1a32(String value) {
    var hash = 0x811C9DC5;
    for (final unit in value.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash;
  }
}
