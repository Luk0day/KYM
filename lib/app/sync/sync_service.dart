import 'dart:async';
import 'dart:developer' as developer;

import 'package:drift/drift.dart' show Value;

import '../database/app_database.dart';
import '../database/daos/outbox_dao.dart';
import 'incremental_puller.dart';
import 'photo_uploader.dart';
import 'signature_uploader.dart';
import 'infra/outbox_mapper.dart';
import 'infra/remote_sync_datasource.dart';
import 'retry_policy.dart';
import 'sync_cancellation.dart';
import 'sync_exception.dart';

/// Resumo de uma rodada de sincronização.
class SyncResult {
  const SyncResult({
    this.sent = 0,
    this.failed = 0,
    this.skipped = 0,
    this.conflicts = 0,
    this.uploaded = 0,
    this.uploadFailed = 0,
    this.interruptedBy,
    this.uploadInterruptedBy,
    this.nextRetryAt,
    this.pulled,
    this.pullError,
  });

  /// Itens confirmados pelo servidor.
  final int sent;

  /// Itens que o servidor recusou nesta rodada.
  final int failed;

  /// Itens que ficaram para depois: esperando a vez de tentar de novo ou
  /// dependentes de um registro cujo envio falhou.
  final int skipped;

  /// Itens descartados por conflito com o servidor (B22): a versão do
  /// servidor vence e o usuário é avisado.
  final int conflicts;

  /// Arquivos de fotos enviados ao Storage (B23).
  final int uploaded;

  /// Arquivos de fotos recusados ou ilegíveis nesta rodada (B23).
  final int uploadFailed;

  /// Por que a rodada parou antes do fim (sem rede, sem sessão). Nulo se a
  /// fila foi percorrida inteira.
  final SyncNetworkException? interruptedBy;

  /// A rede caiu (ou parou de andar) no envio dos arquivos das fotos (B23),
  /// que vem depois da fila e da baixada. Fica separado de [interruptedBy]:
  /// a fila e a baixada terminaram, então a rodada não conta como offline;
  /// os arquivos restantes esperam o próximo gatilho.
  final SyncNetworkException? uploadInterruptedBy;

  /// Quando há item falho a tentar de novo. Nulo se não há.
  final DateTime? nextRetryAt;

  /// Resumo da baixada (B20). Nulo se ela não rodou: sem puller, rodada
  /// interrompida no envio ou baixada interrompida pela rede.
  final PullResult? pulled;

  /// Erro do servidor que parou a baixada (a rede caindo vai em
  /// [interruptedBy]).
  final String? pullError;

  bool get interrupted => interruptedBy != null;

  /// A rodada falou com o servidor do começo ao fim: não foi interrompida e a
  /// baixada não deu erro. Itens recusados na fila não contam aqui; eles têm
  /// a própria contagem na outbox.
  bool get reachedServer => !interrupted && pullError == null;

  /// Chegou ao servidor, ele não recusou nada nesta rodada, nem operação nem
  /// foto, e todos os arquivos que podiam subir subiram: é o "último envio
  /// bem-sucedido" do indicador (B21).
  bool get succeeded =>
      reachedServer &&
      failed == 0 &&
      uploadFailed == 0 &&
      uploadInterruptedBy == null;

  SyncResult operator +(SyncResult other) => SyncResult(
        sent: sent + other.sent,
        failed: failed + other.failed,
        skipped: other.skipped,
        conflicts: conflicts + other.conflicts,
        uploaded: uploaded + other.uploaded,
        uploadFailed: uploadFailed + other.uploadFailed,
        interruptedBy: other.interruptedBy,
        uploadInterruptedBy: other.uploadInterruptedBy,
        nextRetryAt: other.nextRetryAt,
        pulled: switch ((pulled, other.pulled)) {
          (final a?, final b?) => a + b,
          (final a, final b) => b ?? a,
        },
        pullError: other.pullError,
      );

