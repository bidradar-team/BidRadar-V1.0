import 'dart:io';

import 'package:bidradar/core/firebase/firebase_bootstrap.dart';
import 'package:bidradar/core/theme/tokens.dart';
import 'package:bidradar/data/local/app_database.dart';
import 'package:bidradar/data/models/models.dart';
import 'package:bidradar/data/seed/sample_companies.dart';
import 'package:bidradar/domain/insights/insights.dart';
import 'package:bidradar/domain/scan/scan.dart';
import 'package:bidradar/ui/auth/auth_providers.dart';
import 'package:bidradar/ui/feed/feed_view_model.dart';
import 'package:bidradar/ui/insights/insights_view_model.dart';
import 'package:bidradar/ui/onboarding/onboarding_view_model.dart';
import 'package:bidradar/ui/pipeline/pipeline_view_model.dart';
import 'package:bidradar/ui/scan/scan_view_model.dart';
import 'package:bidradar/ui/session/session_providers.dart';
import 'package:bidradar/ui/tender_detail/tender_detail_view_model.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

/// Realistic data for every page, shared by the page-level tests
/// (accessibility, layouts, restoration). Nothing here touches Firebase or
/// the local database.
final now = DateTime.now();
final samples = SampleCompanies.parse(
  File('assets/seed/sample_companies.json').readAsStringSync(),
);
final sample = samples.first;

Tender tender(String id, {int days = 6, String country = 'LKA'}) => Tender(
  source: TenderSourceType.worldBank,
  sourceId: id,
  title: 'Supply and installation of a patient records system $id',
  buyer: 'Ministry of Health',
  country: country,
  cpvCodes: const ['72200000'],
  deadline: now.add(Duration(days: days)),
  estimatedValue: 250000,
  currency: 'USD',
  noticeText: 'Bidders must hold ISO 9001 certification. ' * 20,
  textHash: 'h$id',
  url: 'https://example.org/$id',
  fetchedAt: now,
);

final verdict = Verdict(
  id: 'v1',
  tenderId: 'worldbank_1',
  companyId: sample.company.id,
  verdict: VerdictKind.bid,
  fitScore: 82,
  confidence: 0.86,
  criteria: const [
    Criterion(
      criterion: 'ISO 9001 certification',
      quote: 'Bidders must hold ISO 9001 certification.',
      met: CriterionMet.yes,
      quoteVerified: true,
    ),
  ],
  missingDocs: const ['ISO 9001 certificate copy'],
  clarificationQuestion: 'Is a joint venture allowed?',
  rulesResult: const RulesResult.pass(),
  status: VerdictStatus.accepted,
  model: 'gemini',
  at: now,
);

Bid bid(String id, BidStage stage, {ApprovalState a = ApprovalState.none}) =>
    Bid(
      id: id,
      tenderId: 'worldbank_$id',
      companyId: sample.company.id,
      stage: stage,
      ownerUid: 'u1',
      title: 'Patient records system $id',
      buyer: 'Ministry of Health',
      deadline: now.add(const Duration(days: 5)),
      verdict: VerdictKind.bid,
      fitScore: 82,
      approval: a,
      tasks: const [
        BidTask(id: 't1', title: 'Prepare: ISO 9001 certificate copy'),
        BidTask(id: 't2', title: 'Price the offer', done: true),
      ],
      lossReasons: stage == BidStage.lost ? const ['Price too high'] : const [],
      updatedAt: now,
    );

final bids = [
  bid('1', BidStage.watching, a: ApprovalState.pending),
  bid('2', BidStage.preparing, a: ApprovalState.approved),
  bid('3', BidStage.lost, a: ApprovalState.approved),
];

