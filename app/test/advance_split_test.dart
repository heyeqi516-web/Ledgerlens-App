import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show Overview;
import 'package:ledger/storage.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'bills_test.dart' show by, hit, pop, start;
import 'overview_test.dart' show boot;
import 'recovery_test.dart' show isolated, personal;

LedgerBook _book({String currency = 'CNY', int raw = 8060, int? price}) {
  final b = LedgerBook.blank();
  if (price != null) {
    b.rates[currency] = Quote(price, '2026-12-01', '测试报价');
  }
  b.accounts.add(Account('card', '付款卡', 10000, unit: currency));
  b.add(
    Entry(
      -1,
      '11:02',
      '聚餐',
      b.convert(raw, currency) ?? 0,
      Kind.food,
      id: 'receipt',
      account: 'card',
      categoryId: 'food',
      unit: currency,
      nativeAmount: raw,
      note: '合付',
    ),
  );
  return b;
}

Account _claim(
  LedgerBook b,
  int amount,
  String person, {
  String receipt = 'receipt',
}) {
  final expense = b.records[receipt]!;
  return b.openObligation(
    name: person,
    type: AccountType.advance,
    raw: amount,
    unit: expense.unit,
    day: expense.day,
    peer: b.card(expense.account),
    advance: expense,
  );
}

Entry _portion(LedgerBook b, String id) =>
    b.records.values.singleWhere((e) => e.advanceId == id);
