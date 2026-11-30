import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/theme/app_theme.dart';
import 'package:kym/modules/home/presenter/pages/tab_placeholder_page.dart';
import 'package:kym/shared/presenter/widgets/kym_sync_indicator.dart';

void main() {
  testWidgets('a ação do topo (indicador de sync) fica alinhada à direita', (
    tester,
  ) async {
    const badge = Key('selo');
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const TabPlaceholderPage(
          title: 'Perfil',
          subtitle: 'Configurações operacionais e conta',
          action: SizedBox(key: badge, width: 80, height: 28),
        ),
      ),
    );

    final screenWidth =
        tester.view.physicalSize.width / tester.view.devicePixelRatio;
    // Margem lateral da página: 20.
    expect(tester.getTopRight(find.byKey(badge)).dx, screenWidth - 20);
  });

  testWidgets('título longo quebra a linha sem empurrar a ação para fora', (
    tester,
  ) async {
    const badge = Key('selo');
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const TabPlaceholderPage(
          title: 'Olá, Maximiliano Bartolomeu de Albuquerque Cavalcanti',
          action: SizedBox(key: badge, width: 120, height: 28),
        ),
      ),
    );

    final screenWidth =
        tester.view.physicalSize.width / tester.view.devicePixelRatio;
    expect(tester.takeException(), isNull);
    expect(tester.getTopRight(find.byKey(badge)).dx, screenWidth - 20);
  });

  testWidgets('tela pequena com fonte em 200%: selo à direita, sem estourar', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(320, 568)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 568),
            textScaler: TextScaler.linear(2),
          ),
          child: TabPlaceholderPage(
            title: 'Olá, Luiz',
            subtitle: 'Técnico',
            action: KymSyncIndicator(
              label: 'Offline · 12 pendentes',
              tone: KymSyncTone.offline,
              onTap: () {},
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(tester.getTopRight(find.byType(KymSyncIndicator)).dx, 300);
  });
}
