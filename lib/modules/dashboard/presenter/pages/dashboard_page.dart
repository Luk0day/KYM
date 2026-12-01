import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../shared/presenter/navigation/tab_reselect.dart';
import '../../../../shared/presenter/widgets/kym_button.dart';
import '../../../agenda/domain/entities/agenda_filter.dart';
import '../../../auth/presenter/utils/user_role_label.dart';
import '../../domain/entities/dashboard_summary.dart';
import '../controllers/dashboard_controller.dart';
import '../utils/dashboard_texts.dart';
import '../widgets/dashboard_charts.dart';
import '../widgets/dashboard_counter_cards.dart';
import '../widgets/dashboard_visit_card.dart';

class DashboardPage extends StatefulWidget {
  const DashboardPage({
    super.key,
    required this.controller,
    required this.onOpenAgenda,
    this.syncIndicator,
  });

  final DashboardController controller;

  /// Abre a agenda com o filtro do cartão tocado.
  final ValueChanged<AgendaFilter> onOpenAgenda;

  /// Selo de sincronização do canto do cabeçalho (B21).
  final Widget? syncIndicator;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  final ScrollController _scroll = ScrollController();
  TabReselect? _reselect;

  DashboardController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _controller.start();
    _reselect = TabReselectScope.maybeOf(context)?..addListener(_onReselect);
  }

  void _onReselect() {
    _controller.refresh();
    if (_scroll.hasClients && _scroll.offset > 0) {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  void dispose() {
    _reselect?.removeListener(_onReselect);
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListenableBuilder(
          listenable: _controller,
          builder: (context, _) {
            final ready = _controller.status == DashboardStatus.ready;
            final summary = ready
                ? _controller.summary
                : DashboardSummary.empty;
            return ListView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(22, 16, 22, 24),
              children: [
                _Header(
                  user: _controller.user.displayName ?? _controller.user.email,
                  role: _controller.user.role.label,
                  visitsToday: ready ? summary.visitsToday : null,
                  syncIndicator: widget.syncIndicator,
                ),
                const SizedBox(height: 24),
                ..._buildBody(summary),
              ],
            );
          },
        ),
      ),
    );
  }

  List<Widget> _buildBody(DashboardSummary summary) {
    switch (_controller.status) {
      case DashboardStatus.loading:
        return const [
          Padding(
            padding: EdgeInsets.all(48),
            child: Center(
              child: CircularProgressIndicator(
                semanticsLabel: 'Carregando o painel',
              ),
            ),
          ),
        ];
      case DashboardStatus.error:
        return [
          _Message(
            icon: Icons.cloud_off_outlined,
            text: 'Não foi possível carregar o painel.',
            action: KymButton(
              label: 'Tentar novamente',
              variant: KymButtonVariant.secondary,
              onPressed: _controller.start,
            ),
          ),
        ];
      case DashboardStatus.ready:
        final today = _controller.now;
        return [
          DashboardCounterCards(
            summary: summary,
            onSelected: (counter) =>
                widget.onOpenAgenda(_controller.agendaFilterFor(counter)),
          ),
          const SizedBox(height: 24),
          const _SectionTitle('Próximas visitas'),
          if (summary.upcoming.isEmpty)
            const _Message(
              icon: Icons.event_available_outlined,
              text: 'Nenhuma visita agendada.',
            )
          else
            for (final item in summary.upcoming)
              DashboardVisitCard(item: item, today: today),
          if (_controller.showsCharts) ...[
            const SizedBox(height: 14),
            const _SectionTitle('Por situação'),
            DashboardSituationChart(summary: summary),
            const SizedBox(height: 24),
            const _SectionTitle('Concluídas por semana'),
            DashboardWeeklyChart(weeks: _controller.doneByWeek),
          ],
        ];
    }
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.user,
    required this.role,
    required this.visitsToday,
    required this.syncIndicator,
  });

  final String user;
  final String role;
  final int? visitsToday;
  final Widget? syncIndicator;

  @override
  Widget build(BuildContext context) {
    final visits = visitsToday;
    final subtitle = visits == null
        ? role
        : '$role · ${DashboardTexts.visitsToday(visits)}';

    return LayoutBuilder(
      builder: (context, constraints) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    'Olá, ${user.split(' ').first}',
                    style: AppTextStyles.screenTitle,
                  ),
                ),
                const SizedBox(height: 2),
                Text(subtitle, style: AppTextStyles.metadata),
              ],
            ),
          ),
          if (syncIndicator case final indicator?) ...[
            const SizedBox(width: 12),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: constraints.maxWidth / 2),
              child: indicator,
            ),
          ],
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Semantics(
        header: true,
        child: Text(text, style: AppTextStyles.sectionTitle),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text, this.action});

  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 24, 10, 16),
      child: Column(
        children: [
          Icon(icon, size: 40, color: AppColors.textSecondary),
          const SizedBox(height: 12),
          Text(
            text,
            textAlign: TextAlign.center,
            style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
          ),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    );
  }
}
