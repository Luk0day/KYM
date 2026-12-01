import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kym/app/theme/app_theme.dart';
import 'package:kym/modules/home/home_routes.dart';
import 'package:kym/modules/reminders/domain/entities/reminder.dart';
import 'package:kym/modules/reminders/presenter/utils/reminder_routes.dart';
import 'package:kym/modules/reminders/presenter/widgets/reminder_permission_dialog.dart';

void main() {
  late int explained;
  late int requested;
  late int declined;
  late bool shouldExplain;

  setUp(() {
    explained = 0;
    requested = 0;
    declined = 0;
    shouldExplain = true;
  });

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => askReminderPermissionOnce(
                  context,
                  shouldExplain: () async {
                    explained++;
                    return shouldExplain;
                  },
                  request: () async {
                    requested++;
                    return true;
                  },
                  decline: () async => declined++,
                ),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
  }

  testWidgets('explica antes de pedir; "Continuar" pede ao sistema', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text('Lembretes de manutenção'), findsOneWidget);
    expect(find.text(reminderPermissionExplanation), findsOneWidget);

    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(requested, 1);
    expect(declined, 0);
  });

  testWidgets('"Agora não" não pede e não pergunta de novo', (tester) async {
    await pump(tester);

    await tester.tap(find.text('Agora não'));
    await tester.pumpAndSettle();

    expect(requested, 0);
    expect(declined, 1);
  });

  testWidgets('sem precisar explicar, não mostra nada', (tester) async {
    shouldExplain = false;
    await pump(tester);

    expect(explained, 1);
    expect(find.byType(AlertDialog), findsNothing);
    expect(requested + declined, 0);
  });

  testWidgets('o diálogo atende às guidelines e cabe em fonte 200%', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await pump(tester);

    expect(tester.takeException(), isNull);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });

  test('o toque leva ao equipamento da ordem ou à agenda', () {
    expect(
      reminderRoute(
        const OrderReminderTarget(orderId: 'o1', equipmentId: 'e1'),
      ),
      HomeRoutes.equipamento('e1'),
    );
    expect(reminderRoute(const OverdueOrdersTarget()), HomeRoutes.agenda);
  });
}