  @override
  String toString() => 'SyncResult(sent: $sent, failed: $failed, '
      'skipped: $skipped, conflicts: $conflicts, uploaded: $uploaded, '
      'uploadFailed: $uploadFailed, interrupted: $interrupted, '
      'uploadInterrupted: ${uploadInterruptedBy != null}, pulled: $pulled'
      '${pullError == null ? '' : ', pullError: $pullError'})';
}

/// O que o indicador de sync (B21) precisa saber do serviço.
class SyncProgress {
  const SyncProgress({this.running = false, this.last, this.lastSuccessAt});

  /// Há uma rodada em andamento.
  final bool running;

  /// Resultado da última rodada concluída. Nulo antes da primeira.
  final SyncResult? last;

  /// Quando terminou a última rodada bem-sucedida: chegou ao servidor e nada
  /// foi recusado ([SyncResult.succeeded]). Hora do aparelho; só para exibir.
  final DateTime? lastSuccessAt;
}

/// Processador da outbox: envia ao Supabase, na ordem em que foram criadas,
/// as operações gravadas offline pelos repositórios.
///
/// Regras:
/// - Erro de rede interrompe a rodada sem gastar tentativa; o item volta ao
///   estado anterior e espera a próxima conexão.
/// - Erro do servidor marca o item como falho e a fila segue.
/// - Conflito (o servidor recusou porque o registro foi encerrado por outra
///   pessoa, B22): a alteração local é descartada sem nova tentativa, o
///   usuário é avisado e a baixada traz a versão do servidor.
/// - Falhos são tentados de novo até [RetryPolicy.maxAttempts] vezes, com
///   espera crescente; depois só por ação manual (`OutboxDao.resetFailed`).
/// - Um item cujo registro (ou registro pai: loja, equipamento, ordem) tem
///   envio falho ou adiado é pulado, para não gerar erro de chave estrangeira
///   em cascata nem aplicar uma atualização antes da inserção.
/// - Só vão os itens do usuário logado (o RLS exige que o dono os envie); os
///   de outro usuário esperam ele entrar de novo.
/// - Itens concluídos há mais de [doneRetention] são apagados.
/// - Depois do envio, faz a baixada (B20) com o [IncrementalPuller], se
///   houver. Enviar antes garante que o servidor já tem as alterações locais.
/// - Por último, sobe os arquivos das fotos cuja linha já chegou ao servidor
///   (B23), com o [PhotoUploader], se houver. Um arquivo lento ou a rede
///   caindo no envio dele não impedem a baixada.
/// - Depois das fotos, sobe o PNG das assinaturas (B39), com o
///   [SignatureUploader], se houver e se a rede não caiu nas fotos.
class SyncService {
  SyncService({
    required this._outbox,
    required this._remote,
    this._puller,
    this._uploader,
    this._signatureUploader,
    this._mapper = const OutboxMapper(),
    this._retryPolicy = const RetryPolicy(),
    this._clock = DateTime.now,
    this.doneRetention = const Duration(days: 7),
  });

  final OutboxDao _outbox;
  final RemoteSyncDataSource _remote;
  final IncrementalPuller? _puller;
  final PhotoUploader? _uploader;
  final SignatureUploader? _signatureUploader;
  final OutboxMapper _mapper;
  final RetryPolicy _retryPolicy;
  final DateTime Function() _clock;
  final Duration doneRetention;

  Future<SyncResult>? _running;

  /// Parada da rodada em andamento: a [pause] a aciona para as chamadas de
  /// rede pararem de esperar resposta. Uma por rodada, descartada no fim.
  SyncCancellation? _roundCancellation;
  bool _rerunRequested = false;
  bool _fullPullRequested = false;
  bool _paused = false;
  final List<StreamSubscription<Object?>> _subscriptions = [];
  Timer? _retryTimer;
  DateTime? _retryAt;
  SyncProgress _progress = const SyncProgress();
  final _progressChanges = StreamController<SyncProgress>.broadcast();

  bool get isRunning => _running != null;

  /// O serviço está pausado: [sync] não roda nada (veja [pause]).
  bool get isPaused => _paused;

