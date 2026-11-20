import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/logging/log.dart';
import '../models/models.dart';

/// The Firestore side of a sync: shared tender docs and the verdict audit
/// trail. An interface so FeedSync can be tested without Firebase.
abstract interface class SyncStore {
  Future<void> saveTenders(List<Tender> tenders);

  /// Moves the deadline of shared tenders that a TED change notice extended
  /// (see `TenderCache.upsertAll`). Only the deadline is written, so the
  /// shared doc keeps its own identity and links.
  Future<void> extendDeadlines(List<Tender> tenders);

  /// Append-only audit records. A rules veto has a deterministic ID, so the
  /// same veto may come again (from another phone, or after a reinstall);
  /// recording it again is a no-op and never fails the other verdicts.
  Future<void> recordVerdicts(List<Verdict> verdicts);
}

class FirestoreSyncStore implements SyncStore {
  FirestoreSyncStore(this._db);

  final FirebaseFirestore _db;

  /// Firestore allows 500 writes per batch; stay below it.
  static const batchSize = 400;

  @override
  Future<void> saveTenders(List<Tender> tenders) =>
      _writeTenders(tenders, (b, doc, t) => b.set(doc, t.toJson()));

  @override
  Future<void> extendDeadlines(List<Tender> tenders) =>
      _writeTenders(tenders, (b, doc, t) => b.update(doc, deadlineOf(t)));

  /// The one field a change notice moves on the shared doc, in the same
  /// format as [Tender.toJson].
  static Map<String, Object?> deadlineOf(Tender t) => {
    'deadline': t.toJson()['deadline'],
  };

  @override
  Future<void> recordVerdicts(List<Verdict> verdicts) async {
    final (:batched, :once) = splitAppendOnly(verdicts);
    final docs = _db.collection('verdicts');
    await Future.wait([
      _write(batched, (b, v) => b.set(docs.doc(v.id), v.toJson())),
      // One write each, so a refusal only affects that record.
      for (final v in once)
        recordOnce(v.id, () => docs.doc(v.id).set(v.toJson())),
    ]);
  }

  /// Rules vetoes have deterministic IDs and may already exist; every other
  /// verdict has a unique ID and can go in a batch.
  static ({List<Verdict> batched, List<Verdict> once}) splitAppendOnly(
    List<Verdict> verdicts,
  ) => (
    batched: [
      for (final v in verdicts)
        if (v.status != VerdictStatus.rulesVeto) v,
    ],
    once: [
      for (final v in verdicts)
        if (v.status == VerdictStatus.rulesVeto) v,
    ],
  );

  /// Writes an audit record whose ID is deterministic. Verdicts are
  /// append-only in the security rules, so writing one that already exists
  /// is an update and is refused with permission-denied. The record is
  /// already there, so that refusal is ignored; any other error is not.
  static Future<void> recordOnce(
    String id,
    Future<void> Function() write,
  ) async {
    try {
      await write();
    } on FirebaseException catch (e) {
      if (e.code != 'permission-denied') rethrow;
      Log.info('sync', 'audit record $id already exists, not rewritten');
    }
  }

  /// Commits [items] in one batch. The rules refuse a whole batch when one
  /// write in it is refused: a tender whose identity differs from the
  /// shared doc (firestore.rules lets a sync change only its deadline, text
  /// and fetch time), or a deadline for a doc that is not there. So a
  /// refused batch is written again one item at a time, at most once each,
  /// and only the refused items are skipped. Throws when nothing could be
  /// written, so the sync still reports a cloud save that failed outright.
  static Future<void> commitOrSplit<T>(
    List<T> items, {
    required Future<void> Function(List<T> items) commit,
    required String Function(T item) idOf,
  }) async {
    try {
      await commit(items);
    } on FirebaseException catch (e) {
      if (!isRefusal(e) || items.length < 2) rethrow;
      Log.info('sync', 'batch of ${items.length} refused, writing one by one');
      final written = await Future.wait([
        for (final item in items) writeOrSkip(idOf(item), () => commit([item])),
      ]);
      if (!written.contains(true)) rethrow;
    }
  }

  /// A refusal that concerns one doc: the rules said no, or the doc to
  /// update is not there.
  static bool isRefusal(FirebaseException e) =>
      e.code == 'permission-denied' || e.code == 'not-found';

  /// Writes one doc. A refusal is logged and skipped; true if written.
  static Future<bool> writeOrSkip(
    String id,
    Future<void> Function() write,
  ) async {
    try {
      await write();
      return true;
    } on FirebaseException catch (e) {
      if (!isRefusal(e)) rethrow;
      Log.info('sync', 'tender $id skipped: ${e.code}');
      return false;
    }
  }

  Future<void> _writeTenders(
    List<Tender> tenders,
    void Function(WriteBatch, DocumentReference<Map<String, dynamic>>, Tender)
    add,
  ) async {
    final docs = _db.collection('tenders');
    for (var i = 0; i < tenders.length; i += batchSize) {
      await commitOrSplit(
        tenders.skip(i).take(batchSize).toList(),
        idOf: (t) => t.id,
        commit: (chunk) {
          final batch = _db.batch();
          for (final t in chunk) {
            add(batch, docs.doc(t.id), t);
          }
          return batch.commit();
        },
      );
    }
  }

  Future<void> _write<T>(
    List<T> items,
    void Function(WriteBatch, T) add,
  ) async {
    for (var i = 0; i < items.length; i += batchSize) {
      final batch = _db.batch();
      for (final item in items.skip(i).take(batchSize)) {
        add(batch, item);
      }
      await batch.commit();
    }
  }
}
