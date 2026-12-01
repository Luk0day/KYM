import 'package:drift/drift.dart';

import 'enums.dart';

// Tabelas espelho do schema B04 do Supabase (stores, equipment,
// maintenance_orders, photos, visits) mais a outbox local.
//
// Decisões:
// - O id é o próprio uuid do servidor (texto). O Supabase aceita id enviado
//   pelo cliente, então registros criados offline já nascem com o id final e
//   nenhuma chave estrangeira ou payload da outbox precisa ser remapeado.
// - `syncedAt` é local: nulo = nunca confirmado pelo servidor.
// - O schema não tem exclusão lógica (stores usa `active`), então não há
//   `deletedAt`.
// - profiles não é espelhado: opened_by, assigned_to e created_by ficam como
//   uuid solto, sem chave estrangeira.

@DataClassName('Store')
class Stores extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get code => text().nullable().unique()();
  TextColumn get address => text().nullable()();
  TextColumn get city => text().nullable()();
  RealColumn get latitude => real().nullable()();
  RealColumn get longitude => real().nullable()();
  TextColumn get qrToken => text().unique()();
  BoolColumn get active => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime().clientDefault(DateTime.now)();

  /// `updated_at` do servidor (B20). Nulo = ainda não veio do servidor.
  DateTimeColumn get updatedAt => dateTime().nullable()();
  DateTimeColumn get syncedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('Equipment')
