// Renders the real BidRadar pages with sample data to PNG files for the
// final report and the slides. Not run by CI (it lives under tool/).
//
//   flutter test tool/screenshots/screens_test.dart --update-goldens
//
// The PNGs land in docs/screenshots/. See README.md in this folder.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bidradar/app.dart';
import 'package:bidradar/core/firebase/firebase_bootstrap.dart';
import 'package:bidradar/core/router/app_router.dart';
import 'package:bidradar/core/theme/tokens.dart';
import 'package:bidradar/data/local/app_database.dart';
import 'package:bidradar/data/models/models.dart';
import 'package:bidradar/data/providers.dart';
import 'package:bidradar/data/repositories/bid_repository.dart';
import 'package:bidradar/data/repositories/company_repository.dart';
import 'package:bidradar/data/seed/sample_companies.dart';
import 'package:bidradar/domain/agent/ai_model.dart';
import 'package:bidradar/domain/agent/bid_agent.dart';
import 'package:bidradar/domain/agent/gemini_model.dart';
import 'package:bidradar/domain/pipeline/bid_workflow.dart';
import 'package:bidradar/domain/rules/eligibility_rules.dart';
import 'package:bidradar/domain/scan/scan.dart';
import 'package:bidradar/ui/auth/auth_providers.dart';
import 'package:bidradar/ui/deadlines/deadlines_view_model.dart';
import 'package:bidradar/ui/feed/feed_view_model.dart';
import 'package:bidradar/ui/onboarding/onboarding_view_model.dart';
import 'package:bidradar/ui/pipeline/pipeline_view_model.dart';
import 'package:bidradar/ui/scan/scan_page.dart';
import 'package:bidradar/ui/scan/scan_view_model.dart';
import 'package:bidradar/ui/session/session_providers.dart';
import 'package:bidradar/ui/settings/notification_access.dart';
import 'package:bidradar/ui/settings/settings_providers.dart';
import 'package:bidradar/ui/tender_detail/tender_detail_view_model.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/painting.dart' as painting;
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

// ---------------------------------------------------------------------------
// The phone: a Pixel 7 (1080 x 2400 px at 2.625, about 411 x 914 dp) with a
// 40 dp status bar and the 24 dp gesture navigation bar.
// ---------------------------------------------------------------------------

const _physicalSize = Size(1080, 2400);
const _pixelRatio = 2.625;
const _systemBars = FakeViewPadding(top: 105, bottom: 63);

/// Where the PNGs go, relative to this file.
const _outDir = '../../docs/screenshots';

final now = DateTime.now();

// ---------------------------------------------------------------------------
// Sample data. The company is the first sample in assets/seed. Open tenders
// are real notices from eval/notices.json with their deadlines moved
// forward, so they are still open on the day of the render. The AI answers
// are sample answers, written for these renders; each goes through the real
// BidAgent, so the quote check and the guards decide the final verdict.
// ---------------------------------------------------------------------------

const ownerUid = 'owner-1';
const managerUid = 'manager-1';
const ownerEmail = 'owner@lankacode.example';
const managerEmail = 'bid.manager@lankacode.example';

final _seed = SampleCompanies.parse(
  File('assets/seed/sample_companies.json').readAsStringSync(),
).first;

final company = Company(
  id: _seed.company.id,
  name: _seed.company.name,
  country: _seed.company.country,
  annualTurnover: _seed.company.annualTurnover,
  currency: _seed.company.currency,
  teamSize: _seed.company.teamSize,
  ownerUid: ownerUid,
  members: const {ownerUid: UserRole.owner, managerUid: UserRole.bidManager},
  memberEmails: const {ownerUid: ownerEmail, managerUid: managerEmail},
);

final CompanyProfile profile = _seed.profile;

