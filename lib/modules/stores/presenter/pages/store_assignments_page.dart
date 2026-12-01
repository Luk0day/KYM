import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../shared/presenter/widgets/kym_banner.dart';
import '../../../../shared/presenter/widgets/kym_button.dart';
import '../../../../shared/presenter/widgets/kym_form_scaffold.dart';
import '../../../auth/domain/entities/user_role.dart';
import '../../domain/entities/assignable_user.dart';
import '../controllers/store_assignments_controller.dart';

const String assignmentsTitle = 'Técnicos e lojistas';
const String assignmentsSaveLabel = 'Salvar atribuições';
const String assignmentsOfflineMessage =
    'Sem conexão. A lista de técnicos e lojistas precisa de internet; '
    'conecte-se e tente de novo.';
const String assignmentsErrorMessage =
    'Não foi possível carregar os usuários. Tente novamente.';
const String assignmentsSaveError =
    'Não foi possível salvar as atribuições. Tente novamente.';
const String assignmentsNotFound = 'Loja não encontrada.';
const String assignmentsSavedMessage =
    'Atribuições salvas. Valem para cada pessoa depois da sincronização dela.';
const String assignmentsUnchangedMessage = 'Nenhuma alteração para salvar.';
const String assignmentsDiscardedMessage =
    'Alterações que não subiram foram descartadas. Vale a lista salva.';
const String assignmentsFailedRowLabel = 'Alteração não enviada';

/// Aviso das alterações que esgotaram as tentativas de envio.
String assignmentsFailedMessage(List<String> names) =>
    'Não foi possível enviar a última alteração de ${names.join(', ')}. '
    'A lista mostra o que está valendo no servidor: marque de novo e salve '
    'para refazer.';

/// Atribuição de técnicos e lojistas a uma loja (B29), só para o gestor e só
/// online. Sem atribuição, um técnico novo não vê a loja.
class StoreAssignmentsPage extends StatefulWidget {
  const StoreAssignmentsPage({
    super.key,
    required this.storeId,
    required this.controller,
    required this.onBack,
    required this.onSaved,
  });

  final String storeId;
  final StoreAssignmentsController controller;
  final VoidCallback onBack;
  final VoidCallback onSaved;

  @override
  State<StoreAssignmentsPage> createState() => _StoreAssignmentsPageState();
}

class _StoreAssignmentsPageState extends State<StoreAssignmentsPage> {
  StoreAssignmentsController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _controller.load(widget.storeId);
  }

  Future<void> _save() async {
    final changes = await _controller.save();
    if (changes == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _controller.discardedFailed
              ? assignmentsDiscardedMessage
              : changes == 0
              ? assignmentsUnchangedMessage
              : assignmentsSavedMessage,
        ),
      ),
    );
    widget.onSaved();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final ready = _controller.status == StoreAssignmentsStatus.ready;
        return KymFormScaffold(
          backLabel: _controller.storeName ?? 'Voltar',
          onBack: widget.onBack,
          title: assignmentsTitle,
          subtitle: _controller.storeName,
          hasUnsavedChanges: _controller.isDirty,
          body: _body(),
          footer: ready
              ? KymButton(
                  label: assignmentsSaveLabel,
                  isLoading: _controller.isSaving,
                  onPressed: _save,
                )
              : null,
        );
      },
    );
  }

  Widget _body() => switch (_controller.status) {
    StoreAssignmentsStatus.loading => const Center(
      child: CircularProgressIndicator(semanticsLabel: 'Carregando usuários'),
    ),
    StoreAssignmentsStatus.offline => _Message(
      icon: Icons.cloud_off_outlined,
      text: assignmentsOfflineMessage,
      action: KymButton(
        label: 'Tentar novamente',
        onPressed: _controller.retry,
      ),
    ),
    StoreAssignmentsStatus.error => _Message(
      text: assignmentsErrorMessage,
      isError: true,
      action: KymButton(
        label: 'Tentar novamente',
        onPressed: _controller.retry,
      ),
    ),
    StoreAssignmentsStatus.notFound => _Message(
      text: assignmentsNotFound,
      action: KymButton(label: 'Voltar', onPressed: widget.onBack),
    ),
    StoreAssignmentsStatus.ready => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_controller.saveFailed) ...[
            const KymBanner(message: assignmentsSaveError),
            const SizedBox(height: 16),
          ],
          if (_controller.failedNames case final names
              when names.isNotEmpty) ...[
            KymBanner(message: assignmentsFailedMessage(names)),
            const SizedBox(height: 16),
          ],
          Text(
            'Marque quem atende esta loja. Quem não estiver marcado não vê a '
            'loja nem os equipamentos dela.',
            style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
          ),
          _Section(
            title: 'Técnicos',
            emptyText: 'Nenhum técnico cadastrado.',
            users: _controller.usersWith(UserRole.tecnico),
            controller: _controller,
          ),
          _Section(
            title: 'Lojistas',
            emptyText: 'Nenhum lojista cadastrado.',
            users: _controller.usersWith(UserRole.lojista),
            controller: _controller,
          ),
        ],
      ),
    ),
  };
}

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.emptyText,
    required this.users,
    required this.controller,
  });

  final String title;
  final String emptyText;
  final List<AssignableUser> users;
  final StoreAssignmentsController controller;

  @override
  Widget build(BuildContext context) {
    final count = users.where((u) => controller.isSelected(u.id)).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        Semantics(
          header: true,
          label: '$title, $count de ${users.length} marcados',
          excludeSemantics: true,
          child: Row(
            children: [
              Expanded(child: Text(title, style: AppTextStyles.sectionTitle)),
              Text('$count de ${users.length}', style: AppTextStyles.metadata),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (users.isEmpty)
          Text(
            emptyText,
            style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
          )
        else
          // Material (e não DecoratedBox) para o toque da linha aparecer.
          Material(
            color: AppColors.surface,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radius),
              side: const BorderSide(color: AppColors.border),
            ),
            child: Column(
              children: [
                for (var i = 0; i < users.length; i++) ...[
                  if (i > 0) const Divider(height: 1, color: AppColors.border),
                  CheckboxListTile(
                    value: controller.isSelected(users[i].id),
                    onChanged: controller.isSaving
                        ? null
                        : (v) => controller.toggle(users[i].id, v ?? false),
                    activeColor: AppColors.primary,
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    title: Text(
                      users[i].name.isEmpty ? 'Sem nome' : users[i].name,
                      style: AppTextStyles.body,
                    ),
                    subtitle: controller.hasFailed(users[i].id)
                        ? Text(
                            assignmentsFailedRowLabel,
                            style: AppTextStyles.metadata.copyWith(
                              color: AppColors.textPrimary,
                            ),
                          )
                        : null,
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.text,
    required this.action,
    this.icon,
    this.isError = false,
  });

  final String text;
  final Widget action;
  final IconData? icon;
  final bool isError;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      if (icon != null) ...[
        ExcludeSemantics(
          child: Icon(icon, size: 40, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 12),
      ],
      if (isError)
        KymBanner(message: text)
      else
        Text(
          text,
          textAlign: TextAlign.center,
          style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
        ),
      const SizedBox(height: 16),
      action,
    ],
  );
}
