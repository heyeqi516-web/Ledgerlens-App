import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/period.dart';
import 'package:ledger/storage.dart';

import 'bills_test.dart' show by, hit, pop, start;

void main() {
  setUp(() => setBookDay(sampleDay));
  LedgerBook newBook() => LedgerBook.blank()
    ..accounts.add(Account('card', '人民币信用卡', 0, type: AccountType.credit))
    ..rates['JPY'] = Quote(45000, stamp(today), '测试');
  Entry plan({int day = 0}) => Entry(
    day,
    '08:00',
    '日元会员',
    4500,
    Kind.cloud,
    account: 'card',
    unit: 'JPY',
    nativeAmount: 1000,
    flow: Flow.planned,
    repeat: Repeat.monthly,
    auto: true,
    settleCny: true,
  );
  DateTime now() => DateTime(today.year, today.month, today.day, 9);
  test(
    'forecast reprices, posted CNY and original JPY survive a backup and undo',
    () {
      final b = newBook();
      final p = b.add(plan());
      expect(b.forecast(b.accounts.single, 0).finalBalance, -4500);
      b.rates['JPY'] = Quote(45675, stamp(today), '更新');
      expect(b.forecast(b.accounts.single, 0).finalBalance, -4568);
      expect(b.postDue(start: 0, clock: now()), 1);
      expect(b.postDue(start: 0, clock: now()), 0);
      expect(b.confirm(p), isNull);
      final row = b.records.values.single;
      expect((row.unit, row.raw, row.fen), ('CNY', 4568, 4568));
      expect(row.billPrice, (unit: 'JPY', raw: 1000));
      expect(b.balance('card'), -4568);
      expect(b.postedBudget().spent, 4568);
      b.rates['JPY'] = Quote(52000, stamp(today), '新价');
      expect(b.postedValue(row), 4568);
      expect(b.chargeHistory(p).total, 4568);
      expect(b.nextDue(p)!.movement('card'), -5200);
      final restored = Library.preview(Library.export(b));
      final saved = restored.records.values.single;
      expect(saved.billPrice, row.billPrice);
      expect(restored.plans[p.id]!.settleCny, isTrue);
      expect(restored.balance('card'), -4568);
      restored.withdraw(saved);
      expect(restored.balance('card'), 0);
      expect(restored.postDue(start: 0, clock: now()), 0);
      expect(restored.nextDue(restored.plans[p.id]!)!.day, 0);
    },
  );
  test(
    'missing or stale rate waits for actual amount, no stale auto-backfill',
    () {
      final b = newBook()..rates.clear();
      final p = b.add(plan().copy(fen: 0));
      expect(b.needsBillRate(0, now()), isTrue);
      expect(b.postDue(start: 0, clock: now()), 0);
      expect(b.outlook(0).missing, contains('JPY'));
      b.rates['JPY'] = Quote(43000, stamp(dateAt(-1)), '旧报价');
      expect(b.postDue(start: 0, clock: now()), 0);
      expect(b.balance('card'), 0);
      expect(() => b.confirm(p, settledFen: 0), throwsFormatException);
      final charge = b.confirm(p, settledFen: 4687)!;
      expect(charge.raw, 4687);
      expect(b.balance('card'), -4687);
      expect(b.postedValue(charge), 4687);
      b.rates['JPY'] = Quote(50000, stamp(today), '当日');
      final old = b.add(plan(day: -1));
      expect(b.postDue(start: -1, clock: now()), 0);
      expect(b.nextDue(old)!.day, -1);
      expect(b.records.length, 1);
    },
  );
  test('only explicit foreign expense plans may use CNY; same currency still posts as usual', () {
    final b = newBook();
    final base = plan();
    expect(
      () => b.add(base.copy(plannedFlow: Flow.income)),
      throwsFormatException,
    );
    expect(() => b.add(base.copy(flow: Flow.expense)), throwsFormatException);
    expect(() => b.add(base.copy(account: '')), throwsFormatException);
    expect(
      () => b.add(
        const Entry(
          0,
          '08:00',
          '非法混用',
          4500,
          Kind.cloud,
          flow: Flow.planned,
          account: 'card',
          unit: 'JPY',
          nativeAmount: 1000,
        ),
      ),
      throwsFormatException,
    );
    expect(
      () => b.add(
        const Entry(
          0,
          '08:00',
          '非法混用',
          4500,
          Kind.cloud,
          account: 'card',
          unit: 'JPY',
          nativeAmount: 1000,
        ),
      ),
      throwsFormatException,
    );
    final same = b.add(
      const Entry(
        0,
        '08:00',
        '人民币',
        4500,
        Kind.cloud,
        flow: Flow.planned,
        account: 'card',
      ),
    );
    expect(b.confirm(same)!.raw, 4500);
    expect(b.balance('card'), -4500);
  });
  test('a shared subscription keeps one original price and one charge', () {
    final b = newBook();
    final p = b.add(plan());
    final paid = b.confirm(p)!;
    final share = b.openObligation(
      name: '合订',
      type: AccountType.advance,
      raw: 1000,
      unit: 'CNY',
      peer: b.card('card'),
      advance: paid,
    );
    final restored = Library.preview(Library.export(b));
    final claim = restored.records[restored.linked[p.occurrenceKey]]!;
    expect(claim.billPrice, paid.billPrice);
    expect(
      restored.records.values.where((e) => e.billPrice != null),
      hasLength(1),
    );
    restored.restoreExpense(claim, restored.card(share.id)!);
    expect(restored.balance('card'), -4500);
    expect(restored.records.values.single.billPrice, paid.billPrice);
    expect(restored.postDue(start: 0, clock: now()), 0);
  });
  testWidgets(
    'JPY subscription: choose CNY credit card, cancel, enter actual debit, undo',
    (t) async {
      final b = await start(t, '加账单');
      b.rates['JPY'] = Quote(45000, stamp(today), '测试');
      await hit(t, find.text('自己填一个'));
      await t.enterText(by('bill-name'), '日元测试');
      await t.pumpAndSettle();
      await hit(t, find.text('更多币种'));
      await hit(t, find.textContaining('日元'));
      await hit(t, by('bill-amount'));
      for (final ch in '1000'.split('')) {
        await hit(t, by('amount-$ch'));
      }
      await hit(t, find.text('完成'));
      await hit(t, by('bill-account-toggle'));
      await hit(t, find.text('工行信用卡 · CNY'));
      await hit(t, by('bill-account-toggle'));
      expect(find.text('工行信用卡 · CNY'), findsOneWidget);
      expect(find.text('人民币结算'), findsOneWidget);
      await hit(t, by('bill-save'));
      final p = b.plans.values.singleWhere((e) => e.title == '日元测试');
      expect(
        (p.unit, p.raw, p.account, p.settleCny),
        ('JPY', 1000, '工行信用卡', true),
      );
      final before = b.balance(p.account);
      await hit(t, by('dock-search'));
      await hit(t, find.text('周期账单'));
      await hit(t, find.text(p.title));
      await hit(t, by('confirm-due'));
      expect(find.text('确认入账'), findsOneWidget);
      await pop(t);
      await t.pump(const Duration(milliseconds: 500));
      expect(b.balance(p.account), before);
      await hit(t, by('confirm-due'));
      for (final ch in '46.87'.split('')) {
        await hit(t, by('amount-$ch'));
      }
      await hit(t, find.text('确认入账'));
      expect(b.balance(p.account), before - 4687);
      expect(b.records[b.linked[p.occurrenceKey]]!.billPrice, (
        unit: 'JPY',
        raw: 1000,
      ));
      await t.pump(const Duration(seconds: 1));
      await hit(t, find.text('撤销已扣'));
      expect(b.balance(p.account), before);
      expect(b.nextDue(p)!.day, 0);
      expect(t.takeException(), isNull);
    },
  );
}
