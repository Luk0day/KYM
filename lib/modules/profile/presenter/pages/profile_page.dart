import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../shared/presenter/widgets/kym_banner.dart';
import '../../../../shared/presenter/widgets/kym_button.dart';
import '../../../../shared/presenter/widgets/kym_chip.dart';
import '../../../auth/presenter/utils/user_role_label.dart';
import '../../../sync/domain/entities/sync_status.dart';
import '../../../sync/presenter/controllers/sync_status_controller.dart';
import '../../../sync/presenter/utils/sync_status_messages.dart';
import '../controllers/profile_controller.dart';
import '../widgets/sign_out_dialog.dart';

const String syncNowErrorMessage = 'Não foi possível sincronizar agora.';
const String notificationsErrorMessage =
    'Não foi possível salvar a preferência. Tente de novo.';
const String permissionDeniedMessage =
    'Permissão negada: libere as notificações do KYM nas configurações do '
    'aparelho.';
const String testReminderScheduledMessage =
    'Lembrete de teste agendado. Pode fechar o app.';
const String testReminderErrorMessage =
    'Não foi possível agendar o lembrete de teste.';

/// Perfil (B16): dados do usuário, sincronização, lembretes e sair.
class ProfilePage extends StatefulWidget {
  const ProfilePage({
    super.key,
    required this.controller,
    required this.syncStatus,
    required this.syncIndicator,
    this.clock = DateTime.now,
  });

  final ProfileController controller;

  /// Estado global da sincronização (B21).
  final SyncStatusController syncStatus;

  /// O selo de sincronização, no topo como nas outras abas.
  final Widget syncIndicator;

  /// Para o "último envio".
  final DateTime Function() clock;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage>
    with WidgetsBindingObserver {
  bool _syncFailed = false;

  ProfileController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller.load();
  }

  /// Na volta das configurações do sistema, a permissão pode ter mudado.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _controller.refreshPermission();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _syncNow() async {
    setState(() => _syncFailed = false);
    final ok = await _controller.syncNow();
    if (mounted && !ok) setState(() => _syncFailed = true);
  }

  Future<void> _signOut() async {
    var outcome = await _controller.requestSignOut();
    while (outcome is NeedsConfirmation) {
      if (!mounted) return;
      final choice = await showSignOutDialog(context, unsent: outcome.unsent);
      switch (choice) {
        case null || SignOutChoice.cancel:
          return;
        case SignOutChoice.signOutAnyway:
          outcome = await _controller.signOutAnyway();
        case SignOutChoice.syncAndSignOut:
          outcome = await _controller.syncAndSignOut();
          // Sobraram só as de outros usuários: avisar do que falta não ajuda;
          // o laço reabre o diálogo, agora sem o botão de sincronizar.
          if (outcome case NeedsConfirmation(:final unsent)
              when unsent == null || unsent.own > 0) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(stillPendingMessage(unsent))),
              );
            }
            return;
          }
      }
    }
    // SignedOut: a casca vê a sessão acabar e vai para o login, mesmo que a
    // pessoa tenha trocado de aba no meio. SignOutBusy: outra ação em
    // andamento, nada a fazer.
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([_controller, widget.syncStatus]),
          builder: (context, _) => ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            children: [
              _TitleRow(indicator: widget.syncIndicator),
              const SizedBox(height: 24),
              _UserHeader(controller: _controller),
              const SizedBox(height: 28),
              _SyncSection(
                status: widget.syncStatus,
                syncing: _controller.isSyncing,
                canSync: !_controller.isSigningOut,
                failed: _syncFailed,
                now: widget.clock(),
                onSyncNow: _syncNow,
              ),
              if (_controller.showsNotifications) ...[
                const SizedBox(height: 28),
                _NotificationsSection(controller: _controller),
              ],
              const SizedBox(height: 32),
              KymButton(
                label: 'Sair da conta',
                variant: KymButtonVariant.destructive,
                leading: const Icon(Icons.logout_rounded, size: 20),
                isLoading: _controller.isSigningOut,
                onPressed: _controller.canSignOut || _controller.isSigningOut
                    ? _signOut
                    : null,
              ),
              const SizedBox(height: 24),
              if (_controller.appVersion case final version?)
                Text(
                  'Versão $version',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.metadata,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TitleRow extends StatelessWidget {
  const _TitleRow({required this.indicator});

  final Widget indicator;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: const Text('Perfil', style: AppTextStyles.screenTitle),
            ),
          ),
          const SizedBox(width: 12),
          // Largura própria, colada à direita; com fonte grande, no máximo
          // metade da linha (o rótulo quebra).
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth / 2),
            child: indicator,
          ),
        ],
      ),
    );
  }
}

