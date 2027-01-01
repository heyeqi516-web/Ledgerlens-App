import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart'
    show BrandTile, ClassicStatement, Ledger, Overview, device;
import 'package:ledger/period.dart';
import 'package:ledger/storage.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'bills_test.dart' show by, hit, pop;
import 'pass_test.dart' show png, setField, showAndTap;
import 'posting_test.dart' show tap, press;
import 'recovery_test.dart' show isolated, personal;

class _CalendarLedger extends Library {
  _CalendarLedger(LedgerBook ledger) : super(Directory('.')) {
    sample = ledger;
  }
  @override
  Future<bool> save({bool prefsOnly = false}) async => true;
}

LedgerBook _book() => LedgerBook.blank(demo: true)
  ..accounts.addAll([
    Account('primary', '日常卡', 50000),
    Account('backup', '备用金', 10000),
  ]);

Future<void> _mount(WidgetTester t, LedgerBook b, {bool hidden = false}) async {
  final messages = t.binding.defaultBinaryMessenger;
  messages.setMockMethodCallHandler(device, (call) async => null);
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(360, 750);
  addTearDown(() {
    messages.setMockMethodCallHandler(device, null);
    t.view.reset();
  });
  final lib = _CalendarLedger(b)..preferences['hidden'] = hidden;
  await t.pumpWidget(Ledger(key: UniqueKey(), library: lib));
  await t.pumpAndSettle();
}

Future<void> _claimDetails(WidgetTester t, Account c) async {
  await hit(t, by('dock-search'));
  await hit(t, find.text('别人欠我'));
  await hit(t, by('loan-row-${c.id}'));
}

Future<void> _amount(WidgetTester t, String number) async {
  for (final digit in number.split('')) {
    await hit(t, by('amount-$digit'));
  }
  await hit(t, find.text('完成'));
}

