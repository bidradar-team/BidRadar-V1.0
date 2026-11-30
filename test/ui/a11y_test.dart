import 'package:bidradar/core/theme/app_theme.dart';
import 'package:bidradar/ui/account/account_page.dart';
import 'package:bidradar/ui/approvals/approvals_page.dart';
import 'package:bidradar/ui/auth/sign_in_page.dart';
import 'package:bidradar/ui/deadlines/deadlines_page.dart';
import 'package:bidradar/ui/feed/feed_page.dart';
import 'package:bidradar/ui/insights/insights_page.dart';
import 'package:bidradar/ui/intro/intro_page.dart';
import 'package:bidradar/ui/onboarding/onboarding_page.dart';
import 'package:bidradar/ui/pipeline/bid_page.dart';
import 'package:bidradar/ui/pipeline/pipeline_page.dart';
import 'package:bidradar/ui/scan/scan_page.dart';
import 'package:bidradar/ui/tender_detail/tender_detail_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sample_app.dart';

/// Accessibility checks on every page, in light and dark mode, with
/// realistic data: 48 dp tap targets, labelled controls, text contrast.
final pages = <String, Widget Function()>{
  'Intro': () => const IntroPage(),
  'Profile': () => const AccountPage(),
  'Sign in': () => const SignInPage(),
  'Onboarding': () => const OnboardingPage(),
  'Feed': () => const FeedPage(),
  'Tender detail': () => const TenderDetailPage(tenderId: 'worldbank_1'),
  'Pipeline': () => const PipelinePage(),
  'Bid': () => const BidPage(bidId: '2'),
  'Approvals': () => const ApprovalsPage(),
  'Deadlines': () => const DeadlinesPage(),
  'Insights': () => const InsightsPage(),
  'Scan': () => const ScanPage(),
};

void main() {
  for (final (mode, theme) in [
    ('light', AppTheme.light()),
    ('dark', AppTheme.dark()),
  ]) {
    for (final MapEntry(key: name, value: build) in pages.entries) {
      testWidgets('$name ($mode) meets the a11y guidelines', (tester) async {
        final handle = tester.ensureSemantics();
        await tester.pumpWidget(
          ProviderScope(
            overrides: sampleOverrides,
            child: MaterialApp(theme: theme, home: build()),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
        // Unmount so page timers (e.g. the feed's minute tick) stop.
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
}