class _UserHeader extends StatelessWidget {
  const _UserHeader({required this.controller});

  final ProfileController controller;

  static const double _avatarSize = 64;

  @override
  Widget build(BuildContext context) {
    final user = controller.user;
    final name = user?.displayName?.trim();
    final hasName = name != null && name.isNotEmpty;

    return Row(
      children: [
        // As iniciais repetem o nome, que é lido logo depois.
        ExcludeSemantics(
          child: Container(
            width: _avatarSize,
            height: _avatarSize,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: AppColors.primary,
              shape: BoxShape.circle,
            ),
            child: FittedBox(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  controller.initials,
                  style: AppTextStyles.sectionTitle.copyWith(
                    color: AppColors.onPrimary,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                hasName ? name : (user?.email ?? ''),
                style: AppTextStyles.cardTitle,
              ),
              if (hasName) ...[
                const SizedBox(height: 2),
                Text(user?.email ?? '', style: AppTextStyles.metadata),
              ],
              if (user != null) ...[
                const SizedBox(height: 8),
                Semantics(
                  container: true,
                  label: 'Perfil: ${user.role.label}',
                  child: ExcludeSemantics(
                    child: KymChip(
                      label: user.role.label,
                      tone: KymChipTone.pending,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Text(text, style: AppTextStyles.sectionTitle),
    );
  }
}

class _SyncSection extends StatelessWidget {
  const _SyncSection({
    required this.status,
    required this.syncing,
    required this.canSync,
    required this.failed,
    required this.now,
    required this.onSyncNow,
  });

  final SyncStatusController status;
  final bool syncing;
  final bool canSync;
  final bool failed;
  final DateTime now;
  final VoidCallback onSyncNow;

  @override
  Widget build(BuildContext context) {
    final current = status.status;
    final available = current.phase != SyncPhase.unavailable;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionTitle('Sincronização'),
        const SizedBox(height: 8),
        Text(current.description, style: AppTextStyles.body),
        const SizedBox(height: 8),
        _InfoRow(label: 'Pendentes', value: '${current.pendingCount}'),
        _InfoRow(
          label: 'Último envio',
          value: lastSyncLabel(current.lastSuccessAt, now),
        ),
        if (failed) ...[
          const SizedBox(height: 8),
          const KymBanner(message: syncNowErrorMessage),
        ],
        const SizedBox(height: 12),
        KymButton(
          label: 'Sincronizar agora',
          variant: KymButtonVariant.secondary,
          leading: const Icon(Icons.sync_rounded, size: 20),
          isLoading: syncing,
          onPressed: available && canSync ? onSyncNow : null,
        ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: MergeSemantics(
        child: Wrap(
          spacing: 12,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Text(label, style: AppTextStyles.metadata),
            Text(value, style: AppTextStyles.fieldLabel),
          ],
        ),
      ),
    );
  }
}

class _NotificationsSection extends StatelessWidget {
  const _NotificationsSection({required this.controller});

  final ProfileController controller;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionTitle('Notificações'),
        const SizedBox(height: 4),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: controller.notificationsEnabled,
          onChanged: controller.notificationsLoaded
              ? controller.setNotificationsEnabled
              : null,
          title: const Text(
            'Lembretes de manutenção',
            style: AppTextStyles.body,
          ),
          subtitle: Text(
            controller.permissionDenied
                ? permissionDeniedMessage
                : 'Aviso no dia anterior e no dia de cada manutenção, mesmo '
                      'sem internet.',
            style: AppTextStyles.metadata,
          ),
        ),
        if (controller.notificationsFailed)
          const KymBanner(message: notificationsErrorMessage),
        if (controller.canTestReminder)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                final ok = await controller.scheduleTestReminder();
                messenger.showSnackBar(
                  SnackBar(
                    content: Text(
                      ok
                          ? testReminderScheduledMessage
                          : testReminderErrorMessage,
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.notifications_active_outlined),
              label: const Text('Testar lembrete em 10 s'),
            ),
          ),
      ],
    );
  }
}
