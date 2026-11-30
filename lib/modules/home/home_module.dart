import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';

import '../agenda/domain/usecases/build_agenda.dart';
import '../agenda/domain/usecases/watch_agenda.dart';
import '../agenda/presenter/controllers/agenda_controller.dart';
import '../agenda/presenter/pages/agenda_page.dart';
import '../agenda/presenter/utils/agenda_clock.dart';
import '../auth/auth_routes.dart';
import '../auth/domain/entities/authenticated_user.dart';
import '../auth/domain/entities/user_role.dart';
import '../auth/domain/entities/user_role_permissions.dart';
import '../auth/presenter/controllers/session_controller.dart';
import '../auth/presenter/guards/role_guard.dart';
import '../auth/presenter/utils/user_role_label.dart';
import '../equipment/presenter/controllers/equipment_detail_controller.dart';
import '../equipment/presenter/controllers/equipment_list_controller.dart';
import '../equipment/presenter/pages/equipment_detail_page.dart';
import '../profile/domain/services/app_version_provider.dart';
import '../profile/domain/usecases/notification_preference.dart';
import '../profile/domain/usecases/prepare_sign_out.dart';
import '../profile/domain/usecases/sync_now.dart';
import '../profile/presenter/controllers/profile_controller.dart';
import '../profile/presenter/pages/profile_page.dart';
import '../qr_codes/presenter/controllers/qr_stores_controller.dart';
import '../qr_codes/presenter/controllers/store_qr_codes_controller.dart';
import '../qr_codes/presenter/pages/qr_codes_page.dart';
import '../qr_codes/presenter/pages/store_qr_codes_page.dart';
import '../stores/presenter/controllers/store_detail_controller.dart';
import '../stores/presenter/controllers/stores_controller.dart';
import '../stores/presenter/pages/store_detail_page.dart';
import '../stores/presenter/pages/stores_page.dart';
import '../sync/presenter/controllers/sync_status_controller.dart';
import '../sync/presenter/widgets/sync_status_badge.dart';
import 'home_routes.dart';
import 'presenter/pages/shell_page.dart';
import 'presenter/pages/tab_placeholder_page.dart';

class HomeModule extends Module {
  @override
  String? get path => HomeRoutes.root;

  static UserRole? _currentRole() => inject<SessionController>().user?.role;

  static AuthenticatedUser _currentUser() => inject<SessionController>().user!;

  static String _initialRoute(UserRole role) =>
      HomeRoutes.of(role.initialDestination);

  static ModularGuard _guard(AppDestination destination) =>
      RoleGuard.forDestination(
        destination,
        currentRole: _currentRole,
        fallbackRoute: _initialRoute,
      ).call;

  /// Indicador global de sincronização (B21), no topo do Painel, das Lojas e
  /// do Perfil.
  static Widget _syncBadge() =>
      SyncStatusBadge(controller: inject<SyncStatusController>());

  static String? _authGuard(RouteState state) =>
      _currentRole() == null ? AuthRoutes.login : null;

  static String? _shellGuard(RouteState state) {
    final role = _currentRole();
    if (role == null) return AuthRoutes.login;
    final path = state.uri.path;
    if (path == HomeRoutes.root || path == '${HomeRoutes.root}/') {
      return _initialRoute(role);
    }
    return null;
  }

