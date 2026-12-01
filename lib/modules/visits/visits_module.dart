import 'package:flutter_modular/flutter_modular.dart';

import 'domain/services/visit_clock.dart';
import 'domain/usecases/visit_usecases.dart';

/// Check-in e check-out (B33). As rotas ficam na casca, no `HomeModule`.
/// Exige `VisitRepository` e `StoreRepository` no `AppModule`.
class VisitsModule extends Module {
  VisitsModule({this.clock = const VisitClock()});

  final VisitClock clock;

  @override
  void register(ModularContext c) {
    c
      ..addInstance<VisitClock>(clock)
      ..addLazySingleton<ResolveStoreVisit>(ResolveStoreVisit.new)
      ..addLazySingleton<CheckIn>(CheckIn.new)
      ..addLazySingleton<CheckOut>(CheckOut.new)
      ..addLazySingleton<WatchCurrentVisit>(WatchCurrentVisit.new);
  }
}
