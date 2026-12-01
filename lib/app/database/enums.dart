import 'package:drift/drift.dart';

/// Enums do schema do Supabase (order_type, order_status, photo_kind).
/// Cada valor guarda o texto exato usado no servidor em [dbValue], para o
/// espelho local e o payload da outbox falarem o mesmo idioma do Postgres.

enum OrderType {
  preventiva('preventiva'),
  corretiva('corretiva');

  const OrderType(this.dbValue);
  final String dbValue;
}

enum OrderStatus {
  aberta('aberta'),
  agendada('agendada'),
  emAndamento('em_andamento'),
  concluida('concluida'),
  cancelada('cancelada');

  const OrderStatus(this.dbValue);
  final String dbValue;
}

enum EquipmentStatus {
  operando('operando'),
  emManutencao('em_manutencao'),
  parado('parado');

  const EquipmentStatus(this.dbValue);
  final String dbValue;
}

enum PhotoKind {
  chamado('chamado'),
  antes('antes'),
  depois('depois');

  const PhotoKind(this.dbValue);
  final String dbValue;
}

/// Estado local do envio da foto (não existe no Supabase).
///
/// Dois estados são finais: não voltam à fila nem pelo "Tentar de novo" e
/// saem das contagens do indicador, porque repetir não muda nada. O motivo
/// fica em `uploadError`.
/// - [missing]: o arquivo local não existe mais.
/// - [rejected]: o Storage recusa o arquivo de vez (acima do limite do
///   bucket, tipo não aceito).
enum PhotoUploadStatus {
  pending,
  uploading,
  uploaded,
  failed,
  missing,
  rejected,
}

/// Operação registrada na outbox.
enum OutboxOperation { insert, update, delete }

/// Entidade a que a operação da outbox se refere.
///
/// `storeAssignment` (B29) não tem espelho local: a atribuição de técnicos e
/// lojistas às lojas é gerida só online, mas o envio passa pela fila para
/// esperar a loja criada offline chegar ao servidor.
enum OutboxEntity {
  store,
  equipment,
  maintenanceOrder,
  photo,
  visit,
  storeAssignment,
  checklistItem,
  signature,
}

/// Estado do item na fila.
enum OutboxStatus { pending, processing, failed, done }

class OrderTypeConverter extends TypeConverter<OrderType, String> {
  const OrderTypeConverter();

  @override
  OrderType fromSql(String fromDb) =>
      OrderType.values.firstWhere((e) => e.dbValue == fromDb);

  @override
  String toSql(OrderType value) => value.dbValue;
}

class OrderStatusConverter extends TypeConverter<OrderStatus, String> {
  const OrderStatusConverter();

  @override
  OrderStatus fromSql(String fromDb) =>
      OrderStatus.values.firstWhere((e) => e.dbValue == fromDb);

  @override
  String toSql(OrderStatus value) => value.dbValue;
}

class EquipmentStatusConverter extends TypeConverter<EquipmentStatus, String> {
  const EquipmentStatusConverter();

  /// Valor desconhecido (dado local antigo ou app desatualizado diante de um
  /// status novo do servidor) volta para `operando`, o padrão do banco, em vez
  /// de quebrar a lista.
  @override
  EquipmentStatus fromSql(String fromDb) => EquipmentStatus.values.firstWhere(
    (e) => e.dbValue == fromDb,
    orElse: () => EquipmentStatus.operando,
  );

  @override
  String toSql(EquipmentStatus value) => value.dbValue;
}

class PhotoKindConverter extends TypeConverter<PhotoKind, String> {
  const PhotoKindConverter();

  @override
  PhotoKind fromSql(String fromDb) =>
      PhotoKind.values.firstWhere((e) => e.dbValue == fromDb);

  @override
  String toSql(PhotoKind value) => value.dbValue;
}
