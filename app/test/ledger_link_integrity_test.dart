import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/period.dart';
import 'package:ledger/storage.dart';

import 'book_test.dart' show basic, item;

LedgerBook _reopen(LedgerBook b) => Library.preview(Library.export(b));

String _assign(LedgerBook b, Entry e, int amount) => b
    .openObligation(
      name: '代垫餐费',
      type: AccountType.advance,
      raw: amount,
      unit: e.unit,
      peer: b.card(e.account),
      advance: e,
      day: e.day,
    )
    .id;

void _restore(LedgerBook b, String id) => b.restoreExpense(
  b.records.values.singleWhere((e) => e.advanceId == id),
  b.card(id)!,
);

void _checkBudget(LedgerBook b, int expected) {
  expect(b.postedBudget().spent, expected);
  expect(b.postedBudget(weekly: true).spent, expected);
  expect(b.postedBudget(categoryId: 'food').spent, expected);
  expect(
    b.allocations(Period.month.at(0), posted: true)['food'] ?? 0,
    expected,
  );
  expect(b.monthRemaining, b.budget - expected);
}

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));

  test('0.9.5 旧账本的转账与费用可成对撤回、恢复和编辑', () async {
    final raw = await File('test/fixtures/ledger-0.9.5.json').readAsString();
    final b = Library.preview(raw);
    final tx = b.records.values.singleWhere((e) => e.transfer);
    expect(b.feeOf(tx)?.raw, 50);
    final pair = b.withdraw(tx);
    expect(pair, hasLength(2));
    expect(b.reinstate(pair), isTrue);
    final original = b.records[tx.id]!;
    final updated = b.postEntry(
      original.copy(note: '旧账本测试'),
      previous: original,
      fee: 60,
    );
    final cold = _reopen(b);
    expect(cold.feeOf(cold.records[updated.id]!)?.raw, 60);
    expect((cold.balance('debit'), cold.balance('cash')), (85940, 13700));
  });
  for (final amount in [3000, 8000]) {
    test('不计预算的消费转垫付 $amount 后跨重启撤回，保留原预算口径', () {
      final b = basic();
      final purchase = b.add(item(8000).copy(excludeBudget: true));
      final cash = b.balance('a');
      final id = _assign(b, purchase, amount);
      _checkBudget(b, 0);
      final again = _reopen(b);
      _restore(again, id);
      expect(again.balance('a'), cash);
      expect(again.records.values.single.raw, 8000);
      _checkBudget(again, 0);
      _checkBudget(_reopen(again), 0);
    });
  }

  test('部分垫付后改自付部分的预算，撤回垫付不会覆盖新选择', () {
    final b = basic();
    final purchase = b.add(item(8000));
    final id = _assign(b, purchase, 3000);
    final mine = b.records[purchase.id]!;
    b.postEntry(mine.copy(excludeBudget: true), previous: mine);
    _checkBudget(b, 0);
    _restore(b, id);
    expect(b.balance('a'), 12000);
    _checkBudget(b, 3000);
    expect(b.records[purchase.id]?.excludeBudget, isTrue);
    expect(b.records[purchase.id]?.raw, 5000);
  });

  test('自付部分已经退款，撤回垫付不改原退款和账户', () {
    final b = basic();
    final purchase = b.add(item(8000));
    final id = _assign(b, purchase, 3000);
    final mine = b.records[purchase.id]!;
    final refund = b.refund(mine, 1100, day: 0, time: '13:30', account: 'b');
    _checkBudget(b, 3900);
    final again = _reopen(b);
    _restore(again, id);
    expect(again.balance('a'), 12000);
    expect(again.balance('b'), 6100);
    expect(again.records[mine.id]?.raw, 5000);
    expect(again.refundsOf(again.records[mine.id]!).single.id, refund.id);
    _checkBudget(again, 6900);
    _checkBudget(_reopen(again), 6900);
  });

  test('普通修改不能移除已扣期次，避免自动入账再次扣款', () {
    final b = basic();
    final p = b.add(item(2300, flow: Flow.planned).copy(auto: true));
    final now = DateTime(today.year, today.month, today.day, 15);
    final paid = b.confirm(p)!;
    expect(b.postDue(start: 0, clock: now), 0);
    // Reconstructed fields must not silently detach a scheduled charge.
    expect(
      () => b.postEntry(item(2800), previous: paid),
      throwsFormatException,
    );
    expect(() => b.replace(paid, item(2800)), throwsFormatException);
    expect(b.postDue(start: 0, clock: now), 0);
    expect(b.linked[p.occurrenceKey], paid.id);
    expect(b.balance('a'), 17700);
  });

  test('旧期次不能确认已更改预算口径的周期账单', () {
    final b = basic();
    final p = b.add(item(2300, flow: Flow.planned).copy(auto: true));
    final stale = b.nextDue(p)!;
    final fresh = b.replace(p, p.copy(excludeBudget: true));
    expect(b.confirm(stale), isNull);
    expect(b.balance('a'), 20000);
    final paid = b.confirm(b.nextDue(fresh)!)!;
    expect(paid.excludeBudget, isTrue);
    expect(b.balance('a'), 17700);
    _checkBudget(b, 0);
  });

  test('日元隔日扣人民币，过期缺报价不补扣，撤销再手动确认不重复', () {
    final b = basic()..rates['JPY'] = Quote(45675, stamp(today), '同日');
    final plan = b.add(
      const Entry(
        -2,
        '08:00',
        '隔日票',
        4000,
        Kind.food,
        account: 'a',
        unit: 'JPY',
        nativeAmount: 1000,
        flow: Flow.planned,
        repeat: Repeat.daily,
        everyDays: 2,
        auto: true,
        settleCny: true,
      ),
    );
    final clock = DateTime(today.year, today.month, today.day, 16);
    expect(b.postDue(start: -2, clock: clock), 1);
    final paid = b.records.values.single;
    expect(paid.day, 0);
    expect(paid.raw, 4568);
    expect(paid.billPrice, (unit: 'JPY', raw: 1000));
    expect(b.linked.containsKey(plan.occurrenceKey), isFalse);
    final removed = b.withdraw(paid);
    final cold = _reopen(b);
    expect(cold.postDue(start: -2, clock: clock), 0);
    final due = cold.occurrences(cold.plans[plan.id]!, 0, 0).single;
    final manual = cold.confirm(due, settledFen: 4703)!;
    expect(cold.confirm(due, settledFen: 4703), isNull);
    expect(cold.reinstate(removed), isFalse);
    expect(cold.linked[due.occurrenceKey], manual.id);
    expect(cold.postDue(start: -2, clock: clock), 0);
    expect(cold.balance('a'), 15297);
    _checkBudget(_reopen(cold), 4703);
  });

  test('独立改删手续费被拒，整笔转账可改、撤销、删除、恢复和再打开', () {
    final b = basic();
    final tx = b.postEntry(
      const Entry(
        0,
        '10:00',
        '转出',
        5000,
        Kind.train,
        account: 'a',
        to: 'b',
        flow: Flow.transfer,
      ),
      fee: 75,
    );
    final fee = b.feeOf(tx)!;
    final rev = b.revision;
    expect(
      () => b.postEntry(fee.copy(link: ''), previous: fee),
      throwsFormatException,
    );
    expect(() => b.replace(fee, fee.copy(link: '')), throwsFormatException);
    expect(b.withdraw(fee), isEmpty);
    expect(b.remove(fee), isFalse);
    expect(b.revision, rev);
    expect(b.feeOf(tx), same(fee));
    late PostingUndo undo;
    final changed = b.postEntry(
      tx.copy(fen: 6000),
      previous: tx,
      fee: 88,
      onEdit: (edit) => undo = edit,
    );
    expect(
      (b.balance('a'), b.balance('b'), b.postedBudget().spent),
      (13912, 11000, 88),
    );
    expect(b.feeOf(changed)?.raw, 88);
    expect(undo.restore(b), isTrue);
    final cold = _reopen(b);
    final pair = cold.withdraw(cold.records[tx.id]!);
    expect(pair, hasLength(2));
    expect(
      (cold.balance('a'), cold.balance('b'), cold.postedBudget().spent),
      (20000, 5000, 0),
    );
    expect(cold.reinstate(pair), isTrue);
    expect(cold.reinstate(pair), isFalse);
    final again = _reopen(cold);
    expect(
      (again.balance('a'), again.balance('b'), again.postedBudget().spent),
      (14925, 10000, 75),
    );
    expect(again.feeOf(again.records[tx.id]!)?.id, fee.id);
  });
}