  /// Pausa o serviço e espera a rodada em andamento terminar, para nada ser
  /// gravado depois (a limpeza dos dados no logout, por exemplo). A chamada de
  /// rede em andamento para de ser esperada na hora (veja
  /// [SyncCancellation]): um envio de foto lento não segura a saída. Enquanto
  /// pausado, [sync] devolve uma rodada interrompida sem tocar no banco nem
  /// no servidor. O erro da rodada em andamento fica com quem a pediu; aqui
  /// só se espera ela acabar.
  Future<void> pause() async {
    _paused = true;
    _cancelRetry();
    _roundCancellation?.cancel();
    final running = _running;
    if (running == null) return;
    try {
      await running;
    } catch (_) {
      // Já chegou a quem pediu a rodada.
    }
  }

  /// Tira a pausa. Não dispara rodada: o próximo gatilho (nova sessão, novo
  /// item na fila) dispara.
  void resume() => _paused = false;

  /// Esquece a última rodada e o último envio bem-sucedido. Chamado pela
  /// limpeza do logout (B16), com o serviço pausado: o serviço é um só no app,
  /// e quem entra depois não pode ver o "último envio" do anterior, nem a
  /// rodada interrompida pela pausa como se estivesse sem conexão.
  void resetProgress() => _setProgress(const SyncProgress());

  SyncProgress get progress => _progress;

  /// O estado atual e cada mudança dele: rodada começando ou terminando.
  Stream<SyncProgress> watchProgress() {
    StreamSubscription<SyncProgress>? changes;
    late final StreamController<SyncProgress> controller;
    controller = StreamController<SyncProgress>(
      onListen: () {
        controller.add(_progress);
        changes = _progressChanges.stream.listen(controller.add);
      },
      onCancel: () => changes?.cancel(),
    );
    return controller.stream;
  }

  /// Id do usuário logado, ou nulo sem sessão.
  Future<String?> currentUserId() => _remote.currentUserId();

  /// O usuário logado agora e a cada nova sessão (login, outro usuário
  /// entrando no aparelho).
  ///
  /// Com controller em vez de `async*`: um gerador parado no `await for`
  /// só atende o cancelamento quando chega outra sessão, e quem cancela
  /// ficaria esperando.
  Stream<String?> watchUserId() {
    StreamSubscription<void>? sessions;
    late final StreamController<String?> controller;
    Future<void> emit() async {
      final userId = await _remote.currentUserId();
      if (controller.hasListener) controller.add(userId);
    }

    controller = StreamController<String?>(
      onListen: () {
        sessions = _remote.sessionReady.listen((_) => emit());
        emit();
      },
      onCancel: () => sessions?.cancel(),
    );
    return controller.stream;
  }

  void _setProgress(SyncProgress progress) {
    _progress = progress;
    _progressChanges.add(progress);
  }

  /// Liga os gatilhos automáticos: sessão disponível (abrir o app já logado,
  /// login), novo item na fila e a hora de tentar de novo um item falho. O
  /// reconectar (B21) e o "Sincronizar agora" (B16) chamam [sync] direto.
  void start() {
    if (_subscriptions.isNotEmpty) return;
    _subscriptions
      ..add(_remote.sessionReady.listen((_) => _trigger()))
      ..add(_outbox.watchLastId().skip(1).listen((_) => _trigger()));
    _trigger();
  }

  /// Desliga os gatilhos. Uma rodada em andamento termina normalmente.
  Future<void> dispose() async {
    _cancelRetry();
    for (final sub in _subscriptions) {
      await sub.cancel();
    }
    _subscriptions.clear();
  }

