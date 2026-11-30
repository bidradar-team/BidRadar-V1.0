import 'package:bidradar/core/text/text_utils.dart';
import 'package:bidradar/core/theme/app_theme.dart';
import 'package:bidradar/data/local/app_database.dart';
import 'package:bidradar/data/models/models.dart';
import 'package:bidradar/ui/feed/feed_page.dart';
import 'package:bidradar/ui/feed/feed_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sample_app.dart';

void main() {
  test('a count of exactly 1 takes the singular word', () {
    expect(TextUtils.count(0, 'tender', 'tenders'), '0 tenders');
    expect(TextUtils.count(1, 'tender', 'tenders'), '1 tender');
    expect(TextUtils.count(3, 'person', 'people'), '3 people');
    expect(TextUtils.plural(1, 'closes', 'close'), 'closes');
  });

  test('the sync summary agrees with 1 match', () {
    expect(
      syncSummary(SyncReport(ranAt: DateTime.utc(2026), added: 1, matched: 1)),
      '1 new · 1 matches',
    );
  });

  testWidgets('the feed summary says 1 tender, not 1 tenders', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: withSampleData([
          feedItemsProvider.overrideWithValue(
            AsyncData([
              FeedItem(tender('1', days: 2), const RulesResult.pass(), verdict),
            ]),
          ),
        ]),
        child: MaterialApp(theme: AppTheme.light(), home: const FeedPage()),
      ),
    );
    await tester.pump(const Duration(seconds: 2));

    expect(find.text('tender the AI says bid'), findsOneWidget);
    expect(find.text('tenders the AI says bid'), findsNothing);
    expect(
      find.textContaining('closes in 7 days', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('1 tender'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