  @override
  void register(ModularContext c) {
    c
      // Detalhe da loja (B26): por cima da casca, com voltar.
      ..route(
        HomeRoutes.lojaPath,
        guards: [_guard(AppDestination.lojas)],
        provide: (scoped) {
          scoped
            ..addChangeNotifier<StoreDetailController>(
              StoreDetailController.new,
            )
            ..addChangeNotifier<EquipmentListController>(
              EquipmentListController.new,
            );
        },
        child: (context, state) => StoreDetailPage(
          storeId: state.params['id']!,
          controller: context.read<StoreDetailController>(),
          equipmentController: context.read<EquipmentListController>(),
          canCheckIn: _currentRole()?.canCheckIn ?? false,
          onBack: () => context.pop(),
          onEquipmentSelected: (equipment) =>
              context.pushNamed(HomeRoutes.equipamento(equipment.id)),
        ),
      )
      // Detalhe do equipamento (B28): qualquer perfil logado; a lista da loja
      // e o leitor de QR (B32) chegam aqui pelo id.
      ..route(
        HomeRoutes.equipamentoPath,
        guards: [_authGuard],
        provide: (scoped) {
          scoped.addChangeNotifier<EquipmentDetailController>(
            EquipmentDetailController.new,
          );
        },
        child: (context, state) {
          final user = inject<SessionController>().user;
          return EquipmentDetailPage(
            equipmentId: state.params['id']!,
            controller: context.read<EquipmentDetailController>(),
            role: user?.role ?? UserRole.lojista,
            currentUserId: user?.id,
            onBack: () => context.pop(),
          );
        },
      )
      // QR Codes de uma loja (B47): só o gestor, por cima da casca.
      ..route(
        HomeRoutes.qrCodesLojaPath,
        guards: [_guard(AppDestination.qrCodes)],
        provide: (scoped) {
          scoped.addChangeNotifier<StoreQrCodesController>(
            StoreQrCodesController.new,
          );
        },
        child: (context, state) => StoreQrCodesPage(
          storeId: state.params['id']!,
          controller: context.read<StoreQrCodesController>(),
          onBack: () => context.pop(),
        ),
      )
      ..route(
        '/',
        guards: [_shellGuard],
        child: (context, _) => ShellPage(session: inject<SessionController>()),
        children: (c) => c
          ..route(
            HomeRoutes.painelPath,
            guards: [_guard(AppDestination.painel)],
            child: (context, _) {
              final user = inject<SessionController>().user;
              final name = user?.displayName ?? user?.email ?? '';
              return TabPlaceholderPage(
                title: 'Olá, ${name.split(' ').first}',
                subtitle: user?.role.label,
                action: _syncBadge(),
              );
            },
          )
          ..route(
            HomeRoutes.lojasPath,
            guards: [_guard(AppDestination.lojas)],
            // O controller vive só enquanto a aba estiver aberta.
            provide: (scoped) {
              scoped.addChangeNotifier<StoresController>(StoresController.new);
            },
            child: (context, _) => StoresPage(
              controller: context.read<StoresController>(),
              onStoreSelected: (store) =>
                  context.pushNamed(HomeRoutes.loja(store.id)),
              syncIndicator: _syncBadge(),
            ),
          )
          ..route(
            HomeRoutes.agendaPath,
            guards: [_guard(AppDestination.agenda)],
            provide: (scoped) {
              scoped.addChangeNotifier<AgendaController>(
                (
                  WatchAgenda watch,
                  BuildAgenda build,
                  AgendaFilterMemory memory,
                  AgendaClock clock,
                ) => AgendaController(
                  watch,
                  build,
                  memory,
                  _currentUser(),
                  clock: clock.now,
                ),
              );
            },
            child: (context, _) => const AgendaPage(),
          )
          ..route(
            HomeRoutes.qrCodesPath,
            guards: [_guard(AppDestination.qrCodes)],
            provide: (scoped) {
              scoped.addChangeNotifier<QrStoresController>(
                QrStoresController.new,
              );
            },
            child: (context, _) => QrCodesPage(
              controller: context.read<QrStoresController>(),
              onStoreSelected: (store) =>
                  context.pushNamed(HomeRoutes.qrCodesLoja(store.id)),
            ),
          )
          ..route(
            HomeRoutes.perfilPath,
            guards: [_guard(AppDestination.perfil)],
            // O controller vive só enquanto a aba estiver aberta.
            provide: (scoped) {
              scoped.addChangeNotifier<ProfileController>(
                (
                  GetNotificationsEnabled getNotifications,
                  SetNotificationsEnabled setNotifications,
                  CountUnsentOperations countUnsent,
                  SyncBeforeSignOut syncBeforeSignOut,
                  SyncNow syncNow,
                  AppVersionProvider version,
                ) => ProfileController(
                  inject<SessionController>(),
                  getNotifications,
                  setNotifications,
                  countUnsent,
                  syncBeforeSignOut,
                  syncNow,
                  version,
                ),
              );
            },
            child: (context, _) => ProfilePage(
              controller: context.read<ProfileController>(),
              syncStatus: inject<SyncStatusController>(),
              syncIndicator: _syncBadge(),
              onSignedOut: () => context.navigate(AuthRoutes.login),
            ),
          ),
      );
  }
}
