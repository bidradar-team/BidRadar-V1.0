import 'package:bidradar/core/theme/app_theme.dart';
import 'package:bidradar/ui/onboarding/onboarding_page.dart';
import 'package:bidradar/ui/profile/profile_page.dart';
import 'package:bidradar/ui/scan/scan_page.dart';
import 'package:bidradar/ui/scan/scan_view_model.dart';
import 'package:bidradar/ui/session/session_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'sample_app.dart';

// Text typed into a form must survive the phone turning. AndroidManifest
// declares configChanges, so Android resizes the Flutter view instead of
// recreating the activity; these tests resize the test view the same way,
// in the middle of an edit, and check nothing typed is lost.

const portrait = Size(412, 915);
const landscape = Size(915, 412);

void turn(WidgetTester tester, Size size) {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
}

Future<void> pumpPage(
  WidgetTester tester,
  Widget page, {
  List<Override> overrides = const [],
  double textScale = 1,
}) async {
  turn(tester, portrait);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    ProviderScope(
      overrides: withSampleData([...signedInOverrides, ...overrides]),
      child: MaterialApp(theme: AppTheme.light(), home: page),
    ),
  );
  await tester.pump(const Duration(seconds: 1));
}

Finder field(String label) => find.widgetWithText(TextField, label);

/// The scrolling list of a page's form (a ListView).
final pageList = find
    .descendant(of: find.byType(ListView), matching: find.byType(Scrollable))
    .first;

/// The scrolling list of the company details sheet.
final sheetList = find
    .descendant(
      of: find.byType(SingleChildScrollView).last,
      matching: find.byType(Scrollable),
    )
    .first;

/// Scrolls [list] from the top until [target] is on screen.
Future<void> reveal(WidgetTester tester, Finder target, Finder list) async {
  tester.state<ScrollableState>(list).position.jumpTo(0);
  await tester.pump();
  await tester.scrollUntilVisible(target, 100, scrollable: list);
}

Future<void> type(
  WidgetTester tester,
  String label,
  String text,
  Finder list,
) async {
  await reveal(tester, field(label), list);
  await tester.enterText(field(label), text);
  await tester.pump();
}

Future<String> textOf(WidgetTester tester, String label, Finder list) async {
  await reveal(tester, field(label), list);
  return tester.widget<TextField>(field(label)).controller!.text;
}

/// Whether the field labelled [label] holds the keyboard focus.
bool focused(WidgetTester tester, String label) => tester
    .widget<EditableText>(
      find.descendant(of: field(label), matching: find.byType(EditableText)),
    )
    .focusNode
    .hasFocus;

void main() {
  testWidgets('Scan review keeps typed text when the phone turns', (
    tester,
  ) async {
    await pumpPage(
      tester,
      const ScanPage(),
      overrides: [scanViewModelProvider.overrideWith(ReviewingScan.new)],
    );
    await type(tester, 'What is being bought', 'Hospital system', pageList);
    await type(tester, 'Currency', 'usd', pageList);
    await type(tester, 'Buyer', 'Ministry of Ports', pageList);

    turn(tester, landscape);
    await tester.pump();
    // Still editing the same field, so typing carries on.
    expect(focused(tester, 'Buyer'), isTrue);
    await tester.enterText(field('Buyer'), 'Ministry of Ports and Harbours');

    turn(tester, portrait);
    await tester.pump();
    expect(
      await textOf(tester, 'Buyer', pageList),
      'Ministry of Ports and Harbours',
    );
    expect(
      await textOf(tester, 'What is being bought', pageList),
      'Hospital system',
    );
    expect(await textOf(tester, 'Currency', pageList), 'usd');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the company details form keeps typed text when the phone '
      'turns', (tester) async {
    await pumpPage(
      tester,
      const ProfilePage(),
      overrides: [
        currentCompanyProvider.overrideWith((ref) => Stream.value(teamCompany)),
      ],
    );
    await tester.tap(find.byTooltip('Edit company details'));
    await tester.pumpAndSettle();
    await type(tester, 'Company name', 'Lanka Code Works Ltd', sheetList);
    await type(tester, 'Team size', '31', sheetList);

    turn(tester, landscape);
    await tester.pumpAndSettle();
    expect(focused(tester, 'Team size'), isTrue);
    turn(tester, portrait);
    await tester.pumpAndSettle();

    expect(find.text('Company details'), findsOneWidget);
    expect(focused(tester, 'Team size'), isTrue);
    expect(await textOf(tester, 'Team size', sheetList), '31');
    expect(
      await textOf(tester, 'Company name', sheetList),
      'Lanka Code Works Ltd',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('onboarding keeps text and focus when turnover and currency '
      'move from a column to a row at 200% text', (tester) async {
    await pumpPage(tester, const OnboardingPage(), textScale: 2);
    await type(tester, 'Company name', 'Harbour Tech', pageList);
    await type(tester, 'Yearly turnover', '850000', pageList);

    // Stacked in portrait at 200% text: the currency sits under the amount.
    await tester.scrollUntilVisible(
      find.text('Currency'),
      100,
      scrollable: pageList,
    );
    expect(
      tester.getCenter(find.text('Currency')).dy,
      greaterThan(tester.getCenter(field('Yearly turnover')).dy),
    );

    turn(tester, landscape);
    await tester.pump();

    // Side by side in landscape, and the same field is still being edited.
    expect(focused(tester, 'Yearly turnover'), isTrue);
    await reveal(tester, field('Yearly turnover'), pageList);
    expect(
      tester.getCenter(find.text('Currency')).dx,
      greaterThan(tester.getCenter(field('Yearly turnover')).dx),
    );
    expect(await textOf(tester, 'Yearly turnover', pageList), '850000');
    expect(await textOf(tester, 'Company name', pageList), 'Harbour Tech');
    await tester.pumpWidget(const SizedBox());
  });
}
