import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../shared/presenter/widgets/kym_banner.dart';
import '../../../../shared/presenter/widgets/kym_button.dart';
import '../../domain/services/visit_clock.dart';
import '../controllers/store_visit_controller.dart';
import '../utils/visit_time.dart';

const String visitStoreNotFoundMessage =
    'Loja não encontrada no aparelho. Sincronize os dados e tente de novo.';
const String visitNoOpenMessage =
    'Não há visita aberta nesta loja. Para fazer check-in, leia o QR da loja.';
const String visitErrorMessage =
    'Não foi possível registrar a visita. Tente novamente.';

/// Aberta pelo técnico, pela leitura do QR da loja (B32): check-in na hora ou
/// confirmação antes de encerrar uma visita. Pelo botão de check-out dos
/// detalhes da loja, só a confirmação.
class StoreVisitPage extends StatefulWidget {
  const StoreVisitPage({
    super.key,
    required this.storeId,
    required this.controller,
    required this.onDone,
    required this.onOpenStore,
    required this.clock,
  });

  final String storeId;
  final StoreVisitController controller;

  /// Fecha a tela (concluir ou cancelar).
  final VoidCallback onDone;

  /// Fecha esta tela e mostra os detalhes da loja.
  final VoidCallback onOpenStore;

  /// O mesmo relógio do check-in, para "hoje" valer o mesmo nos dois.
  final VisitClock clock;

  @override
  State<StoreVisitPage> createState() => _StoreVisitPageState();
}

class _StoreVisitPageState extends State<StoreVisitPage> {
  StoreVisitController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _controller.start(widget.storeId);
  }

  String _time(DateTime at) => visitTime(at, widget.clock.now());

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.bg,
        centerTitle: true,
        automaticallyImplyLeading: false,
        leading: IconButton(
          tooltip: 'Fechar',
          icon: const Icon(Icons.close_rounded),
          onPressed: widget.onDone,
        ),
        title: const Text('Visita', style: AppTextStyles.sectionTitle),
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: _controller,
          builder: (context, _) => Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: _content(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content() {
    final store = _controller.store?.name ?? '';
    final visit = _controller.visit;

    switch (_controller.status) {
      case StoreVisitStatus.loading:
      case StoreVisitStatus.saving:
        return const Center(
          child: CircularProgressIndicator(
            semanticsLabel: 'Registrando visita',
          ),
        );
      case StoreVisitStatus.checkedIn:
        return _Result(
          icon: Icons.login_rounded,
          title: 'Check-in na $store às ${_time(visit!.checkedInAt)}',
          message: 'O horário é o do aparelho e é enviado quando houver '
              'conexão.',
          actions: [
            KymButton(label: 'Ver detalhes da loja', onPressed: widget.onOpenStore),
            KymButton(
              label: 'Concluir',
              variant: KymButtonVariant.secondary,
              onPressed: widget.onDone,
            ),
          ],
        );
      case StoreVisitStatus.confirmCheckOut:
        return _Result(
          icon: Icons.logout_rounded,
          title: 'Encerrar a visita?',
          message:
              'Em atendimento na $store desde '
              '${_time(visit!.checkedInAt)}.',
          actions: [
            KymButton(
              label: 'Encerrar visita',
              onPressed: _controller.confirmCheckOut,
            ),
            KymButton(
              label: 'Continuar em atendimento',
              variant: KymButtonVariant.secondary,
              onPressed: widget.onDone,
            ),
          ],
        );
      case StoreVisitStatus.checkedOut:
        return _Result(
          icon: Icons.check_circle_outline_rounded,
          title: 'Check-out na $store às ${_time(visit!.checkedOutAt!)}',
          message: 'Visita encerrada.',
          actions: [
            KymButton(label: 'Concluir', onPressed: widget.onDone),
          ],
        );
      case StoreVisitStatus.confirmSwitch:
        final other = _controller.openStoreName ?? 'outra loja';
        return _Result(
          icon: Icons.swap_horiz_rounded,
          title: 'Você está em atendimento na $other',
          message:
              'Desde ${_time(visit!.checkedInAt)}. Para fazer o check-in na '
              '$store, a visita anterior será encerrada agora.',
          actions: [
            KymButton(
              label: 'Encerrar e fazer check-in',
              onPressed: _controller.confirmSwitch,
            ),
            KymButton(
              label: 'Cancelar',
              variant: KymButtonVariant.secondary,
              onPressed: widget.onDone,
            ),
          ],
        );
      case StoreVisitStatus.noOpenVisit:
        return _Failure(
          message: visitNoOpenMessage,
          action: KymButton(label: 'Fechar', onPressed: widget.onDone),
        );
      case StoreVisitStatus.notFound:
        return _Failure(
          message: visitStoreNotFoundMessage,
          action: KymButton(label: 'Fechar', onPressed: widget.onDone),
        );
      case StoreVisitStatus.error:
        return _Failure(
          message: visitErrorMessage,
          action: KymButton(
            label: 'Tentar novamente',
            onPressed: _controller.retry,
          ),
        );
    }
  }
}

class _Result extends StatelessWidget {
  const _Result({
    required this.icon,
    required this.title,
    required this.message,
    required this.actions,
  });

  final IconData icon;
  final String title;
  final String message;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(child: Icon(icon, size: 56, color: AppColors.primary)),
        const SizedBox(height: 16),
        Semantics(
          liveRegion: true,
          header: true,
          child: Text(
            title,
            textAlign: TextAlign.center,
            style: AppTextStyles.screenTitle,
          ),
        ),
        const SizedBox(height: 8),
        Text(message, textAlign: TextAlign.center, style: AppTextStyles.body),
        const SizedBox(height: 24),
        for (var i = 0; i < actions.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          actions[i],
        ],
      ],
    );
  }
}

class _Failure extends StatelessWidget {
  const _Failure({required this.message, required this.action});

  final String message;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [KymBanner(message: message), const SizedBox(height: 16), action],
    );
  }
}