LedgerBook _reopen(LedgerBook b) => Library.preview(Library.export(b));
void _reverse(LedgerBook b, String id) =>
    b.restoreExpense(_portion(b, id), b.card(id)!);

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));

  testWidgets(
    'F38 choose an already-paid bill from the recent expenses sheet on a narrow dark screen',
    (t) async {
      final b = await start(t, '别人欠我', narrow: true);
      final original = b
          .postedOn(0)
          .singleWhere((e) => e.title == 'Copilot Pro');
      expect(original.occurrence, isNotEmpty);
      final balance = b.balance(original.account);
      await hit(t, find.text('记一笔应收'));
      await hit(t, find.text('替别人垫付的'));
      expect(find.text('挑一笔替别人付的'), findsOneWidget);
      expect(find.text('最近 90 天的支出'), findsOneWidget);
      await hit(t, by('advance-${original.id}'));
      expect(find.text('谁来报销'), findsOneWidget);
      expect(find.text('要报销多少'), findsOneWidget);
      expect(find.text('整笔'), findsOneWidget);
      await t.enterText(by('debt-name'), '报销方');
      await hit(t, by('debt-amount'));
      expect(find.text('要报销多少（不超过这笔本身）'), findsOneWidget);
      await hit(t, by('amount-4'));
      await hit(t, find.text('完成'));
      expect(find.text('部分'), findsOneWidget);
      expect(find.textContaining(r'$6.00'), findsWidgets);
      await hit(t, by('debt-save'));
      final claim = b.accounts.singleWhere((a) => a.name == '报销方');
      expect((claim.unit, b.outstanding(claim)), ('USD', 400));
      expect(b.balance(original.account), balance);
      final restored = _reopen(b);
      expect(restored.records[original.id]!.raw, 600);
      expect(
        restored.linked[original.occurrence],
        _portion(restored, claim.id).id,
      );
      expect(restored.records[original.id]!.occurrence, isEmpty);
      _reverse(restored, claim.id);
      expect(
        encodeEntry(restored.records[original.id]!),
        encodeEntry(original),
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F38 the last 90 civil days exclude older receipts and private mode never prints card amounts',
    (t) async {
      final b = await start(t, '别人欠我');
      final dynamic host = t.state(find.byType(Overview, skipOffstage: false));
      host.change(() {
        host.hidden = true;
        for (final e in b.records.values.toList()) {
          b.remove(e);
        }
        for (final day in [-89, -90]) {
          b.add(
            Entry(day, '17:20', '测试凭据$day', 8123, Kind.food, account: '支付宝'),
          );
        }
      });
      await t.pumpAndSettle();
      await hit(t, find.text('记一笔应收'));
      await hit(t, find.text('替别人垫付的'));
      expect(find.text('测试凭据-90'), findsNothing);
      expect(find.textContaining('81.23', findRichText: true), findsNothing);
      await hit(t, find.text('测试凭据-89'));
      expect(find.textContaining('81.23', findRichText: true), findsNothing);
      await hit(t, by('receipt-close'));
      expect(b.records.values, hasLength(2));
      expect(b.accounts.where((a) => a.type == AccountType.advance), isEmpty);
      expect(t.takeException(), isNull);
    },
  );

  test('F38 paid occurrence stays unique under partial, full and out-of-order reversals after reopening', () {
    for (final shares in const [
      [5800],
      [2001],
      [2001, 3799],
      [1700, 3000, 1100],
    ]) {
      for (final reverse in [false, true]) {
        var b = LedgerBook.blank();
        b.accounts.add(Account('card', '付款卡', 10000));
        final p = b.add(
          const Entry(
            0,
            '07:00',
            '已扣话费',
            5800,
            Kind.cloud,
            flow: Flow.planned,
            repeat: Repeat.monthly,
            account: 'card',
            auto: true,
          ),
        );
        final original = b.confirm(p, actualDay: 0, time: '07:00')!;
        final key = original.occurrence;
        final ids = <String>[];
        int spent = 5800;
        void check() {
          b = _reopen(b);
          final plan = b.plans[p.id]!;
          expect(
            b.records.values.where((e) => e.occurrence == key),
            hasLength(1),
          );
          expect(b.records[b.linked[key]]!.occurrence, key);
          expect(b.confirm(plan), isNull);
          expect(b.nextDue(plan)!.day, Repeat.monthly.occurrence(0, 1));
          expect(
            b.postDue(
              start: 0,
              clock: DateTime(today.year, today.month, today.day, 23),
            ),
            0,
          );
          expect(b.balance('card'), 4200);
          expect(b.all.sum(Flow.expense), spent);
          expect(b.position().net, 10000 - spent);
          final history = b.chargeHistory(plan);
          expect(
            (history.count, history.total, history.unpriced, history.estimated),
            (1, 5800, 0, false),
          );
          expect(
            history.rows.map((e) => e.id),
            unorderedEquals(b.records.keys),
          );
        }

        check();
        for (final (i, part) in shares.indexed) {
          ids.add(_claim(b, part, '报销方$i', receipt: original.id).id);
          spent -= part;
          check();
        }
        for (final id in reverse ? ids.reversed : ids) {
          spent += _portion(b, id).raw;
          _reverse(b, id);
          check();
        }
        expect(encodeEntry(b.records.values.single), encodeEntry(original));
      }
    }
  });

  test('F38 F40 deleting the personal remainder cannot re-charge a split bill even after collection or write-off', () {
    for (final undo in [true, false]) {
      var b = LedgerBook.blank();
      b.accounts.add(Account('card', '付款卡', 10000));
      b.accounts.add(Account('cash', '收款钱包', 0));
      final plan = b.add(
        const Entry(
          0,
          '07:00',
          '账单',
          5800,
          Kind.cloud,
          flow: Flow.planned,
          repeat: Repeat.monthly,
          account: 'card',
          auto: true,
        ),
      );
      final original = b.confirm(plan, actualDay: 0, time: '07:00')!;
      final first = _claim(b, 900, '同伴一', receipt: original.id);
      final second = _claim(b, 1400, '同伴二', receipt: original.id);
      expect(b.withdraw(original), isEmpty);
      final c = b.settle(second, b.card('cash')!, 500).first;
      final w = b.writeOffClaim(second);
      _reverse(b, first.id);
      final owner = _portion(b, second.id);
      expect(b.linked[original.occurrence], owner.id);
      expect(b.records[original.id]!.raw, 4400);
      final removed = b.withdraw(b.records[original.id]!);
      if (undo) expect(b.reinstate(removed), isTrue);
      void check() {
        b = _reopen(b);
        final p = b.plans[plan.id]!;
        expect(
          b.records.values.where((e) => e.occurrence == original.occurrence),
          hasLength(1),
        );
        expect(b.confirm(p), isNull);
        expect(
          b.postDue(
            start: 0,
            clock: DateTime(today.year, today.month, today.day, 23),
          ),
          0,
        );
        expect(b.balance('card'), undo ? 4200 : 8600);
        final history = b.chargeHistory(p);
        expect((history.count, history.total), (1, undo ? 5800 : 1400));
      }

      check();
      expect(b.balance('cash'), 500);
      final claim = b.card(second.id)!;
      b.reverseWriteOff(claim, b.records[w.id]!);
      b.reversePayment(b.records[c.id]!);
      _reverse(b, second.id);
      check();
      expect(b.balance('cash'), 0);
      expect(b.all.sum(Flow.expense), undo ? 5800 : 1400);
      if (!undo) expect(b.records.containsKey(original.id), isFalse);
    }
  });

  test('F38 F40 F52 history sums sub-fen allocations once and keeps missing quotes explicit', () {
    for (final priced in [true, false]) {
      var b = LedgerBook.blank();
      b.accounts.add(Account('card', '消费卡', 1000, unit: 'USD'));
      if (priced) b.rates['USD'] = const Quote(500000, '2026-12-01', '原价');
      final plan = b.add(
        Entry(
          0,
          '07:00',
          '外币付款',
          priced ? 1 : 0,
          Kind.cloud,
          unit: 'USD',
          nativeAmount: 2,
          account: 'card',
          flow: Flow.planned,
          repeat: Repeat.monthly,
        ),
      );
      final original = b.confirm(plan, time: '07:00')!;
      final part = _claim(b, 1, '合付方', receipt: original.id);
      b = _reopen(b);
      b.rates['USD'] = const Quote(8000000, '2026-12-29', '新价');
      b.touch();
      final payment = b.chargeHistory(b.plans[plan.id]!);
      expect((payment.rows.length, payment.count), (2, 1));
      expect(
        payment.rows.fold<int>(0, (sum, e) => sum + e.fen),
        priced ? 2 : 0,
      );
      expect(
        (payment.total, payment.unpriced, payment.estimated),
        (priced ? 1 : 0, priced ? 0 : 2, false),
      );
      b.base = 'USD';
      final native = b.chargeHistory(b.plans[plan.id]!);
      expect((native.total, native.unpriced, native.estimated), (2, 0, false));
      _reverse(b, part.id);
      expect(encodeEntry(b.records.values.single), encodeEntry(original));
    }
  });

  test('F38 F40 F52 payment, collection, fee and unpriced historic rates have distinct totals and periods', () {
    var b = LedgerBook.blank();
    final card = Account('card', '消费卡', 10000);
    b.accounts.add(card);
    final plan = b.add(
      const Entry(
        0,
        '07:00',
        '日常报销',
        8000,
        Kind.train,
        account: 'card',
        flow: Flow.planned,
        repeat: Repeat.monthly,
      ),
    );
    final row = b.confirm(plan, time: '07:00')!;
    final one = _claim(b, 2000, '报销方一', receipt: row.id);
    _claim(b, 3000, '报销方二', receipt: row.id);
    b.base = 'USD';
    b.rates['USD'] = const Quote(8000000, '2026-12-29', '第一次报价');
    final schedule = b.arrange(one, card, start: 0, periods: 2);
    final payment = b.settle(one, card, 1000, fee: 80, due: schedule);
    expect(payment, hasLength(2));
    b = _reopen(b);
    final original = b.chargeHistory(b.plans[plan.id]!);
    expect(
      (
        original.count,
        original.rows.length,
        original.total,
        original.unpriced,
        original.estimated,
      ),
      (1, 3, 1000, 0, true),
    );
    expect(
      original.rows.any((e) => payment.any((row) => row.id == e.id)),
      isFalse,
    );
    final paid = b.chargeHistory(b.plans[schedule.id]!);
    expect(
      (paid.count, paid.rows.single.id, paid.total, paid.estimated),
      (1, payment.first.id, 125, false),
    );
    expect(b.all.sum(Flow.expense), 3080);
    b.reversePayment(paid.rows.single);
    expect(b.chargeHistory(b.plans[schedule.id]!).count, 0);
    expect(b.chargeHistory(b.plans[plan.id]!).total, 1000);
    expect(b.all.sum(Flow.expense), 3000);
  });

  testWidgets(
    'F38 reverting an unpaid claim offers to cancel only its own paused collection plan',
    (t) async {
      await boot(t, classic: true);
      final dynamic host = t.state(find.byType(Overview));
      final b = host.book as LedgerBook;
      final original = b.postedOn(0).singleWhere((e) => e.title == '地铁');
      final balance = b.balance(original.account);
      final originalPlans = b.plans.keys.toSet();
      late Account claim;
      late Entry paused;
      host.change(() {
        claim = _claim(b, 200, '待报销方', receipt: original.id);
        final schedule = b.arrange(claim, b.card('微信')!, start: 2, periods: 2);
        paused = b.replace(schedule, schedule.copy(paused: true));
      });
      await t.pumpAndSettle();
      await hit(t, by('dock-search'));
      await hit(t, find.text('别人欠我'));
      await hit(t, by('loan-row-${claim.id}'));
      await hit(t, by('loan-payment-${_portion(b, claim.id).id}'));
      await hit(t, find.text('恢复为支出'));
      expect(find.textContaining('同时取消这笔垫付的 1 个收款计划'), findsOneWidget);
      await hit(t, find.text('取消'));
      expect(b.plans[paused.id], same(paused));
      expect(b.outstanding(claim), 200);
      await hit(t, find.text('恢复为支出'));
      await hit(t, find.text('恢复为支出'));
      expect(b.plans.keys, unorderedEquals(originalPlans));
      expect(b.card(claim.id), isNull);
      final copy = _reopen(b);
      expect(copy.balance(original.account), balance);
      expect(encodeEntry(copy.records[original.id]!), encodeEntry(original));
      expect(t.takeException(), isNull);
    },
  );

  test('F38 an expired confirmation cannot cancel a changed collection, a payment or an unrelated plan', () {
    final b = _book();
    final c = _claim(b, 2800, '同行');
    final e = _portion(b, c.id);
    final peer = b.card('card')!;
    final plan = b.arrange(c, peer, start: 0, periods: 2);
    final stale = b.collectionPlans(c);
    final current = b.replace(plan, plan.copy(paused: true));
    final other = b.add(
      const Entry(
        1,
        '09:00',
        '无关计划',
        100,
        Kind.train,
        account: 'card',
        flow: Flow.planned,
      ),
    );
    void blocked(Entries rows) {
      final before = Library.export(b);
      expect(
        () => b.restoreExpense(e, c, cancelPlans: rows),
        throwsFormatException,
      );
      expect(Library.export(b), before);
    }

    blocked([]);
    blocked(stale);
    blocked([current, current]);
    blocked([current, other]);
    final valid = b.collectionPlans(c);
    final payment = b.settle(c, peer, 100).first;
    blocked(valid);
    b.reversePayment(payment);
    b.restoreExpense(e, c, cancelPlans: valid);
    expect(_reopen(b).plans.keys, [other.id]);
    expect(b.records['receipt']!.raw, 8060);
  });

  for (final full in [true, false]) {
    testWidgets(
      'F38 F40 stale bill undo never removes the protected reimbursement, full=$full',
      (t) async {
        await boot(t, classic: true);
        final dynamic host = t.state(find.byType(Overview));
        final b = host.book as LedgerBook;
        final plan = b.plans.values.singleWhere((e) => e.title == 'X 订阅');
        final due = b.nextDue(plan)!;
        host.settle(due.day);
        await t.pumpAndSettle();
        await hit(t, by('deck'));
        await hit(t, find.text('标记已扣'));
        expect(find.text('撤销已扣'), findsOneWidget);
        final staleUndo = t.widget<GestureDetector>(by('confirm-due')).onTap!;
        final original = b.records[b.linked[due.occurrenceKey]]!;
        final balance = b.balance(original.account);
        final part = full ? original.raw : original.raw ~/ 2;
        late Account claim;
        // Keep the confirmation sheet around as if the data had just changed
        // in a second view. Its captured row, even with the same id, is stale.
        host.change(() {
          claim = _claim(b, part, '第二个页面', receipt: original.id);
        });
        await t.pumpAndSettle();
        await t.pump(const Duration(seconds: 1));
        expect(find.text('撤销已扣'), findsNothing);
        expect(find.text('已付款'), findsOneWidget);
        expect(find.text('查看记录'), findsOneWidget);
        // Even a pending event on the original control is safe.
        staleUndo();
        await t.pumpAndSettle();
        final copy = _reopen(b);
        final protected = _portion(copy, claim.id);
        expect(copy.linked[due.occurrenceKey], protected.id);
        expect(copy.balance(original.account), balance);
        expect(copy.outstanding(copy.card(claim.id)!), part);
        expect(copy.confirm(due), isNull);
        expect(copy.nextDue(copy.plans[plan.id]!)!.day, greaterThan(due.day));
        _reverse(copy, claim.id);
        expect(encodeEntry(copy.records[original.id]!), encodeEntry(original));
        await hit(t, find.text('查看记录'));
        expect(find.text('确认记录'), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  }

  for (final partial in [true, false]) {
    testWidgets(
      'F38 from a payment to a receivable leaves only personal spending editable, partial=$partial',
      (t) async {
        await boot(t, classic: true, size: const Size(360, 745));
        final dynamic host = t.state(find.byType(Overview));
        final LedgerBook b = host.book;
        final purchase = b.on(0).singleWhere((e) => e.title == '地铁');
        final expense = b.month(today).sum(Flow.expense);
        final balance = b.balance(purchase.account);
        await hit(t, by('deck'));
        await hit(t, by('tear-0-08:21-地铁'));
        await hit(t, find.text('标为垫付'));
        await t.enterText(by('debt-name'), '同伴');
        if (partial) {
          Future<void> enter(String value) async {
            await hit(t, by('debt-amount'));
            for (final c in value.split('')) {
              await hit(t, by('amount-$c'));
            }
            await hit(t, find.text('完成'));
          }

          await enter('5.01');
          await hit(t, by('debt-save'));
          expect(find.text('垫付不能超过这笔支出'), findsOneWidget);
          expect(b.records[purchase.id], same(purchase));
          await enter('2.01');
          expect(find.textContaining('2.99'), findsWidgets);
        }
        await hit(t, by('debt-save'));
        final claim = b.accounts.singleWhere((a) => a.name == '同伴');
        final amount = partial ? 201 : 500;
        expect(b.outstanding(claim), amount);
        expect(b.month(today).sum(Flow.expense), expense - amount);
        expect(b.balance(purchase.account), balance);
        expect(find.text('应收总额'), findsOneWidget);
        expect(by('loan-payment-${_portion(b, claim.id).id}'), findsOneWidget);
        await pop(t);
        expect(find.text('标为垫付'), partial ? findsOneWidget : findsNothing);
        expect(find.text('再记一笔'), partial ? findsOneWidget : findsNothing);
        if (partial) {
          expect(b.records[purchase.id]!.raw, 299);
        } else {
          expect(b.records[purchase.id]!.advanceId, claim.id);
          expect(by('deck'), findsOneWidget);
        }
        expect(t.takeException(), isNull);
      },
    );
  }

  test(
    'F38 partial claim, subsequent collection and reversal survive disk reopen',
    () async {
      final root = await isolated();
      final lib = await personal(root);
      final b = lib.book;
      final input = _book();
      b.accounts.addAll([...input.accounts, Account('cash', '收款钱包', 0)]);
      final original = b.add(input.records['receipt']!);
      expect(b.position().net, 1940);
      final advance = _claim(b, 2800, '同行人');
      expect(b.balance('card'), 1940);
      expect(b.position().net, 4740);
      expect(b.all.sum(Flow.expense), 5260);
      expect(b.records[original.id]!.raw, 5260);
      expect(_portion(b, advance.id).raw, 2800);
      expect(b.outstanding(advance), 2800);
      final collection = b.settle(advance, b.card('cash')!, 1100).first;
      expect(b.position().net, 4740);
      expect(b.all.sum(Flow.income), 0);
      expect(await lib.save(), isTrue);
      await lib.flush();
      final fresh = await personal(root);
      final copy = fresh.book;
      expect(copy.outstanding(copy.card(advance.id)!), 1700);
      expect(copy.balance('cash'), 1100);
      expect(() => _reverse(copy, advance.id), throwsFormatException);
      copy.reversePayment(copy.records[collection.id]!);
      _reverse(copy, advance.id);
      expect(copy.position().net, 1940);
      expect(copy.balance('cash'), 0);
      expect(copy.balance('card'), 1940);
      expect(copy.all.sum(Flow.expense), 8060);
      expect(copy.all.sum(Flow.income), 0);
      expect(copy.obligations, isEmpty);
      expect(encodeEntry(copy.records.values.single), encodeEntry(original));
      expect(await fresh.save(), isTrue);
      await fresh.flush();
      final cold = (await personal(root)).book;
      expect(encodeEntry(cold.records.values.single), encodeEntry(original));
    },
  );

  test('F38 independent reimbursements can consume the final cent and reverse in any order', () {
    for (final order in const [
      [0, 1, 2],
      [0, 2, 1],
      [1, 0, 2],
      [1, 2, 0],
      [2, 0, 1],
      [2, 1, 0],
    ]) {
      var b = _book();
      final original = encodeEntry(b.records.values.single);
      const portions = [1501, 3000, 3559];
      final ids = [
        for (final (i, part) in portions.indexed) _claim(b, part, '参与人$i').id,
      ];
      expect(b.records.containsKey('receipt'), isFalse);
      expect(b.balance('card'), 1940);
      expect(b.all.sum(Flow.expense), 0);
      expect(b.position().net, 10000);
      int spent = 0;
      for (final i in order) {
        b = _reopen(b);
        _reverse(b, ids[i]);
        spent += portions[i];
        expect(b.balance('card'), 1940);
        expect(b.all.sum(Flow.expense), spent);
        expect(b.position().net, 10000 - spent);
        expect(b.records['receipt']!.raw, spent);
      }
      expect(encodeEntry(b.records.values.single), original);
    }
  });

  test('F38 never merge into a deleted or edited purchase, even with a matching title', () {
    for (final change in ['remove', 'note', 'amount']) {
      final b = _book();
      final id = _claim(b, 2800, '收款方').id;
      final current = b.records['receipt']!;
      final other = b.add(current.copy(id: 'other'));
      if (change == 'remove') {
        b.remove(current);
      } else {
        b.replace(
          current,
          change == 'note' ? current.copy(note: '后改') : current.copy(fen: 5261),
        );
      }
      final before = b.balance('card');
      final spent = b.all.sum(Flow.expense);
      final edited = b.records['receipt'];
      final restored = _reopen(b);
      _reverse(restored, id);
      expect(restored.balance('card'), before);
      expect(restored.all.sum(Flow.expense), spent + 2800);
      expect(restored.records.values.where((e) => e.raw == 2800), hasLength(1));
      expect(encodeEntry(restored.records[other.id]!), encodeEntry(other));
      if (edited == null) {
        expect(restored.records.containsKey('receipt'), isFalse);
      } else {
        expect(encodeEntry(restored.records['receipt']!), encodeEntry(edited));
      }
    }
  });

  test('F38 splitting and merging preserve historic and absent valuations including fractions below one fen', () {
    for (final price in <int?>[7125000, 200000, 1, null]) {
      final b = _book(currency: 'USD', raw: 6, price: price);
      final original = b.records.values.single;
      final old = encodeEntry(original);
      b.rates['USD'] = const Quote(8000000, '2026-12-21', '新报价');
      b.touch();
      final first = _claim(b, 5, '甲');
      final raw = _portion(b, first.id);
      expect(raw.fen, price == null ? 0 : (price * 5 + 500000) ~/ 1000000);
      expect(raw.hasQuote, price != null);
      expect(b.records['receipt']!.hasQuote, price != null);
      expect(b.balance('card'), 9994);
      final again = _reopen(b);
      final second = _claim(again, 1, '乙');
      final cold = _reopen(again);
      _reverse(cold, first.id);
      _reverse(cold, second.id);
      expect(encodeEntry(cold.records.values.single), old);
      expect(cold.all.sum(Flow.expense), original.fen);
      expect(cold.balance('card'), 9994);
    }
  });

  test('F38 a historic reporting price follows each share; absence of a snapshot remains explicit', () {
    for (final historic in [false, true]) {
      var b = LedgerBook.blank();
      b.accounts.add(Account('card', '日常', 10000));
      if (historic) {
        b.rates['USD'] = const Quote(7200000, '2026-12-01', '原价');
      }
      final original = b.add(
        const Entry(
          -1,
          '14:08',
          '采购',
          7920,
          Kind.market,
          account: 'card',
          id: 'receipt',
        ),
      );
      b.rates['USD'] = const Quote(8000000, '2026-12-29', '当前');
      b.base = 'USD';
      b.touch();
      final claim = _claim(b, 720, '同行者');
      b = _reopen(b);
      expect(_portion(b, claim.id).bookedRates, original.bookedRates);
      final left = b.records['receipt']!;
      expect(left.bookedRates, original.bookedRates);
      expect(b.estimatesPosted(left), !historic);
      expect(b.postedTotal([left]), historic ? 1000 : 900);
      _reverse(b, claim.id);
      final restored = _reopen(b);
      final row = restored.records.values.single;
      expect(row.bookedRates, original.bookedRates);
      expect(restored.estimatesPosted(row), !historic);
      expect(restored.postedTotal([row]), historic ? 1100 : 990);
    }
  });

  test('F38 invalid portions are atomic; legacy full claims keep their two-field link', () {
    final b = _book();
    final original = b.records.values.single;
    final initial = Library.export(b);
    for (final raw in [-1, 0, 8061]) {
      expect(() => _claim(b, raw, '不应添加'), throwsFormatException);
      expect(Library.export(b), initial);
    }
    final id = _claim(b, 8060, '全额').id;
    expect(_portion(b, id).link, 'advance:$id');
    final restored = _reopen(b);
    _reverse(restored, id);
    expect(encodeEntry(restored.records.values.single), encodeEntry(original));
    final partial = _claim(restored, 3010, '待收');
    final row = _portion(restored, partial.id);
    expect(restored.canAdvance(row), isFalse);
    expect(restored.canAdvance(original), isFalse);
    for (final value in [
      'receipt',
      '@8060',
      'receipt@3010',
      'receipt@0',
      'receipt@1.2',
      '${row.id}@8060',
    ]) {
      final payload = jsonDecode(Library.export(restored)) as Json;
      final changed = (payload['entries'] as List).singleWhere(
        (e) => e['id'] == row.id,
      );
      changed['link'] = 'advance:${partial.id}:$value';
      expect(() => Library.preview(jsonEncode(payload)), throwsFormatException);
    }
  });
}
