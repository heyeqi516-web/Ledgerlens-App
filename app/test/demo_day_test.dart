import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show Ledger, Overview;
import 'package:ledger/storage.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'recovery_test.dart' show expense, isolated;

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));
  test('F01 the installed demo changes day without rewriting its receipts or a personal balance', () async {
    final root = await isolated();
    var clock = DateTime(2026, 12, 29, 23, 59);
    final first = Library(root, clock: () => clock);
    await first.open();
    expect(first.demo, isTrue);
    final old = first.book;
    final baseline = Library.export(old);
    final ids = old.postedOn(0).map((e) => e.id).toList();
    expect(ids, hasLength(3));
    expect(await first.save(), isTrue);
    clock = DateTime(2026, 12, 30, 0, 3);
    final app = Library.onDevice(root, clock: () => clock);
    await app.open();
    expect(today, DateTime(2026, 12, 30));
    expect(app.book.postedOn(0), isEmpty);
    expect(app.book.postedOn(-1).map((e) => e.id), ids);
    expect(app.book.postedOn(-1).sum(Flow.expense), 7885);
    expect(Library.export(app.book), baseline);
    expect(await app.changeBook(false), isTrue);
    expect(app.book.records, isEmpty);
    app.book.add(expense(4102, title: '私人流水'));
    expect(await app.changeBook(true), isTrue);
    expect(today, DateTime(2026, 12, 30));
    final sample = app.book.add(expense(127, title: '样本'));
    expect(await app.save(), isTrue);
    clock = DateTime(2026, 12, 31, 1, 30);
    expect(await app.advanceDay(), isTrue);
    expect(app.demo, isTrue);
    expect(app.book.postedOn(-1).single.id, sample.id);
    expect(app.book.records.length, old.records.length + 1);
    expect(await app.changeBook(false), isTrue);
    expect(app.book.records.values.single.title, '私人流水');
    expect(app.book.postedOn(-1).single.raw, 4102);
    expect(await app.changeBook(true), isTrue);
    final check = Library.onDevice(root, clock: () => clock);
    await check.open();
    expect(check.demo, isTrue);
    expect(check.book.postedOn(-1).single.raw, 127);
    expect(check.book.postedOn(-2).map((e) => e.id), ids);
  });

  test(
    'F01 the device sample has stable dates even when first opened later',
    () async {
      final root = await isolated();
      final fixture = LedgerBook.showcase();
      final expected = fixture.postedOn(0).map((e) => e.title).toList();
      final balances = fixture.accounts
          .map((a) => fixture.balance(a.id))
          .toList();
      for (final date in [
        DateTime(2026, 12, 30),
        DateTime(2027, 1, 1),
        DateTime(2028, 2, 29),
      ]) {
        final library = Library.onDevice(root, clock: () => date);
        await library.open();
        final b = library.book;
        expect(today, date);
        expect(b.postedOn(dayOffset(sampleDay)).map((e) => e.title), expected);
        expect(b.accounts.map((a) => b.balance(a.id)), balances);
        expect(b.records.length, greaterThan(fixture.records.length));
        expect(b.postedOn(0), isNotEmpty);
        expect(
          b.postedOn(0).every((e) => e.income || e.account.isNotEmpty),
          isTrue,
        );
      }
    },
  );

  for (final page in ['deck', 'calendar']) {
    testWidgets('F01 F17 $page offers direct entry for an empty day', (
      t,
    ) async {
      setBookDay(DateTime(2026, 12, 30));
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(360, 720);
      addTearDown(t.view.reset);
      await t.pumpWidget(const Ledger());
      await t.pumpAndSettle();
      final dynamic h = t.state(find.byType(Overview));
      expect((h.book as LedgerBook).postedOn(0), isEmpty);
      expect(find.text('今天还没记账'), findsOneWidget);
      if (page == 'calendar') {
        await t.tap(find.byKey(const Key('tab-1')));
        await t.pumpAndSettle();
        expect(find.text('这天还没有记账'), findsOneWidget);
      }
      await t.tap(
        find.byKey(Key(page == 'calendar' ? 'calendar-empty-day' : 'deck')),
      );
      await t.pumpAndSettle();
      expect(find.byKey(const Key('merchant')), findsOneWidget);
      expect((h.book as LedgerBook).postedOn(0), isEmpty);
      expect(t.takeException(), isNull);
    });
  }
}
