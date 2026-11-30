import 'package:bidradar/data/models/models.dart';
import 'package:bidradar/data/repositories/sync_store.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';

Verdict verdict(String id, VerdictStatus status) => Verdict(
  id: id,
  tenderId: 'ted_1',
  companyId: 'c1',
  verdict: VerdictKind.noBid,
  fitScore: 0,
  criteria: const [],
  missingDocs: const [],
  rulesResult: const RulesResult.pass(),
  status: status,
  model: 'rules',
  at: DateTime.utc(2026, 11, 2),
);

void main() {
  test('rules vetoes are written one by one, AI verdicts in a batch', () {
    final (:batched, :once) = FirestoreSyncStore.splitAppendOnly([
      verdict('rules_c1_ted_1', VerdictStatus.rulesVeto),
      verdict('ai_c1_ted_2_1', VerdictStatus.accepted),
      verdict('ai_c1_ted_3_1', VerdictStatus.aiUnavailable),
    ]);
    expect(once.map((v) => v.id), ['rules_c1_ted_1']);
    expect(batched.map((v) => v.id), ['ai_c1_ted_2_1', 'ai_c1_ted_3_1']);
  });

  test('a veto recorded before (another phone, a reinstall) is fine', () async {
    // The append-only rules refuse to overwrite it.
    await FirestoreSyncStore.recordOnce(
      'rules_c1_ted_1',
      () async => throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
      ),
    );
  });

  group('shared tender writes', () {
    FirebaseException refused([String code = 'permission-denied']) =>
        FirebaseException(plugin: 'cloud_firestore', code: code);

    /// A fake batch commit: refuses any batch that holds a refused ID,
    /// as the rules refuse a whole batch for one bad write.
    late List<String> written;
    late List<List<String>> commits;
    Future<void> Function(List<String>) commitRefusing(
      Set<String> bad, {
      String code = 'permission-denied',
    }) => (ids) async {
      commits.add(ids);
      if (ids.any(bad.contains)) throw refused(code);
      written.addAll(ids);
    };

    setUp(() {
      written = [];
      commits = [];
    });

    test('a batch the rules accept is written once', () async {
      await FirestoreSyncStore.commitOrSplit(
        ['a', 'b'],
        commit: commitRefusing({}),
        idOf: (id) => id,
      );
      expect(commits, [
        ['a', 'b'],
      ]);
      expect(written, ['a', 'b']);
    });

    test('one refused tender does not cost the others', () async {
      await FirestoreSyncStore.commitOrSplit(
        ['a', 'b', 'c'],
        commit: commitRefusing({'b'}),
        idOf: (id) => id,
      );
      expect(written, ['a', 'c']);
      expect(commits, hasLength(4), reason: '1 batch, then 1 try each');
    });

    test('a deadline for a doc that is not there is skipped too', () async {
      await FirestoreSyncStore.commitOrSplit(
        ['a', 'b'],
        commit: commitRefusing({'a'}, code: 'not-found'),
        idOf: (id) => id,
      );
      expect(written, ['b']);
    });

    test('when nothing could be written, the error surfaces', () async {
      await expectLater(
        FirestoreSyncStore.commitOrSplit(
          ['a', 'b'],
          commit: commitRefusing({'a', 'b'}),
          idOf: (id) => id,
        ),
        throwsA(isA<FirebaseException>()),
      );
      await expectLater(
        FirestoreSyncStore.commitOrSplit(
          ['a'],
          commit: commitRefusing({'a'}),
          idOf: (id) => id,
        ),
        throwsA(isA<FirebaseException>()),
      );
      expect(commits, hasLength(4), reason: 'a single write is not retried');
    });

    test('other errors are not retried one by one', () async {
      await expectLater(
        FirestoreSyncStore.commitOrSplit(
          ['a', 'b'],
          commit: commitRefusing({'a'}, code: 'unavailable'),
          idOf: (id) => id,
        ),
        throwsA(isA<FirebaseException>()),
      );
      expect(commits, hasLength(1));
    });

    test('a change notice writes only the deadline, as toJson does', () {
      final t = Tender(
        source: TenderSourceType.ted,
        sourceId: '1-2026',
        title: 'Hospital system',
        buyer: 'Ministry',
        country: 'LKA',
        cpvCodes: const [],
        deadline: DateTime.utc(2026, 12, 15, 10),
        noticeText: 'text',
        textHash: 'hash',
        url: 'https://ted.europa.eu/2-2026',
        fetchedAt: DateTime.utc(2026, 11, 2),
      );
      expect(FirestoreSyncStore.deadlineOf(t), {
        'deadline': '2026-12-15T10:00:00.000Z',
      });
    });
  });

  test('other write errors still surface', () async {
    await expectLater(
      FirestoreSyncStore.recordOnce(
        'rules_c1_ted_1',
        () async => throw FirebaseException(
          plugin: 'cloud_firestore',
          code: 'unavailable',
        ),
      ),
      throwsA(isA<FirebaseException>()),
    );
  });
}
