import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;
import 'studio_harness.dart';
import 'bills_test.dart' as menu show hit;

(LedgerBook, Entry, Entry) _purchase() {
  final b = LedgerBook.blank(demo: true)
    ..budget = 50000
    ..accounts.addAll([Account('a', '卡甲', 40000), Account('b', '卡乙', 0)]);
  final original = b.postEntry(
    const Entry(
      0,
      '08:00',
      '外带咖啡',
      10000,
      Kind.coffee,
      account: 'a',
      categoryId: 'coffee',
    ),
  );
  final refund = b.refund(original, 2000, day: 0, time: '08:30', account: 'b');
  return (b, original, refund);
}

void main() {
  setUp(() => setBookDay(sampleDay));
  for (final newer in [false, true]) {
    testWidgets(
      newer ? 'undo refuses a newer refund without modifying the chain' : 'editing then undoing a partially refunded sale restores its whole budget chain',
      (t) async {
        final (b, original, refund) = _purchase();
        await boot(t, classic: true);
        final host = ownerOf(t);
        host.change(() => host.book = b);
        await t.pumpAndSettle();
        await go(t, 1);
        await menu.hit(t, find.byKey(ObjectKey(original)));
        await hit(t, 'bill-edit');
        await hit(t, 'entry-note-expand');
        await menu.hit(t, id('exclude-budget'));
        await menu.hit(t, find.text('完成'));
        await hit(t, 'key-完成');
        expect(b.records[original.id]!.excludeBudget, isTrue);
        expect(b.records[refund.id]!.excludeBudget, isTrue);
        expect(b.postedBudget().spent, 0);
        if (newer) {
          final saved = b.records[original.id]!;
          final extra = b.refund(
            saved,
            1000,
            day: 0,
            time: '10:00',
            account: 'a',
          );
          final rev = b.revision;
          await menu.hit(t, find.text('撤销'));
          expect(find.text('记录已变化，无法撤销'), findsOneWidget);
          expect(b.revision, rev);
          expect(b.records[original.id], same(saved));
          expect(b.records[extra.id], same(extra));
          expect(b.refunded(original.id), 3000);
          expect(b.postedBudget().spent, 0);
          return;
        }
        await menu.hit(t, find.text('撤销'));
        expect(b.postedBudget().spent, 8000);
        expect(b.records[original.id], same(original));
        expect(b.records[refund.id], same(refund));
        expect(b.balance('a'), 30000);
        expect(b.balance('b'), 2000);
        final reopened = decodeBook(encodeBook(b));
        expect(reopened.refunded(original.id), 2000);
        expect(reopened.postedBudget().spent, 8000);
      },
    );
  }

  test('an existing credit keeps its original income labels after undo', () {
    final (b, original, refund) = _purchase();
    final credit = b.postEntry(
      const Entry(
        0,
        '09:00',
        '退回差价',
        500,
        Kind.home,
        account: 'b',
        flow: Flow.income,
      ),
    );
    final linked = b.linkCredit(original, credit);
    late PostingUndo undo;
    b.postEntry(
      original.copy(title: '咖啡', excludeBudget: true),
      previous: original,
      onEdit: (receipt) => undo = receipt,
    );
    expect(undo.restore(b), isTrue);
    expect(b.records[linked.id], same(linked));
    expect(b.records[refund.id], same(refund));
    expect(b.postedBudget().spent, 7500);
    final restored = decodeBook(encodeBook(b));
    final income = restored.unlinkCredit(restored.records[linked.id]!);
    expect(encodeEntry(income), encodeEntry(credit));
    expect(restored.postedBudget().spent, 8000);
    expect(restored.balance('b'), 2500);
  });

  test('a replacement refund at the same count also invalidates undo', () {
    final (b, original, refund) = _purchase();
    late PostingUndo undo;
    final edited = b.postEntry(
      original.copy(excludeBudget: true),
      previous: original,
      onEdit: (receipt) => undo = receipt,
    );
    final current = b.records[refund.id]!;
    expect(b.withdraw(current), isNotEmpty);
    final other = b.refund(edited, 2000, day: 0, time: '10:00', account: 'a');
    final rev = b.revision;
    expect(undo.restore(b), isFalse);
    expect(b.revision, rev);
    expect(b.records[edited.id], same(edited));
    expect(b.records[other.id], same(other));
    expect(b.records[refund.id], isNull);
  });

  test(
    'restores the original transfer, fee and booked prices after quotes change',
    () {
      final b = LedgerBook.blank()
        ..accounts.addAll([
          Account('usd', '美元', 100000, unit: 'USD'),
          Account('cny', '人民币', 0),
        ]);
      b.rates['USD'] = const Quote(7234567, '2026-12-29', '样例');
      final p = b.postEntry(
        Entry(
          0,
          '07:03',
          '换汇',
          b.convert(1357, 'USD')!,
          Kind.train,
          flow: Flow.transfer,
          account: 'usd',
          to: 'cny',
          unit: 'USD',
          nativeAmount: 1357,
          targetUnit: 'CNY',
          intoAmount: 9701,
        ),
        fee: 33,
      );
      final fee = b.feeOf(p)!;
      final balances = (b.balance('usd'), b.balance('cny'));
      late PostingUndo undo;
      final edited = b.postEntry(
        p.copy(time: '11:00', intoAmount: 9901),
        previous: p,
        fee: 47,
        onEdit: (receipt) => undo = receipt,
      );
      expect(b.feeOf(edited)!.raw, 47);
      b.rates['USD'] = const Quote(8050000, '2026-12-30', '样例');
      b.touch();
      expect(undo.restore(LedgerBook.blank()), isFalse);
      expect(undo.restore(b), isTrue);
      expect(b.records[p.id], same(p));
      expect(b.feeOf(p), same(fee));
      expect((b.balance('usd'), b.balance('cny')), balances);
      expect(undo.restore(b), isFalse);
    },
  );
}