  /// Envia a fila e baixa as novidades. Se já houver uma rodada em andamento,
  /// não começa outra: devolve a atual e pede mais uma volta ao fim dela, para
  /// pegar o que foi enfileirado no meio.
  ///
  /// [fullPull] pede a reconciliação completa da baixada, que também apaga o
  /// que sumiu do servidor ("Sincronizar agora", B16). Se a rodada for
  /// interrompida, o pedido fica para a próxima.
  Future<SyncResult> sync({bool fullPull = false}) async {
    // Pedido de reconciliação feito durante a pausa não se perde.
    if (fullPull) _fullPullRequested = true;
    if (_paused) return const SyncResult(interruptedBy: _pausedInterruption);
    final running = _running;
    if (running != null) {
      _rerunRequested = true;
      return running;
    }
    final SyncResult result;
    final cancellation = _roundCancellation = SyncCancellation();
    final future = _runUntilSettled(cancellation);
    _running = future;
    _setProgress(
      SyncProgress(
        running: true,
        last: _progress.last,
        lastSuccessAt: _progress.lastSuccessAt,
      ),
    );
    SyncResult? finished;
    try {
      result = finished = await future;
    } finally {
      _running = null;
      _roundCancellation = null;
      _setProgress(
        SyncProgress(
          last: finished ?? _progress.last,
          lastSuccessAt: finished != null && finished.succeeded
              ? _clock()
              : _progress.lastSuccessAt,
        ),
      );
    }
    // Pedido que chegou depois da última volta, mas antes de a trava ser
    // liberada: atende agora para o item não ficar parado até o próximo
    // gatilho.
    if (_rerunRequested && !result.interrupted && !_paused) {
      _rerunRequested = false;
      _trigger();
    }
    _scheduleRetry(result);
    return result;
  }

  void _trigger() {
    unawaited(
      sync().then<void>(
        (_) {},
        onError: (Object error, StackTrace stack) => developer.log(
          'falha ao processar a outbox',
          name: 'kym.sync',
          error: error,
          stackTrace: stack,
        ),
      ),
    );
  }

  void _scheduleRetry(SyncResult result) {
    if (_paused) return;
    final next = result.nextRetryAt;
    if (!result.interrupted) {
      _cancelRetry();
    } else {
      // A rodada parou no meio (sem rede, sem sessão) e não viu a fila toda:
      // o agendamento que já existia continua valendo. Só é antecipado se a
      // rodada achou uma tentativa mais cedo.
      final current = _retryAt;
      if (current != null && (next == null || !next.isBefore(current))) {
        return;
      }
    }
    // Sem gatilhos ligados (testes, app sem sessão), quem acorda a fila é a
    // próxima chamada a [sync].
    if (next == null || _subscriptions.isEmpty) return;
    _cancelRetry();
    _retryAt = next;
    final wait = next.difference(_clock());
    _retryTimer = Timer(wait.isNegative ? Duration.zero : wait, () {
      _retryTimer = null;
      _retryAt = null;
      _trigger();
    });
  }

  void _cancelRetry() {
    _retryTimer?.cancel();
    _retryTimer = null;
    _retryAt = null;
  }

  static const _pausedInterruption =
      SyncNetworkException('sincronização pausada');

  Future<SyncResult> _runUntilSettled(SyncCancellation cancellation) async {
    var total = const SyncResult();
    do {
      _rerunRequested = false;
      total = total + await _runOnce(cancellation);
    } while (_rerunRequested && !total.interrupted && !_paused);
    return total;
  }

