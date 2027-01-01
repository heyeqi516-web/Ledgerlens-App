import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/statement_import.dart';

void main() {
  setUp(() => setBookDay(sampleDay));
  test('two payments can survive review, reopen and import replay', () {
    final b = LedgerBook.blank()
      ..accounts.addAll([Account('a', '卡甲', 10000), Account('b', '卡乙', 10000)]);
    const csv =
        '交易时间,交易对方,收/支,金额,账户\n2026-12-29 09:03:04,咖啡店,支出,9.90,卡甲\n2026-12-29 09:03:56,咖啡店,支出,9.90,卡乙';
    final p = StatementPreview.read(b, csv);
    expect(p.conflicts.single.match.reason, '账户不同');
    p.conflicts.single.keep = true;
    p.resolve();
    expect(p.book.balance('a'), 9010);
    expect(p.book.balance('b'), 9010);
    expect(b.records, isEmpty);
    final replay = StatementPreview.read(decodeBook(encodeBook(p.book)), csv);
    expect(replay.duplicates, 2);
    expect(replay.conflicts, isEmpty);
  });
  test('reviewing a match preserves the original and avoids replay', () {
    final b = LedgerBook.blank();
    b.postEntry(
      const Entry(0, '09:03', '咖啡店', 990, Kind.coffee, account: '', note: '原始'),
    );
    const csv = '交易时间,交易对方,收/支,金额\n2026-12-29 09:04,咖啡店（东门店）,支出,9.90';
    final p = StatementPreview.read(b, csv);
    expect(p.conflicts.length, 1);
    p.resolve();
    expect(p.book.records.values.single.note, '原始');
    expect(
      StatementPreview.read(decodeBook(encodeBook(p.book)), csv).conflicts,
      isEmpty,
    );
  });

  test(
    'invalid refund dates and amounts explain how to retry without posting',
    () {
      final b = LedgerBook.blank()..accounts.add(Account('a', '卡甲', 20000));
      final p = b.postEntry(
        const Entry(-1, '12:00', '午餐', 2600, Kind.food, account: 'a'),
      );
      b.refund(p, 1000, day: 0, time: '10:00', account: 'a');
      final before = encodeBook(b);
      for (final (day, amount, message) in [
        (-2, 500, '退款日期早于消费'),
        (1, 500, '退款日期不能晚于今天'),
        (0, 0, '请填写退款金额'),
        (0, 1601, '超过可退金额'),
      ]) {
        expect(
          () => b.refund(p, amount, day: day, time: '12:00', account: 'a'),
          throwsA(
            isA<FormatException>().having((e) => e.message, 'message', message),
          ),
        );
        expect(encodeBook(b), before);
      }
    },
  );

  test('refund is a net expense and persists with its purchase', () {
    final b = LedgerBook.blank()
      ..budget = 20000
      ..weekBudget = 20000;
    b.caps['market'] = 20000;
    b.accounts.addAll([Account('a', '卡甲', 20000), Account('b', '卡乙', 0)]);
    final p = b.postEntry(
      const Entry(
        0,
        '09:00',
        '超市',
        8900,
        Kind.market,
        account: 'a',
        categoryId: 'market',
      ),
    );
    final r = b.refund(p, 2000, day: 0, time: '11:00', account: 'b');
    expect(r.sign, '+');
    expect(b.balance('a'), 11100);
    expect(b.balance('b'), 2000);
    expect(b.postedBudget().left, 13100);
    expect(b.postedBudget(weekly: true).spent, 6900);
    expect(b.postedBudget(categoryId: 'market').spent, 6900);
    expect(b.withdraw(p), isEmpty);
    expect(
      () => b.refund(p, 7000, day: 0, time: '12:00', account: 'b'),
      throwsFormatException,
    );
    final copy = decodeBook(encodeBook(b));
    expect(copy.refunded(p.id), 2000);
    final old = copy.records[p.id]!;
    final next = copy.postEntry(old.copy(excludeBudget: true), previous: old);
    expect(copy.postedBudget().spent, 0);
    expect(copy.refundsOf(next).single.excludeBudget, isTrue);
    expect(copy.withdraw(copy.records[r.id]!).length, 1);
    expect(copy.balance('b'), 0);
    expect(copy.hasRefunds(next), isFalse);
  });
  test(
    'credit belongs to settlement month and the original remains unchanged',
    () {
      final b = LedgerBook.blank()..budget = 20000;
      final p = b.postEntry(
        const Entry(-32, '09:00', '外卖', 8900, Kind.food, account: ''),
      );
      b.refund(p, 2000, day: 0, time: '09:00', account: '');
      expect(b.postedBudget().left, 22000);
      expect(b.postedBudget(anchor: -32).spent, 8900);
      expect(b.postedTotal(b.records.values), 6900);
    },
  );

  test(
    'link and unlink an imported income after reopening without another credit',
    () {
      final b = LedgerBook.blank()..budget = 20000;
      b.accounts.addAll([Account('a', '卡甲', 20000), Account('b', '卡乙', 0)]);
      final p = b.postEntry(
        const Entry(
          -1,
          '09:00',
          '鞋',
          8900,
          Kind.market,
          account: 'a',
          categoryId: 'market',
        ),
      );
      const csv = '交易时间,交易对方,收/支,金额,账户\n2026-12-29 09:03,鞋店退货,收入,20.00,卡乙';
      final preview = StatementPreview.read(b, csv);
      final ledger = preview.book;
      final original = ledger.records[p.id]!;
      final credit = ledger.existingCredits(original).single;
      final row = ledger.linkCredit(original, credit);
      expect(row.id, credit.id);
      expect(ledger.balance('b'), 2000);
      expect(ledger.balance('a'), 11100);
      expect(ledger.postedBudget().left, 13100);
      expect(ledger.records.length, 2);
      expect(ledger.withdraw(row), isEmpty);
      expect(() => ledger.linkCredit(original, credit), throwsFormatException);
      expect(ledger.records.values.where((e) => e.income), isEmpty);
      final reopened = decodeBook(encodeBook(ledger));
      final finder = FinderIndex(reopened);
      expect(finder.quick('退款', hide: false).single.id, credit.id);
      expect(finder.quick('鞋店退货', hide: false).single.id, credit.id);
      expect(finder.quick('20', hide: true), isEmpty);
      expect(finder.quick('20', hide: false).single.id, credit.id);
      final shifted = StatementPreview.read(
        reopened,
        csv.replaceAll('09:03', '09:04'),
      );
      expect(shifted.conflicts.single.match.entry.id, credit.id);
      expect(shifted.conflicts.single.match.reason, '已登记退款');
      final replay = StatementPreview.read(reopened, csv);
      expect(replay.duplicates, 1);
      expect(replay.entries, isEmpty);
      final income = reopened.unlinkCredit(reopened.records[row.id]!);
      expect(encodeEntry(income), encodeEntry(credit));
      expect(reopened.balance('b'), 2000);
      expect(reopened.records.length, 2);
      expect(reopened.postedBudget().left, 11100);
      expect(reopened.refunded(p.id), 0);
    },
  );

  test('budget totals and assistant evidence share inclusion rules', () {
    final b = LedgerBook.blank()..budget = 20000;
    b.postEntry(
      const Entry(
        0,
        '09:00',
        '外卖',
        8900,
        Kind.food,
        account: '',
        excludeBudget: true,
      ),
    );
    expect(b.answer('本月预算').rows, isEmpty);
    expect(b.postedBudget().spent, 0);
    expect(b.postedTotal(b.records.values), 8900);
  });

  test('a single payment changes card without changing later settings', () {
    final b = LedgerBook.blank()
      ..accounts.addAll([Account('a', '卡甲', 20000), Account('b', '卡乙', 20000)]);
    b.options.addAll({'payment.wx.account': 'a', 'payment.auto': true});
    PaymentReceipt row(String id, int amount) =>
        PaymentReceipt(id, 'wx', sampleDay, '餐饮', amount, true, 'ok');
    final r = row('first', 2000);
    r.forAccount('b').post(b);
    row('second', 1200).post(b);
    expect(b.balance('a'), 18800);
    expect(b.balance('b'), 18000);
    expect(r.account(b), 'a');
    expect(b.options['payment.auto'], true);
    expect(() => r.post(b), throwsFormatException);
    expect(
      () => row('bad', 2000).forAccount('missing').post(b),
      throwsFormatException,
    );
  });

  test('manual merchant rules outlive individual choices and backup', () {
    final b = LedgerBook.blank();
    final food = b.category('food')!, market = b.category('market')!;
    b.rememberMerchant('店铺', food);
    expect(b.suggestMerchant('店铺'), food);
    b.rememberMerchant('店铺', market);
    expect(b.suggestMerchant('店铺'), isNull);
    b.setMerchantRule('店铺', food.id);
    b.rememberMerchant('店铺', market);
    expect(decodeBook(encodeBook(b)).suggestMerchant('店铺')?.id, 'food');
    b.setMerchantRule('店铺', MerchantMemory.off);
    expect(b.suggestMerchant('店铺'), isNull);
    b.setMerchantRule('店铺', null);
    b.rememberMerchant('店铺', market);
    expect(b.suggestMerchant('店铺'), market);
  });

  test(
    'phone batch applies atomically, rejects stale changes and supports undo',
    () {
      final b = LedgerBook.blank()..accounts.add(Account('w', '钱包', 20000));
      final edits = PostingEdits(b);
      final rows = [
        for (final n in [1000, 2000, 3000])
          b.postEntry(
            Entry(
              0,
              '11:00',
              '外卖',
              n,
              Kind.market,
              categoryId: 'market',
              account: 'w',
            ),
          ),
      ];
      final preview = edits.preview(rows, categoryId: 'food', exclude: true);
      final rev = b.revision;
      expect(b.postedBudget().spent, 6000);
      edits.commit(preview, rev);
      expect(b.postedBudget().spent, 0);
      expect(b.balance('w'), 14000);
      expect(() => edits.commit(preview, rev), throwsFormatException);
      edits.commit([
        for (final r in preview) (before: r.after, after: r.before),
      ], b.revision);
      expect(b.postedBudget().spent, 6000);
      expect(b.balance('w'), 14000);
    },
  );
}
