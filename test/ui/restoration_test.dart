import 'dart:async';

import 'package:bidradar/app.dart';
import 'package:bidradar/core/firebase/firebase_bootstrap.dart';
import 'package:bidradar/core/router/app_router.dart';
import 'package:bidradar/data/models/models.dart';
import 'package:bidradar/ui/approvals/approvals_page.dart';
import 'package:bidradar/ui/auth/auth_providers.dart';
import 'package:bidradar/ui/auth/sign_in_page.dart';
import 'package:bidradar/ui/deadlines/deadlines_view_model.dart';
import 'package:bidradar/ui/feed/feed_page.dart';
import 'package:bidradar/ui/pipeline/pipeline_page.dart';
import 'package:bidradar/ui/session/session_providers.dart';
import 'package:bidradar/ui/settings/settings_providers.dart';
import 'package:bidradar/ui/shell/app_shell.dart';
import 'package:bidradar/ui/tender_detail/tender_detail_page.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'sample_app.dart';

/// The intro was seen on this phone before, so signed-out users go to
/// sign-in rather than the intro.
class SeenSettings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings(introSeen: true);
}

/// Android killing the app in the background and the user coming back:
/// `restartAndRestore` throws away every widget and provider, then rebuilds
/// the app from the saved restoration data only.
void main() {
  // What the restarted app finds. Each test sets these before restarting.
  late Stream<User?> Function() auth;
  late UserRole role;

  setUp(() {
    auth = () => Stream.value(SampleUser());
    role = UserRole.owner;
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: withSampleData([
          firebaseReadyProvider.overrideWithValue(true),
          authStateProvider.overrideWith((ref) => auth()),
          currentCompanyProvider.overrideWith(
            (ref) => Stream.value(teamCompany),
          ),
          currentRoleProvider.overrideWith((ref) => role),
          settingsProvider.overrideWith(SeenSettings.new),
          // No notification plugin in widget tests.
          reminderSyncProvider.overrideWith((ref) {}),
        ]),
        child: const BidRadarApp(),
      ),
    );
    await settle(tester);
  }

  GoRouter router(WidgetTester tester) =>
      GoRouter.of(tester.element(find.byType(FloatingNavBar)));

  Future<void> openTender(WidgetTester tester) async {
    unawaited(router(tester).push(Routes.tender('worldbank_1')));
    await settle(tester);
    expect(find.byType(TenderDetailPage), findsOneWidget);
  }

  testWidgets('a pushed tender detail comes back, with the feed under it', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(find.byType(FeedPage), findsOneWidget);
    await openTender(tester);

    await tester.restartAndRestore();
    await settle(tester);

    expect(find.byType(TenderDetailPage), findsOneWidget);
    expect(
      find.text('Supply and installation of a patient records system 1'),
      findsWidgets,
    );
    await tester.tap(find.byTooltip('Back'));
    await settle(tester);
    expect(find.byType(TenderDetailPage), findsNothing);
    expect(find.byType(FeedPage), findsOneWidget);
  });

  testWidgets('the selected tab comes back', (tester) async {
    await pumpApp(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(FloatingNavBar),
        matching: find.text('Pipeline'),
      ),
    );
    await settle(tester);
    expect(find.byType(PipelinePage), findsOneWidget);

    await tester.restartAndRestore();
    await settle(tester);

    expect(find.byType(PipelinePage), findsOneWidget);
    expect(find.byType(FeedPage), findsNothing);
    expect(tester.widget<FloatingNavBar>(find.byType(FloatingNavBar)).index, 1);
  });

  testWidgets('a restored page still needs a signed-in user', (tester) async {
    await pumpApp(tester);
    await openTender(tester);

    // Signed out while the app was gone (for example, the token expired).
    auth = () => Stream.value(null);
    await tester.restartAndRestore();
    await settle(tester);

    expect(find.byType(SignInPage), findsOneWidget);
    expect(find.byType(TenderDetailPage), findsNothing);
  });

  testWidgets('a restored page waits while sign-in loads, then opens', (
    tester,
  ) async {
    await pumpApp(tester);
    await openTender(tester);

    // Firebase takes a moment to report the signed-in user after a restart.
    final signedIn = StreamController<User?>();
    addTearDown(signedIn.close);
    auth = () => signedIn.stream;
    await tester.restartAndRestore();
    await settle(tester);

    // Only the loading page: no sign-in flash, no page built early.
    expect(find.byType(LoadingPage), findsOneWidget);
    expect(find.byType(SignInPage), findsNothing);
    expect(find.byType(TenderDetailPage), findsNothing);

    signedIn.add(SampleUser());
    await settle(tester);
    expect(find.byType(TenderDetailPage), findsOneWidget);
  });

  testWidgets('restored Approvals shows nothing to a user who is no longer '
      'the owner', (tester) async {
    await pumpApp(tester);
    unawaited(router(tester).push(Routes.approvals));
    await settle(tester);
    expect(find.text('Decide'), findsOneWidget);

    role = UserRole.bidManager;
    await tester.restartAndRestore();
    await settle(tester);

    expect(find.byType(ApprovalsPage), findsOneWidget);
    expect(find.text('Only the owner approves bids'), findsOneWidget);
    expect(find.text('Decide'), findsNothing);
  });
}
