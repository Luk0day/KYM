import '../../../auth/domain/entities/user_role.dart';

extension DashboardPermissions on UserRole {
  /// Os gráficos servem ao gestor acompanhar a equipe; para o técnico os
  /// contadores bastam e a tela fica mais curta.
  bool get seesDashboardCharts => this == UserRole.gestor;
}