@TableIndex(name: 'equipment_store_idx', columns: {#storeId})
class Equipments extends Table {
  @override
  String get tableName => 'equipment';

  TextColumn get id => text()();
  TextColumn get storeId =>
      text().references(Stores, #id, onDelete: KeyAction.cascade)();
  TextColumn get name => text()();
  TextColumn get category => text().nullable()();
  TextColumn get brand => text().nullable()();
  TextColumn get model => text().nullable()();
  TextColumn get serialNumber => text().nullable()();
  TextColumn get qrToken => text().unique()();
  TextColumn get status => text()
      .map(const EquipmentStatusConverter())
      .clientDefault(() => EquipmentStatus.operando.dbValue)();
  DateTimeColumn get installedAt => dateTime().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime().clientDefault(DateTime.now)();

  /// `updated_at` do servidor (B20). Nulo = ainda não veio do servidor.
  DateTimeColumn get updatedAt => dateTime().nullable()();
  DateTimeColumn get syncedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('MaintenanceOrder')
@TableIndex(name: 'orders_store_status_idx', columns: {#storeId, #status})
@TableIndex(name: 'orders_equipment_idx', columns: {#equipmentId})
class MaintenanceOrders extends Table {
  TextColumn get id => text()();
  TextColumn get equipmentId =>
      text().references(Equipments, #id, onDelete: KeyAction.cascade)();
  TextColumn get storeId =>
      text().references(Stores, #id, onDelete: KeyAction.cascade)();
  TextColumn get type => text().map(const OrderTypeConverter())();
  TextColumn get status => text()
      .map(const OrderStatusConverter())
      .clientDefault(() => OrderStatus.aberta.dbValue)();
  TextColumn get description => text().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get scheduledFor => dateTime().nullable()();
  TextColumn get openedBy => text().nullable()();
  TextColumn get assignedTo => text().nullable()();
  DateTimeColumn get startedAt => dateTime().nullable()();
  DateTimeColumn get completedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime().clientDefault(DateTime.now)();
  DateTimeColumn get updatedAt => dateTime().clientDefault(DateTime.now)();
  DateTimeColumn get syncedAt => dateTime().nullable()();

  /// Local (B36): as observações mudaram no rascunho do registro e ainda não
  /// foram para a outbox. Sobrevive ao app fechado no meio do registro.
  BoolColumn get notesPendingPush =>
      boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Itens do checklist da ordem (B36), espelho de `checklist_items`.
@DataClassName('ChecklistItem')
@TableIndex(name: 'checklist_order_idx', columns: {#orderId})
class ChecklistItems extends Table {
  TextColumn get id => text()();
  TextColumn get orderId =>
      text().references(MaintenanceOrders, #id, onDelete: KeyAction.cascade)();
  TextColumn get description => text()();
  BoolColumn get done => boolean().withDefault(const Constant(false))();
  IntColumn get position => integer().withDefault(const Constant(0))();
  DateTimeColumn get syncedAt => dateTime().nullable()();

  /// Local: marcado ou desmarcado no rascunho e ainda não enfileirado. Cada
  /// toque grava aqui; a outbox só recebe ao sair da tela ou ao concluir.
  BoolColumn get pendingPush => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('Photo')
@TableIndex(name: 'photos_order_idx', columns: {#orderId})
class Photos extends Table {
  TextColumn get id => text()();
  TextColumn get orderId =>
      text().references(MaintenanceOrders, #id, onDelete: KeyAction.cascade)();

  /// Caminho final no Storage do Supabase (o cliente pode calculá-lo antes do
  /// envio, por exemplo `orders/<orderId>/<photoId>.jpg`).
  TextColumn get storagePath => text()();

  /// Arquivo no aparelho. O binário nunca vai para o banco.
  TextColumn get localPath => text().nullable()();
  TextColumn get kind => text()
      .map(const PhotoKindConverter())
      .clientDefault(() => PhotoKind.depois.dbValue)();
  DateTimeColumn get takenAt => dateTime().clientDefault(DateTime.now)();
  TextColumn get createdBy => text().nullable()();
  TextColumn get uploadStatus => textEnum<PhotoUploadStatus>()
      .clientDefault(() => PhotoUploadStatus.pending.name)();

  /// Envios do arquivo que falharam (B23). Segue a mesma espera crescente da
  /// outbox (`RetryPolicy`).
  IntColumn get uploadAttempts => integer().withDefault(const Constant(0))();

  /// Último erro do envio do arquivo, para o diagnóstico.
  TextColumn get uploadError => text().nullable()();

  /// Última tentativa de envio do arquivo (sucesso ou falha).
  DateTimeColumn get lastUploadAt => dateTime().nullable()();
  DateTimeColumn get syncedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Check-in e check-out do técnico na loja (B33). O horário é o do aparelho
/// no momento da leitura: offline não há outra fonte.
@DataClassName('Visit')
@TableIndex(name: 'visits_store_technician_idx', columns: {#storeId, #technicianId})
class Visits extends Table {
  TextColumn get id => text()();
  TextColumn get storeId =>
      text().references(Stores, #id, onDelete: KeyAction.cascade)();
  TextColumn get technicianId => text()();
  DateTimeColumn get checkedInAt => dateTime()();

  /// Nulo enquanto a visita está aberta.
  DateTimeColumn get checkedOutAt => dateTime().nullable()();
  DateTimeColumn get syncedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Assinatura do responsável pela loja (B39), espelho de `signatures`. Uma
/// por ordem. O PNG fica no aparelho e sobe para o Storage depois da linha,
/// como as fotos (B23).
@DataClassName('SignatureEntry')
class Signatures extends Table {
  TextColumn get id => text()();
  TextColumn get orderId => text().unique().references(
    MaintenanceOrders,
    #id,
    onDelete: KeyAction.cascade,
  )();
  TextColumn get signerName => text()();

  /// Caminho no Storage: `signatures/<orderId>.png`, exigido pela RLS.
  TextColumn get storagePath => text()();

  /// PNG no aparelho, usado também pelo comprovante (B41).
  TextColumn get localPath => text().nullable()();
  DateTimeColumn get signedAt => dateTime()();
  TextColumn get createdBy => text().nullable()();
  TextColumn get uploadStatus => textEnum<PhotoUploadStatus>()
      .clientDefault(() => PhotoUploadStatus.pending.name)();
  IntColumn get uploadAttempts => integer().withDefault(const Constant(0))();
  TextColumn get uploadError => text().nullable()();
  DateTimeColumn get lastUploadAt => dateTime().nullable()();
  DateTimeColumn get syncedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('OutboxEntry')
class Outbox extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get operation => textEnum<OutboxOperation>()();
  TextColumn get entity => textEnum<OutboxEntity>()();
  TextColumn get entityId => text()();

  /// JSON serializado com os dados da operação.
  TextColumn get payload => text()();
  TextColumn get status => textEnum<OutboxStatus>()
      .clientDefault(() => OutboxStatus.pending.name)();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();
  DateTimeColumn get createdAt => dateTime().clientDefault(DateTime.now)();

  /// Última vez que o item foi enviado (com sucesso ou não). Serve à espera
  /// crescente entre tentativas e à limpeza dos itens concluídos.
  DateTimeColumn get lastAttemptAt => dateTime().nullable()();

  /// Usuário que fez a operação. O RLS exige que ele mesmo a envie (por
  /// exemplo, `opened_by = auth.uid()`), então a sync só manda os itens de
  /// quem está logado. Nulo nos itens anteriores à v2 do banco.
  TextColumn get userId => text().nullable()();
}

/// Marca da baixada incremental (B20), uma linha por tabela do servidor.
/// Fica no Drift para ser apagada junto com o resto no logout (B16).
@DataClassName('SyncStateEntry')
class SyncState extends Table {
  /// Tabela do servidor (`stores`, `equipment`…).
  TextColumn get remoteTable => text()();

  /// Maior `updated_at` recebido, como o servidor mandou (ISO 8601 em UTC,
  /// com microssegundos). Fica em texto para não perder precisão: o relógio
  /// do aparelho não entra na conta.
  TextColumn get cursor => text().nullable()();

  /// Última reconciliação completa (que também remove o que sumiu do
  /// servidor). Hora do aparelho; só decide quando fazer a próxima.
  DateTimeColumn get lastFullPullAt => dateTime().nullable()();

  /// Usuário da última reconciliação completa. Se outro usuário entrar no
  /// aparelho, a próxima baixada é completa e tira o que ele não pode ver
  /// (o logout ainda não limpa o banco local).
  TextColumn get userId => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {remoteTable};
}

/// Alterações locais descartadas por conflito com o servidor (B22). O
/// indicador de sync mostra as que o usuário ainda não viu.
@DataClassName('SyncConflictEntry')
class SyncConflicts extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get entity => textEnum<OutboxEntity>()();
  TextColumn get entityId => text()();

  /// Quem fez a alteração descartada. Só ele vê o aviso: num aparelho
  /// compartilhado, quem entra depois não vê nem dispensa avisos de outro.
  TextColumn get userId => text()();

  /// Como o registro aparece para o usuário (equipamento e loja da ordem),
  /// guardado na hora do conflito.
  TextColumn get label => text().nullable()();

  /// Mensagem do servidor, para diagnóstico.
  TextColumn get reason => text()();
  DateTimeColumn get detectedAt => dateTime().clientDefault(DateTime.now)();

  /// Quando o usuário tocou em "Entendi". Nulo enquanto o aviso está ativo.
  DateTimeColumn get dismissedAt => dateTime().nullable()();
}

/// Arquivos de fotos que ficaram no aparelho sem linha (B23): a foto foi
/// apagada, por exemplo pela cascata da ordem removida na baixada. Quem
/// preenche é o trigger `photos_orphan_file` (veja `AppDatabase`); o envio das
/// fotos apaga cada arquivo e tira a linha daqui.
@DataClassName('OrphanFile')
class OrphanFiles extends Table {
  TextColumn get path => text()();

  /// O arquivo já estava no Storage quando a foto foi apagada. Se não
  /// estava, esta é a única cópia: ela fica um tempo no aparelho antes de ser
  /// apagada (veja `PhotoUploader.unsentOrphanRetention`).
  BoolColumn get uploaded => boolean().withDefault(const Constant(false))();
  DateTimeColumn get detectedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column<Object>> get primaryKey => {path};
}
