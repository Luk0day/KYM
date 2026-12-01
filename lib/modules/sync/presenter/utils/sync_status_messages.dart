import '../../../../shared/presenter/widgets/kym_sync_indicator.dart';
import '../../domain/entities/sync_conflict_notice.dart';
import '../../domain/entities/sync_status.dart';

String pendingLabel(int count) =>
    count == 1 ? '1 pendente' : '$count pendentes';

String _operations(int count) =>
    count == 1 ? '1 operação' : '$count operações';

extension SyncStatusLabels on SyncStatus {
  /// Texto do selo.
  String get label => switch (phase) {
        SyncPhase.unavailable => 'Sem sincronização',
        SyncPhase.waiting => 'Aguardando',
        SyncPhase.synced => 'Sincronizado',
        SyncPhase.pending => pendingLabel(pendingCount),
        SyncPhase.syncing => 'Sincronizando',
        SyncPhase.offline =>
          pendingCount == 0 ? 'Offline' : 'Offline · ${pendingLabel(pendingCount)}',
        SyncPhase.failed => 'Falha ao sincronizar',
        SyncPhase.conflict => discardedLabel(conflicts.length),
      };

  KymSyncTone get tone => switch (phase) {
        SyncPhase.unavailable || SyncPhase.waiting => KymSyncTone.neutral,
        SyncPhase.synced => KymSyncTone.done,
        SyncPhase.pending => KymSyncTone.pending,
        SyncPhase.syncing => KymSyncTone.busy,
        SyncPhase.offline => KymSyncTone.offline,
        SyncPhase.failed => KymSyncTone.error,
        SyncPhase.conflict => KymSyncTone.warning,
      };

  /// Explicação do resumo.
  String get description => switch (phase) {
        SyncPhase.unavailable =>
          'A sincronização está desligada neste modo do app. Os dados ficam '
              'só no aparelho.',
        SyncPhase.waiting => 'Aguardando a primeira sincronização.',
        SyncPhase.synced => 'Tudo o que você fez já está na nuvem.',
        SyncPhase.pending =>
          '${_operations(pendingCount)} esperando envio. Elas sobem sozinhas '
              'em instantes.',
        SyncPhase.syncing => 'Enviando e baixando dados.',
        SyncPhase.offline =>
          'Sem conexão com o servidor. O que você fizer fica salvo no aparelho '
              'e é enviado quando a rede voltar.',
        SyncPhase.failed => _failureDescription,
        SyncPhase.conflict =>
          'Outra pessoa mudou um registro que você também tinha alterado. A '
              'versão dela foi mantida e a sua foi descartada.',
      };

  String get _failureDescription {
    final parts = [
      if (failedCount > 0) 'O servidor recusou ${_operations(failedCount)}.',
      if (pullFailed) 'Não foi possível baixar as novidades do servidor.',
    ];
    return parts.isEmpty
        ? 'Não foi possível sincronizar com o servidor.'
        : parts.join(' ');
  }

  /// Fases em que "Tentar de novo" faz sentido.
  bool get offersRetry => switch (phase) {
        SyncPhase.failed ||
        SyncPhase.offline ||
        SyncPhase.pending ||
        SyncPhase.waiting =>
          true,
        _ => false,
      };
}

String _twoDigits(int value) => value.toString().padLeft(2, '0');

/// "hoje às 14:32", "ontem às 09:05" ou "18/11 às 21:40".
String lastSyncLabel(DateTime? at, DateTime now) {
  if (at == null) return 'Ainda não nesta sessão';
  final time = '${_twoDigits(at.hour)}:${_twoDigits(at.minute)}';
  final day = DateTime(at.year, at.month, at.day);
  final today = DateTime(now.year, now.month, now.day);
  final days = today.difference(day).inDays;
  if (days == 0) return 'hoje às $time';
  if (days == 1) return 'ontem às $time';
  return '${_twoDigits(at.day)}/${_twoDigits(at.month)} às $time';
}

String discardedLabel(int count) => count == 1
    ? '1 alteração descartada'
    : '$count alterações descartadas';

extension SyncConflictNoticeMessages on SyncConflictNotice {
  /// "A ordem de Freezer · Loja Centro foi alterada por outra pessoa."
  String get message {
    final what = switch (subject) {
      ConflictSubject.order => 'A ordem',
      ConflictSubject.store => 'A loja',
      ConflictSubject.equipment => 'O equipamento',
      ConflictSubject.photo => 'A foto',
      ConflictSubject.visit => 'A visita',
    };
    final changed = switch (subject) {
      ConflictSubject.order ||
      ConflictSubject.store ||
      ConflictSubject.photo ||
      ConflictSubject.visit =>
        'alterada',
      ConflictSubject.equipment => 'alterado',
    };
    final name = label;
    final subjectText = name == null
        ? what
        : switch (subject) {
            ConflictSubject.order => '$what de $name',
            ConflictSubject.visit => '$what em $name',
            _ => '$what $name',
          };
    return '$subjectText foi $changed por outra pessoa. A sua alteração foi '
        'descartada.';
  }
}
