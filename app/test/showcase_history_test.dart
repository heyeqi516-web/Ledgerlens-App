import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/storage.dart';

import 'recovery_test.dart' show expense, isolated;

Map<String, int> _balances(LedgerBook b) => {
  for (final a in b.accounts) a.id: b.balance(a.id),
};

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));

  test('F01 full demo includes each month through today, leap days and the fixed journal', () async {
    setBookDay(DateTime(2028, 2, 29));
    final fixed = LedgerBook.showcase();
    final book = LedgerBook.showcase(extended: true);
    expect(book.records.length, greaterThan(4500));
    expect(book.canFillSampleHistory, isFalse);
    expect(book.records.values.every((e) => e.day <= 0), isTrue);
    expect(
      book.postedDays.reduce((a, b) => a < b ? a : b),
      dayOffset(DateTime(2024)),
    );
    for (var i = 0; i < 50; i++) {
      final m = DateTime(2024, i + 1);
      final rows = book.month(m);
      expect(rows.length, greaterThan(60), reason: m.toString());
      expect(rows.sum(Flow.income), greaterThan(0), reason: m.toString());
      expect(rows.sum(Flow.expense), greaterThan(0), reason: m.toString());
    }
    for (final date in [
      DateTime(2024, 2, 29),
      DateTime(2025, 12, 31),
      DateTime(2026, 1, 1),
      DateTime(2026, 12, 30),
      DateTime(2027, 1, 1),
      today,
    ]) {
      expect(
        book.postedOn(dayOffset(date)),
        isNotEmpty,
        reason: date.toString(),
      );
    }
    expect(
      book.month(DateTime(2025, 5)).any((e) => e.categoryId == 'trip'),
      isTrue,
    );
    expect(_balances(book), _balances(fixed));
    expect(book.linked, fixed.linked);
    expect(book.next, fixed.next);
    expect(book.plans.keys, fixed.plans.keys);
    for (final e in fixed.records.values) {
      expect(encodeEntry(book.records[e.id]!), encodeEntry(e), reason: e.id);
    }
    final backup = await Library.exportChecked(book);
    final restored = await Library.readPreview(backup);
    expect(Library.export(restored) == backup, isTrue);
    expect(_balances(restored), _balances(fixed));
    expect(
      Library.export(LedgerBook.showcase(extended: true)) == backup,
      isTrue,
    );
  });

  test('F01 old clocks never receive future posted sample payments', () async {
    for (final date in [DateTime(2024, 2, 29), DateTime(2026, 9, 1)]) {
      setBookDay(date);
      final book = LedgerBook.showcase(extended: true);
      expect(book.postedOn(0), isNotEmpty);
      expect(book.records.values.every((e) => e.day <= 0), isTrue);
      final backup = await Library.exportChecked(book);
      expect(
        Library.export(await Library.readPreview(backup)) == backup,
        isTrue,
      );
    }
  });

  test('F01 legacy backfill skips whole edited months and preserves local state, original and private balances', () async {
    final root = await isolated();
    final legacy = Library(root, clock: () => sampleDay);
    await legacy.open();
    final original = legacy.book;
    original.weekBudget = 88000;
    original.options['recent'] = '微信';
    original.options['test.keep'] = '留在本机';
    original.category('coffee')!.name = '喝点什么';
    final kept = original.add(
      expense(
        855,
        day: dayOffset(DateTime(2025, 3, 12)),
        title: '自己的记录',
      ).copy(account: '微信'),
    );
    final removed = original.postedOn(0).first;
    expect(original.remove(removed), isTrue);
    final baseline = Library.export(original);
    final balances = _balances(original);
    final next = original.next;
    expect(await legacy.changeBook(false), isTrue);
    legacy.book.add(expense(1900, title: '私人流水'));
    final personal = Library.export(legacy.book);
    expect(await legacy.changeBook(true), isTrue);

    final lib = Library.onDevice(root, clock: () => sampleDay);
    await lib.open();
    expect(lib.book.canFillSampleHistory, isTrue);
    expect(Library.export(lib.book) == baseline, isTrue);
    expect(await lib.fillSampleHistory(), isTrue);
    final updated = lib.book;
    expect(updated.canFillSampleHistory, isFalse);
    expect(await lib.fillSampleHistory(), isFalse);
    expect(updated.options['test.keep'], '留在本机');
    expect(updated.options['recent'], '微信');
    expect(updated.weekBudget, 88000);
    expect(updated.category('coffee')!.name, '喝点什么');
    expect(updated.records[removed.id], isNull);
    expect(updated.month(DateTime(2025, 3)).single.id, kept.id);
    expect(updated.month(DateTime(2024, 1)), isNotEmpty);
    expect(updated.month(DateTime(2026, 6)), isNotEmpty);
    expect(updated.next, next);
    expect(_balances(updated), balances);
    expect(updated.linked, original.linked);
    expect(updated.merchants, original.merchants);
    for (final e in original.records.values) {
      expect(encodeEntry(updated.records[e.id]!), encodeEntry(e));
    }
    final after = Library.export(updated);
    expect(await lib.changeBook(false), isTrue);
    expect(lib.book.canFillSampleHistory, isFalse);
    expect(lib.book.fillSampleHistory(), isFalse);
    expect(await lib.fillSampleHistory(), isFalse);
    expect(Library.export(lib.book) == personal, isTrue);
    expect(await lib.changeBook(true), isTrue);
    expect(Library.export(lib.book) == after, isTrue);
    expect(lib.book.canFillSampleHistory, isFalse);
  });

  test('F01 sample history rejects unrelated books and conflicting ids without partial writes', () {
    final unrelated = LedgerBook.blank(demo: true);
    expect(unrelated.fillSampleHistory(), isFalse);
    expect(unrelated.records, isEmpty);
    final personal = LedgerBook.showcase()..demo = false;
    expect(personal.fillSampleHistory(), isFalse);
    final legacy = LedgerBook.showcase();
    legacy.add(expense(100).copy(id: 'sample-20240101-0'));
    final before = Library.export(legacy);
    expect(legacy.fillSampleHistory, throwsFormatException);
    expect(Library.export(legacy) == before, isTrue);
  });
}