  Future<SyncResult> _runOnce(SyncCancellation cancellation) async {
    final userId = await _remote.currentUserId();
    if (userId == null) {
      return const SyncResult(
        interruptedBy: SyncNetworkException('sem sessão'),
      );
    }

    // Só uma rodada roda por vez, então o que está em `processing` agora é
    // sobra de um app fechado no meio do envio.
    await _outbox.resetProcessing();

    final maxAttempts = _retryPolicy.maxAttempts;
    final blocked = <String>{
      for (final entry in await _outbox.listExhausted(maxAttempts: maxAttempts))
        entry.entityId,
    };
    final items = await _outbox.listRetryable(maxAttempts: maxAttempts);

    var sent = 0;
    var failed = 0;
    var skipped = 0;
    var conflicts = 0;
    // Próxima tentativa de cada item, pelo id. Um item descartado depois por
    // conflito sai daqui e não agenda nada.
    final retries = <int, DateTime>{};
    // Próxima tentativa dos arquivos das fotos (B23).
    DateTime? fileRetryAt;
    DateTime? nextRetryAt() => retries.values.fold<DateTime?>(
          fileRetryAt,
          (earliest, at) =>
              earliest == null || at.isBefore(earliest) ? at : earliest,
        );
    // Rodada parada pela pausa, com o que já foi feito até aqui.
    SyncResult pausedResult({PullResult? pulled, String? pullError}) =>
        SyncResult(
          sent: sent,
          failed: failed,
          skipped: skipped,
          conflicts: conflicts,
          interruptedBy: _pausedInterruption,
          nextRetryAt: nextRetryAt(),
          pulled: pulled,
          pullError: pullError,
        );
    // Itens descartados junto com o registro de que dependiam.
    final discarded = <int>{};

    // Item preso a outro (registro pai, item anterior do mesmo registro, dono
    // deslogado) não agenda nada: quem o destrava é o agendamento do outro.
    // Agendar um item preso e já vencido faria o timer disparar sem parar.
    void noteRetry(OutboxEntry entry, {int extraAttempts = 0}) {
      final at = _retryPolicy.nextAttemptAt(
        entry.attempts + extraAttempts,
        entry.lastAttemptAt ?? _clock(),
      );
      if (at != null) retries[entry.id] = at;
    }

    for (final entry in items) {
      if (_paused) return pausedResult();
      if (discarded.contains(entry.id)) continue;

      // Item de outro usuário: o RLS exige que o dono esteja logado, então ele
      // espera o dono voltar e segura o que depende dele. Itens sem dono são
      // anteriores à v2 do banco e vão com quem estiver logado.
      if (entry.userId != null && entry.userId != userId) {
        skipped++;
        blocked.add(entry.entityId);
        continue;
      }

      if (blocked.contains(entry.entityId)) {
        skipped++;
        continue;
      }

      // Antes do mapeamento, para um payload inválido também esperar a vez.
      if (entry.status == OutboxStatus.failed &&
          !_retryPolicy.isDue(entry.attempts, entry.lastAttemptAt, _clock())) {
        skipped++;
        blocked.add(entry.entityId);
        noteRetry(entry);
        continue;
      }

      final RemoteOperation operation;
      try {
        operation = _mapper.toRemote(entry);
      } on FormatException catch (e) {
        await _outbox.markFailed(
          entry.id,
          'payload inválido: ${e.message}',
          at: _clock(),
        );
        failed++;
        blocked.add(entry.entityId);
        if (entry.attempts + 1 < maxAttempts) {
          noteRetry(
            entry.copyWith(lastAttemptAt: Value(_clock())),
            extraAttempts: 1,
          );
        }
        continue;
      }

      if (_mapper.referencedIds(operation).any(blocked.contains)) {
        skipped++;
        blocked.add(entry.entityId);
        continue;
      }

      final startedAt = _clock();
      // Descartado pelo usuário depois que a fila foi lida.
      if (!await _outbox.markProcessing(entry.id)) continue;
      try {
        await cancellation.guard(_remote.push(operation));
      } on SyncNetworkException catch (e) {
        await _outbox.release(entry.id, entry.status);
        return SyncResult(
          sent: sent,
          failed: failed,
          skipped: skipped,
          conflicts: conflicts,
          interruptedBy: e,
          nextRetryAt: nextRetryAt(),
        );
      } on SyncConflictException catch (e) {
        // Não adianta tentar de novo: a versão do servidor vence (B22).
        // Se o registro saiu do alcance, o que depende dele também não vai
        // passar, e enquanto estiver na fila o protegeria da baixada.
        final dependents = e.unreachable
            ? await _dependentsOf(entry)
            : const <OutboxEntry>[];
        await _outbox.markConflict(
          entry,
          e.message,
          remoteTable: operation.table,
          at: startedAt,
          // Itens sem dono (anteriores à v2) vão com quem está logado.
          userId: entry.userId ?? userId,
          discard: [for (final d in dependents) d.id],
        );
        for (final d in dependents) {
          discarded.add(d.id);
          retries.remove(d.id);
        }
        conflicts++;
        continue;
      } catch (e) {
        await _outbox.markFailed(entry.id, _describe(e), at: startedAt);
        failed++;
        blocked.add(entry.entityId);
        if (entry.attempts + 1 < maxAttempts) {
          noteRetry(
            entry.copyWith(lastAttemptAt: Value(startedAt)),
            extraAttempts: 1,
          );
        }
        continue;
      }
      await _outbox.markDoneAndSynced(entry, _clock());
      sent++;
    }

    await _outbox.purgeDone(olderThan: _clock().subtract(doneRetention));

    if (_paused) return pausedResult();

    final puller = _puller;
    PullResult? pulled;
    String? pullError;
    if (puller != null) {
      final full = _fullPullRequested;
      _fullPullRequested = false;
      try {
        pulled = await puller.pull(
          full: full,
          userId: userId,
          cancellation: cancellation,
        );
      } on SyncNetworkException catch (e) {
        _fullPullRequested = _fullPullRequested || full;
        return SyncResult(
          sent: sent,
          failed: failed,
          skipped: skipped,
          conflicts: conflicts,
          interruptedBy: e,
          nextRetryAt: nextRetryAt(),
        );
      } catch (e) {
        // Erro do servidor ou linha inválida: o que já foi gravado fica, e a
        // próxima rodada continua da marca salva.
        _fullPullRequested = _fullPullRequested || full;
        pullError = _describe(e);
      }
    }

    // Arquivos das fotos (B23): depois da fila, porque a linha da foto precisa
    // estar no servidor antes do arquivo, e depois da baixada, para um envio
    // lento ou interrompido não atrasar nem impedir as novidades do servidor
    // (e para não subir a foto que a baixada acabou de apagar).
    var uploaded = 0;
    var uploadFailed = 0;
    SyncNetworkException? uploadInterruptedBy;
    final uploader = _uploader;
    if (_paused) return pausedResult(pulled: pulled, pullError: pullError);
    if (uploader != null) {
      final files = await uploader.run(
        userId: userId,
        cancellation: cancellation,
      );
      uploaded = files.uploaded;
      uploadFailed = files.failed;
      fileRetryAt = files.nextRetryAt;
      uploadInterruptedBy = files.interruptedBy;
    }
    final signatureUploader = _signatureUploader;
    if (signatureUploader != null && uploadInterruptedBy == null) {
      final files = await signatureUploader.run(userId: userId);
      uploaded += files.uploaded;
      uploadFailed += files.failed;
      uploadInterruptedBy = files.interruptedBy;
      final signatureRetryAt = files.nextRetryAt;
      if (signatureRetryAt != null &&
          (fileRetryAt == null || signatureRetryAt.isBefore(fileRetryAt))) {
        fileRetryAt = signatureRetryAt;
      }
    }

    return SyncResult(
      sent: sent,
      failed: failed,
      skipped: skipped,
      conflicts: conflicts,
      uploaded: uploaded,
      uploadFailed: uploadFailed,
      uploadInterruptedBy: uploadInterruptedBy,
      nextRetryAt: nextRetryAt(),
      pulled: pulled,
      pullError: pullError,
    );
  }

  /// Outros itens não enviados do mesmo registro de [entry] ou que apontam
  /// para ele (por exemplo, fotos da ordem).
  Future<List<OutboxEntry>> _dependentsOf(OutboxEntry entry) async {
    final id = entry.entityId;
    return [
      for (final other in await _outbox.listUnsent())
        if (other.id != entry.id &&
            (other.entityId == id || _references(other, id)))
          other,
    ];
  }

  bool _references(OutboxEntry entry, String id) {
    try {
      return _mapper.referencedIds(_mapper.toRemote(entry)).contains(id);
    } on FormatException {
      return false;
    }
  }

  static String _describe(Object error) =>
      error is SyncException ? error.toString() : 'erro inesperado: $error';
}
