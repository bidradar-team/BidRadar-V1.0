import 'dart:math' as math;

import 'package:bidradar/core/theme/app_theme.dart';
import 'package:bidradar/data/models/models.dart';
import 'package:bidradar/ui/account/account_page.dart';
import 'package:bidradar/ui/approvals/approvals_page.dart';
import 'package:bidradar/ui/deadlines/deadlines_page.dart';
import 'package:bidradar/ui/feed/feed_page.dart';
import 'package:bidradar/ui/insights/insights_page.dart';
import 'package:bidradar/ui/onboarding/onboarding_page.dart';
import 'package:bidradar/ui/onboarding/onboarding_view_model.dart';
import 'package:bidradar/ui/pipeline/bid_page.dart';
import 'package:bidradar/ui/pipeline/pipeline_page.dart';
import 'package:bidradar/ui/profile/profile_page.dart';
import 'package:bidradar/ui/scan/scan_page.dart';
import 'package:bidradar/ui/scan/scan_view_model.dart';
import 'package:bidradar/ui/session/session_providers.dart';
import 'package:bidradar/ui/tender_detail/tender_detail_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'sample_app.dart';

// Every main page on a phone turned to landscape (915 x 412 dp), and at
// 200% text in both orientations, in light and dark. Each page is scrolled
// to the end so lazily built rows are laid out too. Any RenderFlex overflow
// or other exception during a pump fails the test, and the test framework
// prints the widget that caused it.

/// Onboarding for a bid manager whose invite waits for a verified email.
class InvitedOnboarding extends OnboardingViewModel {
  @override
  Future<OnboardingData> build() async => OnboardingData(
    invite: Invite(
      email: 'kasun.silva@lankacode.example',
      companyId: 'c',
      companyName: 'Lanka Code Works (sample)',
      invitedBy: 'u1',
      createdAt: now,
    ),
    samples: samples,
    emailVerified: false,
  );
}

typedef Explore = Future<void> Function(WidgetTester tester);

/// A page, the data it needs on top of [sampleOverrides], and anything to
/// open on it (tabs, sheets) beyond scrolling.
class PageCase {
  const PageCase(this.build, {this.overrides = const [], this.explore});
  final Widget Function() build;
  final List<Override> overrides;
  final Explore? explore;
}

final pages = <String, PageCase>{
  'Feed': PageCase(() => const FeedPage()),
  'Tender detail': PageCase(
    () => const TenderDetailPage(tenderId: 'worldbank_1'),
  ),
  'Pipeline': PageCase(() => const PipelinePage(), explore: visitStageTabs),
  'Bid': PageCase(() => const BidPage(bidId: '2')),
  'Approvals': PageCase(() => const ApprovalsPage()),
  'Deadlines': PageCase(() => const DeadlinesPage()),
  'Insights': PageCase(() => const InsightsPage()),
  'Company profile': PageCase(
    () => const ProfilePage(),
    overrides: [
      currentCompanyProvider.overrideWith((ref) => Stream.value(teamCompany)),
    ],
    explore: openCompanySheet,
  ),
  'Account': PageCase(() => const AccountPage()),
  'Scan review': PageCase(
    () => const ScanPage(),
    overrides: [scanViewModelProvider.overrideWith(ReviewingScan.new)],
  ),
  'Onboarding': PageCase(() => const OnboardingPage()),
  'Onboarding with an invite': PageCase(
    () => const OnboardingPage(),
    overrides: [
      onboardingViewModelProvider.overrideWith(InvitedOnboarding.new),
    ],
  ),
};

/// Screen sizes in dp, and the text scale.
const screens = [
  ('landscape', Size(915, 412), 1.0),
  ('landscape at 200% text', Size(915, 412), 2.0),
  ('portrait at 200% text', Size(412, 915), 2.0),
];

void setScreen(WidgetTester tester, Size size, double textScale) {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

/// Lets entrance animations and stream data arrive.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

List<ScrollPosition> verticalLists(WidgetTester tester) => [
  for (final s in tester.stateList<ScrollableState>(find.byType(Scrollable)))
    if (s.position.axis == Axis.vertical) s.position,
];

/// Scrolls every vertical list on screen to its end, a step at a time.
Future<void> scrollToEnd(WidgetTester tester) async {
  for (var step = 0; step < 80; step++) {
    final open = [
      for (final p in verticalLists(tester))
        if (p.pixels < p.maxScrollExtent) p,
    ];
    if (open.isEmpty) return;
    for (final p in open) {
      p.jumpTo(
        math.min(p.pixels + p.viewportDimension * .7, p.maxScrollExtent),
      );
    }
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> scrollToTop(WidgetTester tester) async {
  for (final p in verticalLists(tester)) {
    p.jumpTo(0);
  }
  await tester.pump();
}

Future<void> visitStageTabs(WidgetTester tester) async {
  final tabs = DefaultTabController.of(tester.element(find.byType(TabBarView)));
  for (var i = 1; i < tabs.length; i++) {
    tabs.index = i;
    await settle(tester);
    await scrollToEnd(tester);
  }
}

Future<void> openCompanySheet(WidgetTester tester) async {
  await scrollToTop(tester);
  await tester.tap(find.byTooltip('Edit company details'));
  await settle(tester);
  expect(find.text('Company details'), findsOneWidget);
  await scrollToEnd(tester);
}

void main() {
  for (final (mode, theme) in [
    ('light', AppTheme.light()),
    ('dark', AppTheme.dark()),
  ]) {
    for (final (screen, size, textScale) in screens) {
      for (final MapEntry(key: name, value: page) in pages.entries) {
        testWidgets('$name fits $screen ($mode)', (tester) async {
          setScreen(tester, size, textScale);
          await tester.pumpWidget(
            ProviderScope(
              overrides: withSampleData([
                ...signedInOverrides,
                ...page.overrides,
              ]),
              child: MaterialApp(theme: theme, home: page.build()),
            ),
          );
          await settle(tester);
          await scrollToEnd(tester);
          await page.explore?.call(tester);
          // Unmount so page timers (e.g. the feed's minute tick) stop.
          await tester.pumpWidget(const SizedBox());
        });
      }
    }
  }
}