void main() {
  setUp(() => setBookDay(DateTime(2028, 1, 3)));
  tearDown(() => setBookDay(sampleDay));

  test('obligation images are validated before any posting', () {
    final b = _book();
    final peer = b.card('primary')!;
    final before = Library.export(b);
    Account create(String art) => b.openObligation(
      name: '相机',
      type: AccountType.debt,
      unit: 'CNY',
      raw: 12000,
      peer: peer,
      emblem: art,
    );
    expect(() => create('oops'), throwsFormatException);
    expect(Library.export(b), before);
    final c = create(png);
    final next = Library.preview(Library.export(b));
    expect(next.card(c.id)!.emblem, png);
    expect(next.outstanding(next.card(c.id)!), 12000);
    expect(next.balance(peer.id), 62000);
    expect(next.records, hasLength(1));
  });

  testWidgets(
    'an instalment uses the same icon in detail, restore and reset without changing amounts',
    (t) async {
      final b = _book();
      final debt = b.openObligation(
        name: '相机',
        type: AccountType.installment,
        raw: 12000,
        unit: 'CNY',
      );
      final plan = b.arrange(
        debt,
        b.card('primary')!,
        start: 2,
        periods: 3,
        auto: true,
      );
      final due = b.nextDue(plan)!.occurrenceKey;
      final net = b.position().net;
      await _mount(t, b);
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        device,
        (call) async => call.method == 'pickEmblem' ? png : null,
      );
      await hit(t, by('dock-search'));
      await hit(t, find.text('欠款'));
      await hit(t, by('loan-row-${debt.id}'));
      for (final commit in [false, true]) {
        await hit(t, find.text('编辑'));
        await hit(t, by('debt-mark'));
        expect(t.widget<TextField>(by('mark-query')).controller!.text, '相机');
        await hit(t, by('mark-photo'));
        expect(
          find.descendant(
            of: by('debt-mark'),
            matching: find.byType(BrandTile),
          ),
          findsOneWidget,
        );
        expect(debt.emblem, isEmpty);
        if (!commit) {
          await pop(t);
          expect(debt.emblem, isEmpty);
        } else {
          await hit(t, by('debt-save'));
        }
      }
      expect(debt.emblem, png);
      expect(find.byType(BrandTile), findsWidgets);
      expect(Library.preview(Library.export(b)).card(debt.id)!.emblem, png);
      await hit(t, find.text('编辑'));
      await hit(t, by('debt-mark'));
      await hit(t, find.text('恢复默认'));
      expect(debt.emblem, png);
      await hit(t, by('debt-save'));
      expect(debt.emblem, isEmpty);
      expect((b.position().net, b.outstanding(debt)), (net, 12000));
      expect(b.nextDue(plan)!.occurrenceKey, due);
      expect(b.records, isEmpty);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F37 F40 the instalment ticket pins principal and fee until an explicit undo',
    (t) async {
      final b = _book();
      final bank = b.card('primary')!;
      final debt = b.openObligation(
        name: '小额分期',
        type: AccountType.installment,
        raw: 12000,
        unit: 'CNY',
      );
      final p = b.arrange(debt, bank, start: 2, periods: 3, auto: true);
      final key = b.nextDue(p)!.occurrenceKey;
      await _mount(t, b);
      await hit(t, by('dock-search'));
      await hit(t, find.text('欠款'));
      await hit(t, by('loan-row-${debt.id}'));
      await hit(t, find.text('每期还'));
      await hit(t, find.text('确认转账'));
      await hit(t, by('payment-options'));
      await hit(t, find.text('利息与费用'));
      await _amount(t, '1.25');
      await hit(t, find.text('完成'));
      final confirm = t.getCenter(by('key-完成'));
      await t.tapAt(confirm);
      await t.tapAt(confirm);
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 7));
      expect((b.balance(bank.id), b.outstanding(debt)), (45875, 8000));
      expect(b.records.length, 2);
      expect(b.linked.keys, [key]);
      expect(b.feeOf(b.records[b.linked[key]]!)?.raw, 125);
      expect(find.text('确认转账'), findsNothing);
      expect(find.text('撤销转账'), findsOneWidget);
      await hit(t, find.text('撤销转账'));
      expect((b.balance(bank.id), b.outstanding(debt)), (50000, 12000));
      expect(b.records, isEmpty);
      expect(b.linked, isEmpty);
      expect(b.autoHolds, contains(key));
      expect(b.nextDue(p)!.occurrenceKey, key);
      final reopened = Library.preview(Library.export(b));
      expect(reopened.nextDue(reopened.plans[p.id]!)!.occurrenceKey, key);
      expect(reopened.balance(bank.id), 50000);
      expect(reopened.records, isEmpty);
      expect(find.text('确认转账'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F37 a repeated continue tap cannot duplicate a partial principal payment',
    (t) async {
      final b = _book();
      final bank = b.card('primary')!;
      final debt = b.openObligation(
        name: '借款测试',
        type: AccountType.installment,
        raw: 12000,
        unit: 'CNY',
      );
      final p = b.arrange(debt, bank, start: 2, periods: 3, auto: true);
      final key = b.nextDue(p)!.occurrenceKey;
      await _mount(t, b);
      await hit(t, by('dock-search'));
      await hit(t, find.text('欠款'));
      await hit(t, by('loan-row-${debt.id}'));
      await hit(t, by('repay'));
      await hit(t, by('key-1'));
      await hit(t, by('key-5'));
      final next = t.getCenter(by('key-再记'));
      await t.tapAt(next);
      await t.tapAt(next);
      await t.pumpAndSettle();
      expect((b.balance(bank.id), b.outstanding(debt)), (48500, 10500));
      expect(b.records.length, 1);
      expect(b.linked, isEmpty);
      expect(b.nextDue(p)!.occurrenceKey, key);
      await hit(t, by('key-7'));
      await hit(t, by('key-完成'));
      expect((b.balance(bank.id), b.outstanding(debt)), (47800, 9800));
      expect(b.records.length, 2);
      expect(b.all.sum(Flow.expense), 0);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'cycle edits keep historical periods and do not move custom ranges',
    (t) async {
      final b = _book();
      await _mount(t, b);
      final dynamic host = t.state(find.byType(Overview));
      final dynamic window = host.window;
      final past = dayOffset(DateTime(2027, 10, 1));
      window.select(b.rangeFor(Period.month, anchor: past));
      await hit(t, by('dock-search'));
      await hit(t, find.text('全部设置'));
      await hit(t, by('book-settings'));
      await hit(t, find.text('月报起始日'));
      await hit(t, by('month-origin-25'));
      expect(dateAt(window.start as int), DateTime(2027, 10, 25));
      expect(dateAt(window.end as int), DateTime(2027, 11, 24));
      expect(window.initial, b.rangeFor(Period.month));
      final oldWeek = b.rangeFor(Period.week, anchor: past);
      window.select(oldWeek);
      await hit(t, find.text('每周起始日'));
      await hit(t, find.text('周日'));
      expect(window.span, b.rangeFor(Period.week, anchor: oldWeek.start + 3));
      expect(dateAt(window.start as int).weekday, DateTime.sunday);
      const custom = DaySpan(-45, -17);
      window.select(custom);
      await hit(t, find.text('月报起始日'));
      await hit(t, by('month-origin-18'));
      expect(window.span, custom);
      expect(window.initial, b.rangeFor(Period.month));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F38 partially collected advance can be written off and reopened without inventing income or new collections',
    (t) async {
      final b = _book();
      final card = b.card('primary')!;
      final ticket = b.add(
        const Entry(
          -8,
          '11:10',
          '车票',
          10000,
          Kind.train,
          account: 'primary',
          categoryId: 'train',
        ),
      );
      final claim = b.openObligation(
        name: '春游垫付',
        type: AccountType.advance,
        raw: 10000,
        unit: 'CNY',
        day: ticket.day,
        peer: card,
        advance: ticket,
      );
      final installment = b.arrange(
        claim,
        card,
        start: 0,
        periods: 2,
        auto: true,
      );
      expect((b.balance(card.id), b.position().net), (40000, 60000));
      await _mount(t, b);
      await _claimDetails(t, claim);
      await hit(t, by('repay'));
      await press(t, '30');
      await hit(t, by('key-完成'));
      expect(
        (b.outstanding(claim), b.balance(card.id), b.position().net),
        (7000, 43000, 60000),
      );
      expect(b.linked, isEmpty);
      expect(b.upcoming(0, 60).map((e) => e.raw), [5000, 2000]);
      await showAndTap(t, '核销剩余本金');
      await hit(t, find.text('取消'));
      expect(b.outstanding(claim), 7000);
      await showAndTap(t, '核销剩余本金');
      await hit(t, find.text('核销'));
      expect(
        (b.outstanding(claim), b.balance(card.id), b.position().net),
        (0, 43000, 53000),
      );
      expect(b.all.posted, isEmpty);
      expect(b.nextDue(installment), isNull);
      expect(b.principalActivity(claim), (
        total: 10000,
        paid: 3000,
        writtenOff: 7000,
        adjusted: 0,
      ));
      expect(find.textContaining('已收100%'), findsNothing);
      expect(find.text('已结清 · 部分核销'), findsOneWidget);
      expect(find.text('¥30.00  ·  30%'), findsOneWidget);
      expect(find.text('已核销'), findsOneWidget);
      expect(b.postDue(start: 0, clock: DateTime(2028, 3)), 0);
      await hit(t, find.text('撤销'));
      expect((b.outstanding(claim), b.position().net), (7000, 60000));
      expect(b.principalActivity(claim).writtenOff, 0);
      await showAndTap(t, '核销剩余本金');
      await hit(t, find.text('核销'));

      final restored = Library.preview(Library.export(b));
      final restoredClaim = restored.card(claim.id)!;
      await _mount(t, restored);
      await _claimDetails(t, restoredClaim);
      expect(find.text('已结清 · 部分核销'), findsOneWidget);
      await showAndTap(t, '撤销核销');
      await hit(t, find.text('撤销核销'));
      expect(restored.balance(card.id), 43000);
      expect(restored.position().net, 60000);
      expect(restored.outstanding(restoredClaim), 7000);
      expect(restored.all.posted, isEmpty);
      expect(restored.upcoming(0, 60).map((e) => e.raw), [5000, 2000]);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F37 F38 editing a loan updates the existing item and future labels without rewriting history',
    (t) async {
      final b = _book();
      final peer = b.card('primary')!;
      final claim = b.openObligation(
        name: '借出',
        type: AccountType.loan,
        unit: 'CNY',
        raw: 15000,
        peer: peer,
        note: '原备注',
      );
      final plan = b.arrange(claim, peer, start: 1, periods: 3);
      final first = b.settle(claim, peer, 5000, due: b.nextDue(plan)!).first;
      final prior = b.position();
      await _mount(t, b);
      await _claimDetails(t, claim);
      await hit(t, find.text('编辑'));
      expect(find.text('编辑待收'), findsOneWidget);
      await setField(t, 'debt-name', '日常卡');
      await hit(t, by('debt-save'));
      expect(find.text('请填写不重复的名称'), findsOneWidget);
      expect(claim.name, '借出');
      await setField(t, 'debt-name', '同事周转');
      await setField(t, 'debt-note', '按月归还');
      await hit(t, by('debt-save'));
      expect(find.text('同事周转'), findsWidgets);
      expect((claim.name, claim.note), ('同事周转', '按月归还'));
      expect(b.records[first.id], same(first));
      expect(b.plans[plan.id]!.title, '收回 · 同事周转');
      expect(b.nextDue(b.plans[plan.id]!)!.day, plan.occurrenceDay(1));
      expect(b.linked[first.occurrence], first.id);
      expect((b.position().net, b.outstanding(claim)), (prior.net, 10000));
      expect((b.accounts.length, b.records.length, b.plans.length), (3, 2, 1));
      final next = Library.preview(Library.export(b));
      expect(next.card(claim.id)!.name, claim.name);
      expect(next.card(claim.id)!.note, claim.note);
      expect(next.records[first.id]!.title, first.title);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F28 F29 F30 natural budgets, nested categories and a Sunday week remain independent of payday',
    (t) async {
      final b = _book();
      b.categories.add(Category('meal', '工作餐', Kind.food, parent: 'food'));
      void meal(int day, int n) => b.add(
        Entry(
          day,
          '12:00',
          '午餐',
          n,
          Kind.food,
          categoryId: 'meal',
          account: 'primary',
        ),
      );
      meal(-10, 2000); // Dec 24, before the new statement
      meal(-8, 3000);
      meal(-2, 9000); // Saturday, Jan 1
      meal(0, 2450);
      b.add(
        const Entry(
          -1,
          '10:00',
          '茶',
          1000,
          Kind.coffee,
          categoryId: 'coffee',
          account: 'primary',
        ),
      );
      b.add(
        const Entry(
          -8,
          '10:00',
          '工资',
          60000,
          Kind.pay,
          flow: Flow.income,
          account: 'primary',
        ),
      );
      b.add(
        const Entry(
          1,
          '08:00',
          '房租',
          20000,
          Kind.home,
          flow: Flow.planned,
          account: 'primary',
        ),
      );
      b.postEntry(
        const Entry(
          0,
          '14:00',
          '日常转账',
          1000,
          Kind.train,
          flow: Flow.transfer,
          account: 'primary',
          to: 'backup',
        ),
        fee: 50,
      );
      await _mount(t, b);
      await hit(t, by('dock-search'));
      await hit(t, find.text('全部设置'));
      await hit(t, by('book-settings'));
      await hit(t, by('monthly-budget'));
      await _amount(t, '300');
      await hit(t, by('weekly-budget'));
      await _amount(t, '70');
      await hit(t, find.text('每周起始日'));
      await hit(t, find.text('周日'));
      await hit(t, find.text('月报起始日'));
      await hit(t, by('month-origin-25'));
      await hit(t, find.text('分类预算'));
      await hit(t, by('classic-cap-food'));
      await _amount(t, '100');
      await hit(t, by('classic-cap-coffee'));
      await _amount(t, '220');
      expect(find.text('分类加起来 ¥320'), findsOneWidget);
      expect(find.text('超出 ¥20'), findsOneWidget);
      expect(find.text('花了 ¥114.50'), findsOneWidget);
      expect(find.text('超出 ¥14.50'), findsOneWidget);
      expect(b.unallocated, -2000);
      await hit(t, by('classic-cap-coffee'));
      await _amount(t, '0');
      expect(find.text('还有 ¥200 没分'), findsOneWidget);
      expect(b.caps, {'food': 10000});
      for (int n = 0; n < 4; n++) {
        await pop(t);
      }
      expect(
        (b.budget, b.weekBudget, b.weekStart, b.statementDay),
        (30000, 7000, 7, 25),
      );
      expect((b.monthRemaining, b.dailyRoom), (17500, 603));
      final monthly = ClassicStatement(
        b,
        SpendingIndex(b.all),
        b.rangeFor(Period.month),
      );
      expect(monthly.label, '2027年12月25日 – 2028年1月24日');
      expect((monthly.paid, monthly.received), (15500, 60000));
      expect(
        (monthly.budget.span, monthly.budget.spent),
        (Period.month.at(0), 12500),
      );
      expect(monthly.capSpending['food'], 11450);
      expect(b.budgetStatus(categoryId: 'food').left, -1450);
      final weekly = b.budgetStatus(weekly: true);
      expect(
        (weekly.span, weekly.spent, weekly.left, weekly.perDay),
        (DaySpan(-1, 5), 3500, 3500, 583),
      );
      await tap(t, 3);
      expect(find.text(monthly.label), findsOneWidget);
      expect(find.text('剩余 ¥175.00'), findsWidgets);
      await hit(t, by('classic-report-0'));
      expect(find.text('本周支出'), findsOneWidget);
      expect(find.text('剩余 ¥35.00'), findsOneWidget);
      expect(find.text('每天可用 ¥5.83'), findsOneWidget);
      final reopened = Library.preview(Library.export(b));
      expect(
        (
          reopened.statementDay,
          reopened.weekStart,
          reopened.budgetStatus(weekly: true).spent,
        ),
        (25, 7, 3500),
      );
      expect(reopened.caps, b.caps);
      expect(reopened.monthRemaining, 17500);
      expect(t.takeException(), isNull);
    },
  );

  test('F37 F39 F40 F41 leap February, a held instalment and a partial advance reconcile on each cold start', () async {
    final directory = await isolated();
    var now = DateTime(2028, 1, 30, 20);
    Future<Library> open() => personal(directory, clock: () => now);
    var lib = await open();
    var b = lib.book;
    final bank = Account('bank', '储蓄卡', 100000);
    b.accounts.add(bank);
    final debt = b.openObligation(
      name: '设备分期',
      type: AccountType.installment,
      raw: 10001,
      unit: 'CNY',
    );
    final loan = b.arrange(
      debt,
      bank,
      start: 1,
      periods: 4,
      time: '09:00',
      auto: true,
    );
    void monthly(String title, int raw, Flow flow) {
      b.add(
        Entry(
          dayOffset(DateTime(2028, 2, 29)),
          '09:00',
          title,
          raw,
          flow == Flow.income ? Kind.pay : Kind.home,
          account: bank.id,
          flow: Flow.planned,
          plannedFlow: flow,
          repeat: Repeat.monthly,
          limit: 3,
          auto: true,
        ),
      );
    }

    monthly('水费', 300, Flow.expense);
    monthly('稿费', 4000, Flow.income);
    b.options.addAll({'postDue': true, 'autoFrom': stamp(today)});
    Future<void> advance(DateTime clock) async {
      expect(await lib.save(), isTrue);
      now = clock;
      lib = await open();
      b = lib.book;
      expect(today, DateTime(now.year, now.month, now.day));
      expect(b.options['postDue'], isTrue);
    }

    int post() =>
        b.postDue(start: parseDate(b.options['autoFrom'])!, clock: now);
    Entry next() => b.nextDue(b.plans[loan.id]!)!;
    Account borrower() => b.card(debt.id)!;
    Account peer() => b.card(bank.id)!;
    final first = next();
    final booked = b.settle(debt, bank, 2500, due: first, fee: 45).first;
    expect(
      (stamp(dateAt(booked.day)), booked.occurrence),
      ('2028-01-30', '${loan.id}@2028-01-31'),
    );
    expect(b.confirm(first), isNull);
    expect((b.outstanding(debt), b.position().net), (7501, 89954));
    await advance(DateTime(2028, 2, 29, 8, 59));
    expect(post(), 0);
    expect((stamp(dateAt(next().day)), next().raw), ('2028-02-29', 2500));
    final feb = next();
    final febKey = feb.occurrenceKey;
    now = DateTime(2028, 2, 29, 9);
    expect(post(), 3);
    expect((post(), b.confirm(feb)), (0, null));
    expect(b.linked.length, 4);
    final paid = b.records[b.linked[febKey]]!;
    b.reversePayment(paid);
    expect(b.autoHolds, {febKey});
    expect(post(), 0);
    final partial = b
        .settle(borrower(), peer(), 700, due: next(), fee: 15)
        .first;
    expect(partial.occurrence, isEmpty);
    expect(
      b.occurrences(b.plans[loan.id]!, firstDay, lastDay).map((e) => e.raw),
      [2500, 2500, 1801],
    );
    expect(
      (b.outstanding(borrower()), b.month(today).sum(Flow.expense)),
      (6801, 315),
    );
    await advance(DateTime(2028, 3, 31, 9));
    expect(b.autoHolds, {febKey});
    expect(post(), 3);
    expect(post(), 0);
    expect(next().occurrenceKey, febKey);
    expect(b.outstanding(borrower()), 4301);
    final late = b.settle(borrower(), peer(), 2500, due: next(), fee: 12).first;
    expect((late.occurrence, stamp(dateAt(late.day))), (febKey, '2028-03-31'));
    expect(b.autoHolds, isEmpty);
    expect((next().raw, stamp(dateAt(next().day))), (1801, '2028-04-30'));
    expect(b.month(today).sum(Flow.expense), 312);
    expect(b.forecast(peer(), next().day).finalBalance, 101027);
    await advance(DateTime(2028, 4, 30, 9));
    expect(post(), 3);
    await advance(DateTime(2028, 5, 31, 9));
    expect(post(), 0);
    expect(b.linked.length, 10);
    expect(b.linked.values.toSet().length, 10);
    expect(b.outstanding(borrower()), 0);
    expect(b.principalActivity(borrower()).paid, 10001);
    expect((b.all.sum(Flow.expense), b.all.sum(Flow.income)), (972, 12000));
    expect((b.balance(bank.id), b.position().net), (101027, 101027));
    expect(b.all.pending, isEmpty);
    expect(b.records.values.where((e) => e.settlementId == debt.id).length, 5);
  });

  testWidgets(
    'F37 F40 correcting principal never reports a repayment, an actual instalment reverses its fee and holds that date',
    (t) async {
      final b = _book();
      final card = b.card('primary')!;
      final loan = b.openObligation(
        name: '电脑分期',
        type: AccountType.installment,
        raw: 12000,
        unit: 'CNY',
      );
      final p = b.arrange(
        loan,
        card,
        start: 0,
        periods: 2,
        auto: true,
        time: '08:30',
      );
      final due = b.nextDue(p)!;
      final key = due.occurrenceKey;
      await _mount(t, b);
      await hit(t, by('dock-search'));
      await hit(t, find.text('欠款'));
      await hit(t, by('loan-row-${loan.id}'));
      await hit(t, find.text('调欠款'));
      await _amount(t, '90');
      expect(b.principalActivity(loan), (
        total: 12000,
        paid: 0,
        writtenOff: 0,
        adjusted: -3000,
      ));
      expect(find.text('已还0% · 共 ¥120'), findsOneWidget);
      expect(find.text('本金调整'), findsOneWidget);
      expect(b.balance(card.id), 50000);
      await hit(t, find.text('撤销'));
      expect(b.outstanding(loan), 12000);
      expect(b.records, isEmpty);
      await hit(t, by('repay'));
      await hit(t, by('payment-options'));
      await hit(t, find.text('利息与费用'));
      await _amount(t, '1.25');
      await hit(t, find.text('完成'));
      await hit(t, by('key-完成'));
      final posted = b.records[b.linked[key]]!;
      expect(b.feeOf(posted)!.raw, 125);
      expect(b.principalActivity(loan), (
        total: 12000,
        paid: 6000,
        writtenOff: 0,
        adjusted: 0,
      ));
      expect(
        (b.balance(card.id), b.position().net, b.monthRemaining),
        (43875, 47875, -125),
      );
      expect(b.confirm(due), isNull);
      await hit(t, by('loan-payment-${posted.id}'));
      await hit(t, find.text('撤回这笔'));
      await hit(t, find.text('撤回这笔'));
      expect(
        (b.balance(card.id), b.position().net, b.outstanding(loan)),
        (50000, 48000, 12000),
      );
      expect(b.records, isEmpty);
      expect(b.autoHolds, {key});
      final restored = Library.preview(Library.export(b));
      expect(restored.postDue(start: 0, clock: DateTime(2028, 1, 3, 11)), 0);
      expect(
        restored.confirm(restored.nextDue(restored.plans[p.id]!)!),
        isNotNull,
      );
      expect(restored.confirm(due), isNull);
      expect(restored.autoHolds, isEmpty);
      expect(restored.all.posted, isEmpty);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F38 legacy write-off stays private and cancellation never creates a collection',
    (t) async {
      final initial = _book();
      final claim = initial.openObligation(
        name: '旧借出',
        type: AccountType.loan,
        raw: 4389,
        unit: 'CNY',
      );
      initial.correct(claim.id, 0, reason: '应收核销');
      final b = Library.preview(Library.export(initial));
      final c = b.card(claim.id)!;
      final correction = b.records.values.single;
      expect(() => b.writeOffClaim(c), throwsFormatException);
      expect(
        () => b.reverseWriteOff(b.card('primary')!, correction),
        throwsFormatException,
      );
      expect(b.principalActivity(c).writtenOff, 4389);
      await _mount(t, b, hidden: true);
      await _claimDetails(t, c);
      expect(find.text('已核销'), findsWidgets);
      expect(find.textContaining('43.89', findRichText: true), findsNothing);
      expect(find.textContaining('100%'), findsNothing);
      await showAndTap(t, '撤销核销');
      expect(find.textContaining('43.89', findRichText: true), findsNothing);
      await hit(t, find.text('取消'));
      expect((b.position().net, b.records.length), (60000, 1));
      await showAndTap(t, '撤销核销');
      await hit(t, find.text('撤销核销'));
      expect((b.position().net, b.balance(c.id)), (64389, 4389));
      expect(b.records, isEmpty);
      expect(() => b.reverseWriteOff(c, correction), throwsFormatException);
      expect(b.position().net, 64389);
      expect(t.takeException(), isNull);
    },
  );
}
