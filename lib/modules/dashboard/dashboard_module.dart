import 'package:flutter_modular/flutter_modular.dart';

import 'domain/usecases/build_dashboard.dart';

class DashboardModule extends Module {
  @override
  void register(ModularContext c) {
    c.addLazySingleton<BuildDashboard>(BuildDashboard.new);
  }
}
