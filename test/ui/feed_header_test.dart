import 'package:bidradar/core/theme/app_theme.dart';
import 'package:bidradar/ui/feed/feed_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sample_app.dart';

void main() {
  setUpAll(loadAppFonts);

  testWidgets('the company name fits in the feed header on a 411 dp phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(411, 891) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: withSampleData(signedInOverrides),
        child: MaterialApp(theme: AppTheme.light(), home: const FeedPage()),
      ),
    );
    await tester.pump(const Duration(seconds: 1));

    // Owners see Sync and Approvals next to the avatar.
    expect(find.byTooltip('Sync now'), findsOneWidget);
    expect(find.byTooltip('Approvals'), findsOneWidget);
    final name = tester.renderObject<RenderParagraph>(
      find.text(sample.company.name),
    );
    expect(name.didExceedMaxLines, isFalse);
    await tester.pumpWidget(const SizedBox());
  });
}