Map<String, Map<String, dynamic>> _readNotices() {
  final root = jsonDecode(
    File('eval/notices.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final out = <String, Map<String, dynamic>>{};
  for (final item in root['items'] as List<dynamic>) {
    final t = (item as Map<String, dynamic>)['tender'] as Map<String, dynamic>;
    out[t['sourceId'] as String] = t;
  }
  return out;
}

final _notices = _readNotices();

/// [days] from today, at [hour]:[minute] UTC.
DateTime closesIn(int days, {int hour = 8, int minute = 30}) =>
    DateTime.utc(now.year, now.month, now.day + days, hour, minute);

/// A real notice from eval/notices.json with a new deadline.
Tender notice(String sourceId, DateTime deadline) => Tender.fromJson({
  ..._notices[sourceId]!,
  'deadline': deadline.toUtc().toIso8601String(),
  'fetchedAt': now.subtract(const Duration(hours: 5)).toUtc().toIso8601String(),
});

/// The printed text of assets/samples/sample_notice.png (a synthetic notice,
/// see tool/render_sample_notice.py), as on-device OCR reads it.
const sampleNoticeText =
    'SAMPLE NOTICE - SYNTHETIC DATA FOR TESTING\n'
    'MINISTRY OF HEALTH - WESTERN PROVINCE\n'
    'SRI LANKA\n'
    'INVITATION FOR BIDS\n'
    'Supply and Installation of a Hospital Appointment\n'
    'and Patient Records System\n'
    'Bid Reference: WP/MOH/IT/2026/14\n'
    '1. The Ministry of Health, Western Province, invites sealed bids from '
    'eligible bidders for the supply, installation and two years of support '
    'of a hospital appointment and patient records system for 12 provincial '
    'hospitals.\n'
    '2. Bidders must hold ISO 9001 certification.\n'
    '3. Bidders must have a minimum of 3 years of experience in delivering '
    'health software.\n'
    '4. Bidders must have an average annual turnover of at least LKR '
    '150,000,000 over the last three years.\n'
    '5. A bid security of LKR 500,000 must accompany each bid.\n'
    '6. Bids must be submitted no later than 30 June 2027 at 14:00 hours to '
    'the Procurement Unit, Ministry of Health, Colombo 07. Late bids will be '
    'rejected.\n'
    '7. Bidding documents may be obtained from the address above on payment '
    'of a non-refundable fee of LKR 5,000.\n'
    'Chairman, Provincial Procurement Committee';

/// What the notice reader (Gemini in the app) returns for the sample notice.
final scannedNotice = ScannedNotice(
  title:
      'Supply and installation of a hospital appointment and patient '
      'records system',
  buyer: 'Ministry of Health, Western Province',
  deadline: DateTime(2027, 6, 30, 14),
  country: 'LKA',
  requirements: const [
    'ISO 9001 certification',
    'At least 3 years of experience in delivering health software',
    'Average annual turnover of at least LKR 150,000,000 over 3 years',
    'Bid security of LKR 500,000',
  ],
  minTurnover: 150000000,
  currency: 'LKR',
  cpvCodes: const ['48180000', '72200000'],
);

/// The scanned notice saved as a tender, exactly as the Scan page saves it.
final hospital = ScanDraft(
  title: scannedNotice.title,
  buyer: scannedNotice.buyer,
  deadline: scannedNotice.deadline,
  country: scannedNotice.country,
  ocrText: sampleNoticeText,
  requirements: scannedNotice.requirements,
  minTurnover: scannedNotice.minTurnover,
  currency: scannedNotice.currency,
  cpvCodes: scannedNotice.cpvCodes,
).toTender(now.subtract(const Duration(days: 2)));

// Real World Bank and TED notices (eval/notices.json).
final laims = notice('OP00476835', closesIn(9));
final erp = notice('OP00476841', closesIn(9));
final sdwan = notice('OP00476519', closesIn(4, hour: 6, minute: 0));
final bdren = notice('OP00471777', closesIn(11));
final dataProtection = notice('OP00477421', closesIn(6, hour: 5));
final ports = notice('OP00476000', closesIn(12));
final silesia = notice('732272-2026', closesIn(20));

final List<Tender> tenders = [
  hospital,
  laims,
  erp,
  sdwan,
  bdren,
  dataProtection,
  ports,
  silesia,
];

Criterion _c(String criterion, String quote, CriterionMet met) =>
    Criterion(criterion: criterion, quote: quote, met: met);

/// Sample AI answers by tender ID. Every quote is copied word for word from
/// the notice; the real QuoteVerifier checks that.
final Map<String, AiVerdictPayload> answers = {
  hospital.id: AiVerdictPayload(
    verdict: VerdictKind.bid,
    fitScore: 88,
    confidence: 0.9,
    criteria: [
      _c(
        'ISO 9001 certification',
        'Bidders must hold ISO 9001 certification.',
        CriterionMet.yes,
      ),
      _c(
        '3 years of health software',
        'Bidders must have a minimum of 3 years of experience in delivering '
            'health software.',
        CriterionMet.yes,
      ),
      _c(
        'Turnover of LKR 150 million',
        'average annual turnover of at least LKR 150,000,000 over the last '
            'three years',
        CriterionMet.yes,
      ),
    ],
    missingDocs: const [
      'Bid security of LKR 500,000',
      'ISO 9001 certificate',
      'References for health software projects',
    ],
    clarificationQuestion:
        'Do the 2 years of support start at installation or at go-live?',
  ),
  laims.id: AiVerdictPayload(
    verdict: VerdictKind.bid,
    fitScore: 74,
    confidence: 0.8,
    criteria: [
      _c(
        'ISO 9001:2015 and ISO 27001',
        'The bidder shall be certified in ISO 9001:2015 and ISO 27001',
        CriterionMet.yes,
      ),
      _c(
        'An ICT contract of LKR 30 million',
        'at least one (01) ICT contract within the last ten (10) years, each '
            'with a value of at least LKR 30 million',
        CriterionMet.yes,
      ),
      _c(
        '8 years of IT contracts',
        'general experience in Information Technology Contracts in the role '
            'of contractor, subcontractor or management contractor at least '
            'Eight (8) years prior to the bid submission deadline',
        CriterionMet.unknown,
      ),
      _c(
        'Average turnover of LKR 300 million',
        'Minimum required average annual turnover of the successful Proposer '
            'in the last five (05) years shall be LKR 300 million.',
        CriterionMet.unknown,
      ),
    ],
    missingDocs: const [
      'Proposal Security (bank guarantee)',
      'ISO 9001:2015 and ISO 27001 certificates',
      'Audited accounts for the last 5 years',
    ],
    clarificationQuestion:
        "Can a joint venture partner's turnover count toward the LKR 300 "
        'million average?',
  ),
  erp.id: AiVerdictPayload(
    verdict: VerdictKind.noBid,
    fitScore: 25,
    confidence: 0.85,
    criteria: [
      _c(
        'An ICT contract of LKR 120 million',
        'each with a value of at least LKR 120 million, that have been '
            'successfully completed',
        CriterionMet.no,
      ),
      _c(
        'Average turnover of LKR 350 million',
        'Minimum required average annual turnover of the successful Proposer '
            'in the last five (05) years shall be LKR 350 million.',
        CriterionMet.no,
      ),
      _c(
        'ISO 9001:2015 and ISO 27001',
        'The bidder shall be certified in ISO 9001:2015 and ISO 27001',
        CriterionMet.yes,
      ),
    ],
    missingDocs: const [],
  ),
  bdren.id: AiVerdictPayload(
    verdict: VerdictKind.review,
    fitScore: 60,
    confidence: 0.8,
    criteria: [
      _c(
        'Registered in the e-GP system',
        'only bidders registered in the e-GP system can participate via the '
            'official portal',
        CriterionMet.unknown,
      ),
      _c(
        'Campus network equipment',
        'Supply, Installation, Testing and Commissioning of Campus Network '
            'Equipment',
        CriterionMet.unknown,
      ),
    ],
    missingDocs: const ['e-GP registration'],
  ),
  dataProtection.id: AiVerdictPayload(
    verdict: VerdictKind.noBid,
    fitScore: 15,
    confidence: 0.9,
    criteria: [
      _c(
        '5 years of training toolkits',
        'At least 5 years of demonstrated experience in training, developing '
            'professional training toolkits and conducting stakeholder '
            'engagements',
        CriterionMet.no,
      ),
      _c(
        'Data protection knowledge',
        'Demonstrated knowledge of international data protection standards '
            'and practices',
        CriterionMet.unknown,
      ),
    ],
    missingDocs: const [],
  ),
  ports.id: AiVerdictPayload(
    verdict: VerdictKind.noBid,
    fitScore: 10,
    confidence: 0.95,
    criteria: [
      _c(
        '2 automated container terminals',
        'Having experience in commissioning of at least two (02) number of '
            'Automated or semi-automated container terminals',
        CriterionMet.no,
      ),
      _c(
        '10 years of terminal operations',
        'Having at least ten (10) years of experience in the field of '
            'container terminal operations',
        CriterionMet.no,
      ),
    ],
    missingDocs: const [],
  ),
};

/// Answers from [answers] under the app's model name. If a quote is not
/// in the notice, the agent asks again; that fails the render on purpose.
class SampleModel implements AiModel {
  @override
  String get modelName => GeminiModel.defaultModel;

  @override
  Future<AiVerdictPayload> judgeTender({
    required Company company,
    required CompanyProfile profile,
    required Tender tender,
    List<String> rejectedQuotes = const [],
  }) async {
    if (rejectedQuotes.isNotEmpty) {
      throw StateError('Quotes not in ${tender.id}: $rejectedQuotes');
    }
    return answers[tender.id]!;
  }
}

/// Filled in setUpAll by the real BidAgent.
final verdicts = <String, Verdict>{};

Future<void> judgeAll() async {
  const rules = EligibilityRules();
  for (final t in tenders) {
    final r = rules.check(
      company: company,
      profile: profile,
      tender: t,
      now: now,
    );
    if (r.passed && !answers.containsKey(t.id)) continue; // Not judged yet.
    final agent = BidAgent(
      model: SampleModel(),
      clock: () => now.subtract(const Duration(hours: 2, minutes: 14)),
    );
    final v = await agent.judge(
      company: company,
      profile: profile,
      tender: t,
      rules: r,
    );
    if (v.status != VerdictStatus.accepted &&
        v.status != VerdictStatus.rulesVeto) {
      throw StateError('${t.id} was not accepted: ${v.status} ${v.note}');
    }
    verdicts[t.id] = v;
  }
}

// Bids, built with the real BidWorkflow where the app would build them.

final List<Bid> bids = [];
final List<Approval> approvals = [];

void buildPipeline() {
  const day = Duration(days: 1);

  // The bid manager watches LAIMS and asks the owner.
  bids.add(
    BidWorkflow.requestApproval(
      BidWorkflow.watch(
        companyId: company.id,
        uid: managerUid,
        tender: laims,
        verdict: verdicts[laims.id],
        now: now.subtract(day * 2),
      ),
      managerUid,
      now.subtract(const Duration(hours: 20)),
    ),
  );

  // SDWAN: asked for, and rejected.
  final sdwanAsked = BidWorkflow.requestApproval(
    BidWorkflow.watch(
      companyId: company.id,
      uid: managerUid,
      tender: sdwan,
      now: now.subtract(day * 4),
    ),
    managerUid,
    now.subtract(day * 3),
  );
  final sdwanNo = BidWorkflow.decide(
    bid: sdwanAsked,
    decision: ApprovalDecision.rejected,
    ownerUid: ownerUid,
    note: 'Network hardware for 200 sites is outside our work.',
    now: now.subtract(day * 3 - const Duration(hours: 2)),
  );
  bids.add(sdwanNo.bid);
  approvals.add(sdwanNo.approval);

  // BdREN: just watching.
  bids.add(
    BidWorkflow.watch(
      companyId: company.id,
      uid: ownerUid,
      tender: bdren,
      verdict: verdicts[bdren.id],
      now: now.subtract(day),
    ),
  );

  // The scanned hospital notice: approved, so it is being prepared with
  // the checklist the approval built from the verdict.
  final hospitalYes = BidWorkflow.decide(
    bid: BidWorkflow.requestApproval(
      BidWorkflow.watch(
        companyId: company.id,
        uid: managerUid,
        tender: hospital,
        verdict: verdicts[hospital.id],
        now: now.subtract(day * 2),
      ),
      managerUid,
      now.subtract(day * 2),
    ),
    decision: ApprovalDecision.approved,
    ownerUid: ownerUid,
    note: 'Go ahead. Reuse the appointment system from 2025.',
    now: now.subtract(const Duration(days: 1, hours: 22)),
    verdict: verdicts[hospital.id],
  );
  var prepared = hospitalYes.bid;
  for (final id in ['t1', 't3']) {
    prepared = BidWorkflow.toggleTask(prepared, id, now);
  }
  bids.add(prepared);
  approvals.add(hospitalYes.approval);

  // Earlier bids with outcomes, for the pipeline tabs and Insights.
  Bid past(
    String id,
    String title,
    String buyer,
    DateTime deadline,
    BidStage stage,
    VerdictKind verdict,
    int fit, {
    List<String> lossReasons = const [],
  }) => Bid(
    id: Bid.idFor(company.id, 'worldbank_$id'),
    tenderId: 'worldbank_$id',
    companyId: company.id,
    stage: stage,
    ownerUid: managerUid,
    updatedAt: deadline.add(day * 30),
    createdAt: deadline.subtract(day * 20),
    title: title,
    buyer: buyer,
    deadline: deadline,
    verdict: verdict,
    fitScore: fit,
    approval: ApprovalState.approved,
    tasks: [
      for (final (i, t) in BidWorkflow.checklist(null).indexed)
        BidTask(id: 't$i', title: t.title, done: true),
    ],
    lossReasons: lossReasons,
  );

  // A real notice (deadline 4 Nov 2026): approved and submitted.
  final egp = _notices['OP00475138']!;
  bids
    ..add(
      past(
        'OP00475138',
        egp['title'] as String,
        egp['buyer'] as String,
        DateTime.parse(egp['deadline'] as String),
        BidStage.submitted,
        VerdictKind.review,
        70,
      ),
    )
    // Sample history, named after the past contracts in the seed profile.
    ..add(
      past(
        'sample-won-1',
        'Hospital appointment system',
        'Provincial Health Ministry',
        DateTime.utc(2026, 7, 14, 8, 30),
        BidStage.won,
        VerdictKind.bid,
        84,
      ),
    )
    ..add(
      past(
        'sample-won-2',
        'School records portal maintenance',
        'District Education Office',
        DateTime.utc(2026, 8, 21, 8, 30),
        BidStage.won,
        VerdictKind.review,
        66,
      ),
    )
    ..add(
      past(
        'sample-lost-1',
        'Mobile ticketing app for a provincial bus service',
        'Provincial Road Passenger Transport Authority',
        DateTime.utc(2026, 9, 9, 8, 30),
        BidStage.lost,
        VerdictKind.review,
        58,
        lossReasons: const ['Weaker technical offer', 'Price too high'],
      ),
    )
    ..add(
      past(
        'sample-lost-2',
        'Supply of desktop computers for divisional secretariats',
        'District Secretariat',
        DateTime.utc(2026, 10, 2, 8, 30),
        BidStage.lost,
        VerdictKind.noBid,
        20,
        lossReasons: const ['Did not meet a requirement'],
      ),
    );

  approvals
    ..add(
      Approval(
        id: 'egp',
        bidId: Bid.idFor(company.id, 'worldbank_OP00475138'),
        companyId: company.id,
        decision: ApprovalDecision.approved,
        byUid: ownerUid,
        note: 'Bid as lead firm with a BPR partner.',
        at: DateTime.utc(2026, 10, 27, 5, 10),
      ),
    )
    ..sort((a, b) => b.at.compareTo(a.at));
}

// ---------------------------------------------------------------------------
// Fakes for everything that would reach Firebase, the camera or the phone.
// ---------------------------------------------------------------------------

class SampleUser extends Fake implements User {
  SampleUser(this.uid, this.email);

  @override
  final String uid;

  @override
  final String? email;

  @override
  bool get emailVerified => true;
}

class FixedSettings extends SettingsNotifier {
  FixedSettings(this.initial);
  final AppSettings initial;

  @override
  AppSettings build() => initial;
}

class AllowedNotifications extends NotificationAccessNotifier {
  @override
  Future<NotificationAccess> build() async => NotificationAccess.allowed;
}

class NoProfiles extends Fake implements ProfileRepository {}

class NoCompanies extends Fake implements CompanyRepository {}

class NoBids extends Fake implements BidRepository {}

class SampleOcr implements TextOcr {
  @override
  Future<String> read(String imagePath) async => sampleNoticeText;
}

class SampleReader implements NoticeReader {
  @override
  Future<ScannedNotice> read({
    required Uint8List image,
    required String mimeType,
    required String ocrText,
  }) async => scannedNotice;
}

// ---------------------------------------------------------------------------
// Fonts: the app's bundled Plus Jakarta Sans and the SDK's Material Icons,
// so text and icons render as on the phone instead of test boxes.
// ---------------------------------------------------------------------------

Future<ByteData> _fontBytes(String path) async =>
    ByteData.sublistView(await File(path).readAsBytes());

String _materialIconsPath() {
  // flutter_tester runs from <flutter>/bin/cache/artifacts/engine/<host>/.
  final artifacts = File(Platform.resolvedExecutable).parent.parent.parent;
  final root = Platform.environment['FLUTTER_ROOT'];
  final dirs = [
    '${artifacts.path}/material_fonts',
    if (root != null) '$root/bin/cache/artifacts/material_fonts',
  ];
  for (final dir in dirs) {
    for (final name in [
      'MaterialIcons-Regular.otf',
      'materialicons-regular.otf',
    ]) {
      if (File('$dir/$name').existsSync()) return '$dir/$name';
    }
  }
  throw StateError('Material Icons font not found in $dirs');
}

Future<void> loadFonts() async {
  final jakarta = FontLoader(kFontFamily);
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    jakarta.addFont(_fontBytes('assets/fonts/PlusJakartaSans-$w.ttf'));
  }
  await jakarta.load();
  final icons = FontLoader('MaterialIcons')
    ..addFont(_fontBytes(_materialIconsPath()));
  await icons.load();
}

// ---------------------------------------------------------------------------
// The app, signed in as the owner of the sample company.
// ---------------------------------------------------------------------------

/// Call inside a test: the data is built in setUpAll.
List<Override> appOverrides({
  ThemeMode theme = ThemeMode.light,
  User? user,
  bool signedIn = true,
  bool member = true,
  bool introSeen = true,
}) {
  final byId = {for (final t in tenders) t.id: t};
  final bidsById = {for (final b in bids) b.id: b};
  return [
    firebaseReadyProvider.overrideWithValue(true),
    settingsProvider.overrideWith(
      () => FixedSettings(AppSettings(themeMode: theme, introSeen: introSeen)),
    ),
    notificationAccessProvider.overrideWith(AllowedNotifications.new),
    reminderSyncProvider.overrideWith((ref) {}),
    profileRepositoryProvider.overrideWithValue(NoProfiles()),
    companyRepositoryProvider.overrideWithValue(NoCompanies()),
    bidRepositoryProvider.overrideWithValue(NoBids()),
    authStateProvider.overrideWithValue(
      AsyncData(signedIn ? user ?? SampleUser(ownerUid, ownerEmail) : null),
    ),
    currentCompanyIdProvider.overrideWithValue(
      AsyncData(member ? company.id : null),
    ),
    currentCompanyProvider.overrideWithValue(
      AsyncData(member ? company : null),
    ),
    currentProfileProvider.overrideWithValue(
      AsyncData(member ? profile : null),
    ),
    cachedTendersProvider.overrideWithValue(AsyncData(tenders)),
    verdictsProvider.overrideWithValue(AsyncData(verdicts)),
    lastSyncProvider.overrideWithValue(
      AsyncData(
        SyncReport(
          ranAt: now.subtract(const Duration(minutes: 12)).toUtc(),
          fetched: 48,
          added: 8,
          matched: 4,
          vetoed: 4,
          judged: 5,
          bids: 1,
        ),
      ),
    ),
    cachedTenderProvider.overrideWith((ref, id) => Stream.value(byId[id])),
    cachedVerdictProvider.overrideWith((ref, id) => Stream.value(verdicts[id])),
    bidsProvider.overrideWithValue(AsyncData(bids)),
    bidProvider.overrideWith((ref, id) => Stream.value(bidsById[id])),
    approvalsProvider.overrideWithValue(AsyncData(approvals)),
    textOcrProvider.overrideWithValue(SampleOcr()),
    noticeReaderProvider.overrideWithValue(SampleReader()),
  ];
}

Future<GoRouter> pumpApp(WidgetTester tester, List<Override> overrides) async {
  await tester.pumpWidget(
    ProviderScope(overrides: overrides, child: const BidRadarApp()),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(BidRadarApp)))
      .read(routerProvider);
}

