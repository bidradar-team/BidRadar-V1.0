import 'package:bidradar/data/local/app_database.dart';
import 'package:bidradar/data/models/models.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

Tender t(
  String id, {
  String hash = '',
  DateTime? deadline,
  TenderSourceType source = TenderSourceType.ted,
  String title = 'T',
  String buyer = 'B',
}) => Tender(
  source: source,
  sourceId: id,
  title: title,
  buyer: buyer,
  country: 'LKA',
  cpvCodes: const ['72000000'],
  deadline: deadline,
  noticeText: 'text $id',
  textHash: hash.isEmpty ? 'hash-$id' : hash,
  fetchedAt: DateTime.utc(2026, 11, 2),
);

void main() {
  late AppDatabase db;
  late TenderCache cache;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    cache = TenderCache(db);
  });
  tearDown(() => db.close());

  test('stores new tenders and reads them back intact', () async {
    final a = t('1', deadline: DateTime.utc(2026, 12, 1));
    final r = await cache.upsertAll([a]);
    expect(r.added.map((e) => e.id), ['ted_1']);
    expect((await cache.byId('ted_1'))!.toJson(), a.toJson());
  });

  test('same source+sourceId again is an update, not new', () async {
    await cache.upsertAll([t('1')]);
    final r = await cache.upsertAll([t('1', title: 'Renamed')]);
    expect(r.added, isEmpty);
    expect(r.updated, hasLength(1));
    expect((await cache.byId('ted_1'))!.title, 'Renamed');
  });

  test('same text under another ID is a duplicate and not stored', () async {
    await cache.upsertAll([t('1', hash: 'same')]);
    final r = await cache.upsertAll([
      t('X9', hash: 'same', source: TenderSourceType.worldBank),
    ]);
    expect(r.duplicates.map((e) => e.id), ['worldbank_X9']);
    expect(await cache.all(), hasLength(1));
  });

  group('a TED change notice (new number, same text)', () {
    final d1 = DateTime.utc(2026, 12, 1, 10);
    final d2 = DateTime.utc(2026, 12, 15, 10);

    test('moves the cached deadline when it extends it', () async {
      await cache.upsertAll([t('1', hash: 'same', deadline: d1)]);
      final r = await cache.upsertAll([
        t('2', hash: 'same', deadline: d2), // newest first, as TED sorts
        t('1', hash: 'same', deadline: d1),
      ]);
      expect(r.added, isEmpty);
      expect(r.duplicates.map((e) => e.id), ['ted_2']);
      final all = await cache.all();
      expect(all.map((e) => e.id), ['ted_1'], reason: 'still one tender');
      expect(all.single.deadline, d2);
    });

    test(
      'lists the moved tender so the sync can move the shared one',
      () async {
        await cache.upsertAll([t('1', hash: 'same', deadline: d1)]);
        final r = await cache.upsertAll([t('2', hash: 'same', deadline: d2)]);
        expect(r.extended.map((e) => e.id), ['ted_1']);
        expect(r.extended.single.deadline, d2);
        expect(r.updated.map((e) => e.id), contains('ted_1'));
      },
    );

    test('2 change notices in one batch list it once, latest date', () async {
      final d3 = DateTime.utc(2026, 12, 30, 10);
      await cache.upsertAll([t('1', hash: 'same', deadline: d1)]);
      final r = await cache.upsertAll([
        t('2', hash: 'same', deadline: d2),
        t('3', hash: 'same', deadline: d3),
      ]);
      expect(r.extended.map((e) => e.id), ['ted_1']);
      expect(r.extended.single.deadline, d3);
    });

    test('new in the same batch: added with the later deadline', () async {
      final r = await cache.upsertAll([
        t('1', hash: 'same', deadline: d1),
        t('2', hash: 'same', deadline: d2),
      ]);
      expect(r.added.map((e) => e.id), ['ted_1']);
      expect(r.added.single.deadline, d2);
      expect(r.extended, isEmpty, reason: 'the first save carries it');
    });

    test('an older or earlier twin does not move it back', () async {
      await cache.upsertAll([t('2', hash: 'same', deadline: d2)]);
      final r = await cache.upsertAll([t('1', hash: 'same', deadline: d1)]);
      expect((await cache.byId('ted_2'))!.deadline, d2);
      expect(r.extended, isEmpty);
    });

    test('another buyer with the same text changes nothing', () async {
      await cache.upsertAll([t('1', hash: 'same', deadline: d1)]);
      await cache.upsertAll([
        t('2', hash: 'same', deadline: d2, buyer: 'Other council'),
      ]);
      expect((await cache.byId('ted_1'))!.deadline, d1);
    });
  });

  test('duplicates inside one batch are caught too', () async {
    final r = await cache.upsertAll([t('1', hash: 'h'), t('2', hash: 'h')]);
    expect(r.added, hasLength(1));
    expect(r.duplicates, hasLength(1));
  });

  test('lists by soonest deadline, unknown deadlines last', () async {
    await cache.upsertAll([
      t('late', deadline: DateTime.utc(2026, 12, 20)),
      t('none'),
      t('soon', deadline: DateTime.utc(2026, 11, 10)),
    ]);
    expect((await cache.all()).map((e) => e.sourceId), [
      'soon',
      'late',
      'none',
    ]);
  });

  test('prunes tenders that closed before the cutoff', () async {
    await cache.upsertAll([
      t('old', deadline: DateTime.utc(2026, 9, 1)),
      t('open', deadline: DateTime.utc(2026, 12, 1)),
      t('unknown'),
    ]);
    expect(await cache.pruneClosedBefore(DateTime.utc(2026, 10, 1)), 1);
    expect((await cache.all()).map((e) => e.sourceId), ['open', 'unknown']);
  });

  test('watchById emits updates and null after pruning', () async {
    final titles = cache.watchById('ted_w').map((t) => t?.title);
    final expectation = expectLater(titles, emitsInOrder([null, 'T', null]));
    await pumpEventQueue();
    await cache.upsertAll([t('w', deadline: DateTime.utc(2026, 9, 1))]);
    await pumpEventQueue();
    await cache.pruneClosedBefore(DateTime.utc(2026, 10, 1));
    await expectation;
  });
}
