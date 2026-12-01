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
import '../dashboard/domain/usecases/build_dashboard.dart';
import '../dashboard/domain/usecases/build_done_by_week.dart';
import '../dashboard/presenter/controllers/dashboard_controller.dart';
import '../dashboard/presenter/pages/dashboard_page.dart';
import '../equipment/domain/repositories/equipment_repository.dart';
import '../equipment/presenter/controllers/equipment_detail_controller.dart';
import '../equipment/presenter/controllers/equipment_form_controller.dart';
import '../equipment/presenter/controllers/equipment_list_controller.dart';
import '../equipment/presenter/pages/equipment_detail_page.dart';
import '../equipment/presenter/pages/equipment_form_page.dart';
import '../equipment/presenter/utils/equipment_messages.dart';
import '../orders/domain/entities/maintenance_order.dart';
import '../orders/domain/usecases/duplicate_preventive.dart';
import '../orders/domain/usecases/maintenance_record_usecases.dart';
import '../orders/domain/usecases/schedule_preventive.dart';
import '../orders/domain/usecases/signature_usecases.dart';
import '../orders/presenter/controllers/maintenance_record_controller.dart';
import '../orders/presenter/controllers/schedule_preventive_controller.dart';
import '../orders/presenter/controllers/signature_capture_controller.dart';
import '../orders/presenter/pages/maintenance_record_page.dart';
import '../orders/presenter/pages/signature_capture_page.dart';
import '../orders/presenter/widgets/schedule_preventive_sheet.dart';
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
import '../reminders/domain/usecases/reminder_usecases.dart';
import '../reminders/presenter/controllers/reminders_coordinator.dart';
import '../reminders/presenter/widgets/reminder_permission_dialog.dart';
import '../scanner/scanner_routes.dart';
import '../stores/domain/repositories/store_repository.dart';
import '../stores/domain/usecases/watch_store_code_rejected.dart';
import '../stores/domain/usecases/watch_store_detail.dart';
import '../stores/presenter/controllers/store_assignments_controller.dart';
import '../stores/presenter/controllers/store_detail_controller.dart';
import '../stores/presenter/controllers/store_form_controller.dart';
import '../stores/presenter/controllers/stores_controller.dart';
import '../stores/presenter/pages/store_assignments_page.dart';
import '../stores/presenter/pages/store_detail_page.dart';
import '../stores/presenter/pages/store_form_page.dart';
import '../stores/presenter/pages/stores_page.dart';
import '../photos/domain/usecases/order_photo_usecases.dart';
import '../photos/presenter/controllers/order_photos_controller.dart';
import '../scanner/domain/usecases/open_app_settings.dart';
import '../sync/presenter/controllers/sync_status_controller.dart';
import '../sync/presenter/widgets/sync_status_badge.dart';
import '../technicians/domain/usecases/list_store_technicians.dart';
import '../visits/domain/services/visit_clock.dart';
import '../visits/domain/usecases/visit_usecases.dart';
import '../visits/presenter/controllers/current_visit_controller.dart';
import '../visits/presenter/controllers/store_visit_controller.dart';
import '../visits/presenter/pages/store_visit_page.dart';
import 'home_routes.dart';
import 'presenter/pages/shell_page.dart';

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

  static bool get _canSchedule =>
      _currentRole()?.canScheduleMaintenance ?? false;

  /// Abre a folha de agendamento (B44) e confirma com um aviso ao salvar.
  static Future<void> _openSchedule(
    BuildContext context,
    ScheduleRequest request,
  ) async {
    final clock = inject<AgendaClock>();
    final order = await showSchedulePreventiveSheet(
      context,
      createController: () => SchedulePreventiveController(
        schedule: inject<SchedulePreventive>(),
        duplicate: inject<DuplicatePreventive>(),
        listTechnicians: inject<ListStoreTechnicians>(),
        stores: inject<StoreRepository>(),
        equipment: inject<EquipmentRepository>(),
        user: _currentUser(),
        request: request,
        clock: clock.now,
      ),
    );
    final when = order?.scheduledFor;
    if (when == null || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Preventiva agendada para ${formatDate(when)}.')),
    );
  }

  /// Indicador global de sincronização (B21), no topo do Painel, das Lojas e
  /// do Perfil.
  static Widget _syncBadge() =>
      SyncStatusBadge(controller: inject<SyncStatusController>());

  static String? _authGuard(RouteState state) =>
      _currentRole() == null ? AuthRoutes.login : null;

  /// Check-in e check-out são só do técnico.
  static String? _visitGuard(RouteState state) {
    final role = _currentRole();
    if (role == null) return AuthRoutes.login;
    return role.canCheckIn ? null : _initialRoute(role);
  }

  /// Cadastro de lojas e equipamentos (B29): só o gestor. A RLS também só
  /// aceita a escrita dele.
  static final ModularGuard _managerGuard = RoleGuard(
    allowed: {
      for (final role in UserRole.values)
        if (role.canEditStores) role,
    },
    currentRole: _currentRole,
    fallbackRoute: _initialRoute,
  ).call;

  static bool _canManage() => _currentRole()?.canEditStores ?? false;

  /// Abre o cadastro de loja; ao criar, mostra os detalhes da loja nova.
  static Future<void> _createStore(BuildContext context) async {
    final id = await context.pushNamed<String>(HomeRoutes.novaLoja);
    if (id != null && context.mounted) {
      await context.pushNamed(HomeRoutes.loja(id));
    }
  }

  static String? _shellGuard(RouteState state) {
    final role = _currentRole();
    if (role == null) return AuthRoutes.login;
    final path = state.uri.path;
    if (path == HomeRoutes.root || path == '${HomeRoutes.root}/') {
      return _initialRoute(role);
    }
    return null;
  }

  /// Na abertura da casca (B49): liga os lembretes, abre o lembrete que
  /// iniciou o app e, na primeira vez, explica e pede a permissão.
  static Future<void> _onShellShown(BuildContext context) async {
    final reminders = inject<RemindersCoordinator>()..start();
    await reminders.openLaunchTarget();
    final user = inject<SessionController>().user;
    if (user == null || !context.mounted) return;
    final permission = inject<AskReminderPermission>();
    await askReminderPermissionOnce(
      context,
      shouldExplain: () => permission.shouldExplain(user),
      request: permission.call,
      decline: permission.decline,
    );
  }

  /// Fecha a visita e mostra os detalhes da loja. Se eles já estão embaixo (o
  /// check-in começou lá), só volta, sem empilhar a mesma tela.
  static void _openStore(BuildContext context, String storeId) {
    final store = HomeRoutes.loja(storeId);
    String? below;
    context.popUntil((state) {
      if (HomeRoutes.isVisita(state.uri.path)) return false;
      below = state.uri.path;
      return true;
    });
    if (below != store) context.pushNamed(store);
  }

  static void _visitRoute(
    ModularContext c,
    String path,
    StoreVisitEntry entry,
  ) => c.route(
    path,
    guards: [_visitGuard],
    provide: (scoped) {
      scoped.addChangeNotifier<StoreVisitController>(
        (ResolveStoreVisit resolve, CheckIn checkIn, CheckOut checkOut) {
          final user = _currentUser();
          return StoreVisitController(
            resolve,
            checkIn,
            checkOut,
            technicianId: user.id,
            role: user.role,
            entry: entry,
          );
        },
      );
    },
    child: (context, state) {
      final storeId = state.params['id']!;
      return StoreVisitPage(
        storeId: storeId,
        controller: context.read<StoreVisitController>(),
        clock: inject<VisitClock>(),
        onDone: () => context.pop(),
        onOpenStore: () => _openStore(context, storeId),
      );
    },
  );

  @override
  void register(ModularContext c) {
    // Visita (B33): a entrada pelo QR é separada da do check-out, que nunca
    // faz check-in.
    _visitRoute(c, HomeRoutes.visitaCheckInPath, StoreVisitEntry.qrCode);
    _visitRoute(c, HomeRoutes.visitaCheckOutPath, StoreVisitEntry.checkOut);

    c
      // Detalhe da loja (B26): por cima da casca, com voltar.
      ..route(
        HomeRoutes.lojaPath,
        guards: [_guard(AppDestination.lojas)],
        provide: (scoped) {
          scoped
            ..addChangeNotifier<StoreDetailController>(
              (WatchStoreDetail watch, WatchStoreCodeRejected rejected) =>
                  StoreDetailController(watch, watchCodeRejected: rejected),
            )
            ..addChangeNotifier<EquipmentListController>(
              EquipmentListController.new,
            )
            ..addChangeNotifier<CurrentVisitController>(
              (WatchCurrentVisit watch) => CurrentVisitController(
                watch,
                technicianId: (_currentRole()?.canCheckIn ?? false)
                    ? inject<SessionController>().user?.id
                    : null,
              ),
            );
        },
        child: (context, state) {
          final storeId = state.params['id']!;
          final manage = _canManage();
          return StoreDetailPage(
            storeId: storeId,
            controller: context.read<StoreDetailController>(),
            equipmentController: context.read<EquipmentListController>(),
            visitController: context.read<CurrentVisitController>(),
            canCheckIn: _currentRole()?.canCheckIn ?? false,
            onBack: () => context.pop(),
            onEquipmentSelected: (equipment) =>
                context.pushNamed(HomeRoutes.equipamento(equipment.id)),
            // O check-in exige ler o QR da loja (prova de presença).
            onCheckIn: () => context.pushNamed(ScannerRoutes.root),
            onCheckOut: () =>
                context.pushNamed(HomeRoutes.visitaCheckOut(storeId)),
            visitClock: inject<VisitClock>(),
            onEdit: manage
                ? () => context.pushNamed(HomeRoutes.editarLoja(storeId))
                : null,
            onManageAssignments: manage
                ? () => context.pushNamed(HomeRoutes.atribuicoes(storeId))
                : null,
            onAddEquipment: manage
                ? () => context.pushNamed(HomeRoutes.novoEquipamento(storeId))
                : null,
          );
        },
      )
      // Cadastro do gestor (B29).
      ..route(
        HomeRoutes.novaLojaPath,
        guards: [_managerGuard],
        provide: (scoped) {
          scoped.addChangeNotifier<StoreFormController>(
            StoreFormController.new,
          );
        },
        child: (context, _) => StoreFormPage(
          controller: context.read<StoreFormController>(),
          onBack: () => context.pop(),
          onSaved: (store) => context.pop(store.id),
        ),
      )
      ..route(
        HomeRoutes.editarLojaPath,
        guards: [_managerGuard],
        provide: (scoped) {
          scoped.addChangeNotifier<StoreFormController>(
            StoreFormController.new,
          );
        },
        child: (context, state) => StoreFormPage(
          storeId: state.params['id']!,
          controller: context.read<StoreFormController>(),
          onBack: () => context.pop(),
          onSaved: (_) => context.pop(),
        ),
      )
      ..route(
        HomeRoutes.atribuicoesPath,
        guards: [_managerGuard],
        provide: (scoped) {
          scoped.addChangeNotifier<StoreAssignmentsController>(
            StoreAssignmentsController.new,
          );
        },
        child: (context, state) => StoreAssignmentsPage(
          storeId: state.params['id']!,
          controller: context.read<StoreAssignmentsController>(),
          onBack: () => context.pop(),
          onSaved: () => context.pop(),
        ),
      )
      ..route(
        HomeRoutes.novoEquipamentoPath,
        guards: [_managerGuard],
        provide: (scoped) {
          scoped.addChangeNotifier<EquipmentFormController>(
            EquipmentFormController.new,
          );
        },
        child: (context, state) => EquipmentFormPage(
          storeId: state.params['id']!,
          controller: context.read<EquipmentFormController>(),
          onBack: () => context.pop(),
          onSaved: (_) => context.pop(),
        ),
      )
      ..route(
        HomeRoutes.editarEquipamentoPath,
        guards: [_managerGuard],
        provide: (scoped) {
          scoped.addChangeNotifier<EquipmentFormController>(
            EquipmentFormController.new,
          );
        },
        child: (context, state) => EquipmentFormPage(
          equipmentId: state.params['id']!,
          controller: context.read<EquipmentFormController>(),
          onBack: () => context.pop(),
          onSaved: (_) => context.pop(),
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
          final id = state.params['id']!;
          final role = user?.role ?? UserRole.lojista;
          final controller = context.read<EquipmentDetailController>();
          return EquipmentDetailPage(
            equipmentId: id,
            controller: controller,
            role: role,
            currentUserId: user?.id,
            onBack: () => context.pop(),
            onRegisterMaintenance: (orderId) => context.pushNamed(
              HomeRoutes.registro(orderId),
              arguments: controller.detail?.equipment.name,
            ),
            onEdit: role.canEditEquipment
                ? () => context.pushNamed(HomeRoutes.editarEquipamento(id))
                : null,
            onSchedulePreventive: _canSchedule
                ? () => _openSchedule(
                    context,
                    ScheduleFromEquipment(state.params['id']!),
                  )
                : null,
            onDuplicatePreventive: _canSchedule
                ? (MaintenanceOrder order) =>
                      _openSchedule(context, DuplicateOrder(order))
                : null,
          );
        },
      )
      // Registro de manutenção (B36): qualquer perfil logado abre; só o
      // técnico atribuído edita, os demais leem.
      ..route(
        HomeRoutes.registroPath,
        guards: [_authGuard],
        provide: (scoped) {
          scoped.addChangeNotifier<MaintenanceRecordController>(
            (
              WatchMaintenanceRecord watch,
              StartOrder start,
              ToggleChecklistItem toggle,
              SaveOrderNotes saveNotes,
              SubmitOrderDraft submit,
              SessionController session,
              WatchOrderSignature watchSignature,
              DiscardSignature discardSignature,
            ) => MaintenanceRecordController(
              watch,
              start,
              toggle,
              saveNotes,
              submit,
              session,
              watchSignature: watchSignature,
              discardSignature: discardSignature,
            ),
          );
          scoped.addChangeNotifier<OrderPhotosController>(
            (
              WatchOrderPhotos watch,
              AddOrderPhoto add,
              RemoveOrderPhoto remove,
              RecoverLostOrderPhoto recover,
              OpenAppSettings openSettings,
            ) => OrderPhotosController(
              watch,
              add,
              remove,
              recover,
              openSettings,
              userId: inject<SessionController>().user?.id,
            ),
          );
        },
        child: (context, state) => MaintenanceRecordPage(
          photosController: context.read<OrderPhotosController>(),
          orderId: state.params['id']!,
          controller: context.read<MaintenanceRecordController>(),
          backLabel: switch (state.arguments) {
            final String label => label,
            _ => 'Voltar',
          },
          onBack: () => context.pop(),
          onConclude: () =>
              context.pushNamed(HomeRoutes.assinatura(state.params['id']!)),
        ),
      )
      ..route(
        HomeRoutes.assinaturaPath,
        guards: [_authGuard],
        provide: (scoped) {
          scoped.addChangeNotifier<SignatureCaptureController>(
            (
              WatchMaintenanceRecord watch,
              WatchOrderSignature watchSignature,
              SaveSignature save,
              SessionController session,
            ) => SignatureCaptureController(
              watch,
              watchSignature,
              save,
              session,
            ),
          );
        },
        child: (context, state) => SignatureCapturePage(
          orderId: state.params['id']!,
          controller: context.read<SignatureCaptureController>(),
          onBack: () => context.pop(),
          onSaved: () => context.pop(),
        ),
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
        child: (context, _) => ShellPage(
          session: inject<SessionController>(),
          reminders: inject<RemindersCoordinator>(),
          onShown: _onShellShown,
        ),
        children: (c) => c
          ..route(
            HomeRoutes.painelPath,
            guards: [_guard(AppDestination.painel)],
            provide: (scoped) {
              scoped.addChangeNotifier<DashboardController>(
                (
                  WatchAgenda watch,
                  BuildDashboard build,
                  BuildDoneByWeek doneByWeek,
                  AgendaClock clock,
                ) => DashboardController(
                  watch,
                  build,
                  doneByWeek,
                  _currentUser(),
                  clock: clock.now,
                ),
              );
            },
            child: (context, _) => DashboardPage(
              controller: context.read<DashboardController>(),
              syncIndicator: _syncBadge(),
              onOpenAgenda: (filter) {
                inject<AgendaFilterMemory>().write(
                  _currentUser().id,
                  filter,
                  inject<AgendaClock>().now(),
                );
                context.navigate(HomeRoutes.agenda);
              },
            ),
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
              onCreateStore: _canManage() ? () => _createStore(context) : null,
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
            child: (context, _) => AgendaPage(
              // O técnico abre o registro; o detalhe da ordem do gestor é
              // outra tela.
              onOrderSelected: (_currentRole()?.canRegisterMaintenance ?? false)
                  ? (item) => context.pushNamed(
                      HomeRoutes.registro(item.order.id),
                      arguments: 'Agenda',
                    )
                  : null,
              onSchedulePreventive: _canSchedule
                  ? () => _openSchedule(context, const ScheduleFromAgenda())
                  : null,
            ),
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
                  permission: inject<AskReminderPermission>(),
                  onRemindersChanged: inject<RemindersCoordinator>().refresh,
                  testReminder: inject<ScheduleTestReminder>(),
                ),
              );
            },
            child: (context, _) => ProfilePage(
              controller: context.read<ProfileController>(),
              syncStatus: inject<SyncStatusController>(),
              syncIndicator: _syncBadge(),
            ),
          ),
      );
  }
}
