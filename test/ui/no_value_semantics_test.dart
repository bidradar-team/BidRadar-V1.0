import 'package:bidradar/core/theme/app_theme.dart';
import 'package:bidradar/data/models/models.dart';
import 'package:bidradar/domain/insights/insights.dart';
import 'package:bidradar/ui/feed/feed_view_model.dart';
import 'package:bidradar/ui/insights/insights_page.dart';
import 'package:bidradar/ui/insights/insights_view_model.dart';
import 'package:bidradar/ui/pipeline/pipeline_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 2 open bids, nothing decided: no win rate and no AI agreement yet.
const openOnly = InsightsStats(
  won: 0,
  lost: 0,
  open: 2,
  lossReasons: [],
  agreed: 0,
  judgedDecided: 0,
  verdictMix: {},
  fitBands: [0, 0, 0, 0, 0],
  topBuyers: [],
  topSectors: [],
);

void main() {
  testWidgets('a ring with no value shows a hyphen and says not available', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cachedTendersProvider.overrideWith((ref) => Stream.value([])),
          bidsProvider.overrideWith((ref) => Stream.value(const <Bid>[])),
          insightsProvider.overrideWithValue(openOnly),
        ],
        child: MaterialApp(theme: AppTheme.light(), home: const InsightsPage()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('-'), findsNWidgets(2));
    // The row's labels may be merged into one node, so match a part.
    expect(
      find.bySemanticsLabel(RegExp('Win rate not available. No outcomes yet')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp('AI agreed not available. Needs outcomes')),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp('Win rate -')), findsNothing);
    handle.dispose();
  });
}