Future<void> push(WidgetTester tester, GoRouter router, String path) async {
  unawaited(router.push<void>(path));
  await tester.pumpAndSettle();
}

Future<void> go(WidgetTester tester, GoRouter router, String path) async {
  router.go(path);
  await tester.pumpAndSettle();
}

/// Scrolls the page until [text] sits near the top of the screen.
Future<void> scrollTo(WidgetTester tester, String text) async {
  final target = find.text(text);
  await tester.scrollUntilVisible(
    target,
    300,
    scrollable: find
        .byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        )
        .first,
  );
  await tester.pumpAndSettle();
  unawaited(Scrollable.ensureVisible(tester.element(target), alignment: 0.02));
  await tester.pumpAndSettle();
}

Future<void> snap(String name) => expectLater(
  find.byType(BidRadarApp),
  matchesGoldenFile('$_outDir/$name.png'),
);

/// A render on the phone, with real shadows.
void screen(String name, Future<void> Function(WidgetTester tester) body) {
  testWidgets(name, (tester) async {
    tester.view
      ..physicalSize = _physicalSize
      ..devicePixelRatio = _pixelRatio
      ..padding = _systemBars
      ..viewPadding = _systemBars;
    addTearDown(tester.view.reset);
    // flutter_test turns shadows off by default; the phone draws them.
    painting.debugDisableShadows = false;
    try {
      await body(tester);
      await snap(name);
    } finally {
      painting.debugDisableShadows = true;
    }
  });
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadFonts();
    await judgeAll();
    // The guards, not the sample answers, set these.
    if (verdicts[hospital.id]?.verdict != VerdictKind.bid ||
        verdicts[laims.id]?.verdict != VerdictKind.review) {
      throw StateError('The sample verdicts changed: $verdicts');
    }
    buildPipeline();
  });

  List<Override> lightApp() => appOverrides();
  List<Override> darkApp() => appOverrides(theme: ThemeMode.dark);

  screen('01_feed', (tester) async {
    await pumpApp(tester, lightApp());
  });

  screen('02_tender_detail', (tester) async {
    final router = await pumpApp(tester, lightApp());
    await push(tester, router, Routes.tender(laims.id));
  });

  screen('03_tender_evidence', (tester) async {
    final router = await pumpApp(tester, lightApp());
    await push(tester, router, Routes.tender(laims.id));
    await scrollTo(tester, 'Evidence from the notice');
  });

  screen('04_pipeline', (tester) async {
    final router = await pumpApp(tester, lightApp());
    await go(tester, router, Routes.pipeline);
  });

  screen('05_pipeline_preparing', (tester) async {
    final router = await pumpApp(tester, lightApp());
    await go(tester, router, Routes.pipeline);
    await tester.tap(find.text('Preparing 1'));
    await tester.pumpAndSettle();
  });

  screen('06_bid', (tester) async {
    final router = await pumpApp(tester, lightApp());
    await go(tester, router, Routes.pipeline);
    await push(tester, router, Routes.bid(Bid.idFor(company.id, hospital.id)));
  });

  screen('07_approvals', (tester) async {
    final router = await pumpApp(tester, lightApp());
    await push(tester, router, Routes.approvals);
  });

  screen('08_approval_dialog', (tester) async {
    final router = await pumpApp(tester, lightApp());
    await push(tester, router, Routes.approvals);
    await tester.tap(find.widgetWithText(FilledButton, 'Decide'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      'Approved if the JV partner covers the turnover.',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
  });

  screen('09_deadlines', (tester) async {
    final router = await pumpApp(tester, lightApp());
    await go(tester, router, Routes.deadlines);
    // Show the month with the most deadlines.
    final months = <DateTime, int>{};
    for (final b in bids.where((b) => b.stage == BidStage.watching)) {
      final d = b.deadline!.toLocal();
      final m = DateTime(d.year, d.month);
      months[m] = (months[m] ?? 0) + 1;
    }
    final busiest = months.entries
        .reduce((a, b) => b.value > a.value ? b : a)
        .key;
    final shift = (busiest.year - now.year) * 12 + busiest.month - now.month;
    for (var i = 0; i < shift; i++) {
      await tester.tap(find.byTooltip('Next month'));
      await tester.pumpAndSettle();
    }
  });

  screen('10_insights', (tester) async {
    final router = await pumpApp(tester, lightApp());
    await go(tester, router, Routes.insights);
  });

  screen('11_insights_more', (tester) async {
    final router = await pumpApp(tester, lightApp());
    await go(tester, router, Routes.insights);
    await scrollTo(tester, 'Why bids were lost');
  });

  screen('12_company', (tester) async {
    final router = await pumpApp(tester, lightApp());
    await go(tester, router, Routes.profile);
  });

  screen('13_scan_review', (tester) async {
    final router = await pumpApp(tester, lightApp());
    await push(tester, router, Routes.scan);
    await tester.runAsync(() async {
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ScanPage)),
      );
      await container
          .read(scanViewModelProvider.notifier)
          .process(ScanViewModel.sampleAsset, mimeType: 'image/png');
    });
    await tester.pumpAndSettle();
  });

  screen('14_sign_in', (tester) async {
    await pumpApp(tester, appOverrides(signedIn: false));
  });

  screen('15_onboarding', (tester) async {
    await pumpApp(tester, [
      ...appOverrides(
        user: SampleUser(managerUid, managerEmail),
        member: false,
      ),
      pendingInviteProvider.overrideWith(
        (ref) => Stream.value(
          Invite(
            email: managerEmail,
            companyId: company.id,
            companyName: company.name,
            invitedBy: ownerUid,
            createdAt: now.subtract(const Duration(minutes: 3)).toUtc(),
          ),
        ),
      ),
      sampleCompaniesProvider.overrideWith(
        (ref) async => SampleCompanies.parse(
          File('assets/seed/sample_companies.json').readAsStringSync(),
        ),
      ),
    ]);
  });

  screen('16_account', (tester) async {
    final router = await pumpApp(tester, lightApp());
    await push(tester, router, Routes.account);
  });

  screen('17_intro', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: appOverrides(signedIn: false, introSeen: false),
        child: const BidRadarApp(),
      ),
    );
    // The radar sweep repeats, so wait a fixed time instead of settling.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  });

  screen('20_feed_dark', (tester) async {
    await pumpApp(tester, darkApp());
  });

  screen('21_tender_detail_dark', (tester) async {
    final router = await pumpApp(tester, darkApp());
    await push(tester, router, Routes.tender(hospital.id));
  });
}