/// Every page's data, signed in as the owner of the first sample company.
final List<Override> sampleOverrides = [
  currentCompanyIdProvider.overrideWith((ref) => Stream.value('c')),
  currentCompanyProvider.overrideWith((ref) => Stream.value(sample.company)),
  currentProfileProvider.overrideWith((ref) => Stream.value(sample.profile)),
  currentRoleProvider.overrideWithValue(UserRole.owner),
  bidsProvider.overrideWith((ref) => Stream.value(bids)),
  approvalsProvider.overrideWith(
    (ref) => Stream.value([
      Approval(
        id: 'a1',
        bidId: '2',
        companyId: 'c',
        decision: ApprovalDecision.approved,
        byUid: 'u1',
        note: 'Go',
        at: now,
      ),
    ]),
  ),
  lastSyncProvider.overrideWith(
    (ref) => Stream.value(SyncReport(ranAt: now.toUtc())),
  ),
  feedItemsProvider.overrideWithValue(
    AsyncData([
      FeedItem(tender('1'), const RulesResult.pass(), verdict),
      FeedItem(
        tender('2', days: 2),
        const RulesResult(
          vetoes: [],
          warnings: ['Closes in less than 72 hours.'],
        ),
      ),
      FeedItem(
        tender('3', country: 'ESP'),
        const RulesResult(
          vetoes: [
            RuleVeto(
              rule: VetoRule.countryNotServed,
              message: 'You do not deliver in Spain (ESP).',
            ),
          ],
        ),
      ),
    ]),
  ),
  tenderDetailProvider('worldbank_1').overrideWithValue(
    AsyncData(
      TenderDetail(
        tender: tender('1'),
        rules: const RulesResult.pass(),
        verdict: verdict,
      ),
    ),
  ),
  bidProvider('2').overrideWith((ref) => Stream.value(bids[1])),
  insightsProvider.overrideWithValue(
    InsightsStats.compute(bids: bids, judged: [(tender('1'), verdict)]),
  ),
  onboardingViewModelProvider.overrideWith(SampleOnboarding.new),
];

/// Onboarding with the 3 sample companies and no invite.
class SampleOnboarding extends OnboardingViewModel {
  @override
  Future<OnboardingData> build() async =>
      OnboardingData(invite: null, samples: samples);
}

/// What the AI read from a photographed notice, waiting for review.
class ReviewingScan extends ScanViewModel {
  @override
  ScanState build() => const ScanReview(
    read: ScannedNotice(
      title: 'Supply and installation of a hospital appointment system',
      buyer: 'Ministry of Health, Western Province',
      deadline: null,
      country: 'LKA',
      requirements: [
        'Bidders must hold ISO 9001 certification.',
        'At least 3 similar contracts in the last 5 years.',
      ],
      minTurnover: 150000000,
      currency: 'LKR',
    ),
    ocrText:
        'INVITATION FOR BIDS. Ministry of Health. Bidders must hold ISO '
        '9001 certification. Bids must be submitted no later than 30 June '
        '2027.',
    imagePath: 'notice.jpg',
  );
}

/// The signed-in owner of the sample company.
class SampleUser extends Fake implements User {
  @override
  String get uid => 'u1';

  @override
  String get email => 'nadee.perera@lankacode.example';

  @override
  bool get emailVerified => true;
}

/// The first sample company with its team: the owner and a bid manager.
final teamCompany = Company(
  id: sample.company.id,
  name: sample.company.name,
  country: sample.company.country,
  annualTurnover: sample.company.annualTurnover,
  currency: sample.company.currency,
  teamSize: sample.company.teamSize,
  ownerUid: 'u1',
  members: const {'u1': UserRole.owner, 'u2': UserRole.bidManager},
  memberEmails: const {
    'u1': 'nadee.perera@lankacode.example',
    'u2': 'kasun.silva@lankacode.example',
  },
);

/// Firebase on and signed in as [SampleUser], for pages that need both.
final List<Override> signedInOverrides = [
  firebaseReadyProvider.overrideWithValue(true),
  authStateProvider.overrideWith((ref) => Stream.value(SampleUser())),
];

/// Loads the app's own font, so text in a test takes the room it takes on a
/// phone. Without it, tests draw every letter as a square, which is much
/// wider. Use it in tests that check what fits on 1 line.
Future<void> loadAppFonts() async {
  final loader = FontLoader(kFontFamily);
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    final bytes = File('assets/fonts/PlusJakartaSans-$weight.ttf')
        .readAsBytesSync();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

/// [sampleOverrides] with [extra] on top. An override in [extra] replaces
/// the sample one for the same provider (Riverpod refuses 2 for 1).
List<Override> withSampleData(List<Override> extra) {
  final replaced = {for (final o in extra) o.origin};
  return [
    for (final o in sampleOverrides)
      if (!replaced.contains(o.origin)) o,
    ...extra,
  ];
}
