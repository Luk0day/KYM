import 'package:flutter_modular/flutter_modular.dart';

import 'domain/usecases/build_dashboard.dart';
import 'domain/usecases/build_done_by_week.dart';

class DashboardModule extends Module {
  @override
  void register(ModularContext c) {
    c
      ..addLazySingleton<BuildDashboard>(BuildDashboard.new)
      ..addLazySingleton<BuildDoneByWeek>(BuildDoneByWeek.new);
  }
}
