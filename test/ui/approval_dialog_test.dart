import 'package:bidradar/core/theme/app_theme.dart';
import 'package:bidradar/ui/approvals/approvals_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sample_app.dart';

void main() {
  setUpAll(loadAppFonts);

  Future<void> openDialog(WidgetTester tester, {double textScale = 1}) async {
    tester.view.physicalSize = const Size(411, 891) * 2;
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ProviderScope(
        overrides: sampleOverrides,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const ApprovalsPage(),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Decide'));
    await tester.pumpAndSettle();
    expect(find.text('Approve this bid?'), findsOneWidget);
  }

  Offset centre(WidgetTester tester, String label) =>
      tester.getCenter(find.text(label));

  testWidgets('Reject and Approve sit in 1 row on a 411 dp phone', (
    tester,
  ) async {
    await openDialog(tester);
    expect(centre(tester, 'Reject').dy, centre(tester, 'Approve').dy);
    expect(centre(tester, 'Reject').dx, lessThan(centre(tester, 'Approve').dx));

    // Cancel is the close button in the title.
    await tester.tap(find.byTooltip('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Approve this bid?'), findsNothing);
  });

  testWidgets('at 200% text the buttons stack with Approve on top', (
    tester,
  ) async {
    await openDialog(tester, textScale: 2);
    expect(centre(tester, 'Approve').dy, lessThan(centre(tester, 'Reject').dy));

    // Both still work: a rejection without a note asks for one.
    await tester.tap(find.text('Reject'));
    await tester.pump();
    expect(find.text('Add a note saying why.'), findsOneWidget);
    await tester.tap(find.byTooltip('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Approve this bid?'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
