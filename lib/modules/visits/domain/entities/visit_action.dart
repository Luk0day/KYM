import '../../../stores/domain/entities/store.dart';
import 'visit.dart';

/// O que a leitura do QR da loja faz, conforme a visita aberta do técnico.
sealed class VisitAction {
  const VisitAction(this.store);

  /// Loja do QR lido.
  final Store store;
}

/// Nenhuma visita aberta: faz o check-in.
final class VisitCheckIn extends VisitAction {
  const VisitCheckIn(super.store);
}

/// Visita aberta nesta loja: pergunta se encerra.
final class VisitCheckOut extends VisitAction {
  const VisitCheckOut(super.store, this.visit);

  final Visit visit;
}

/// Visita aberta em outra loja: avisa e oferece encerrá-la antes do check-in.
final class VisitSwitchStore extends VisitAction {
  const VisitSwitchStore(super.store, this.openVisit, this.openStoreName);

  final Visit openVisit;

  /// Nome da loja da visita aberta; nulo se ela não está no banco local.
  final String? openStoreName;
}
