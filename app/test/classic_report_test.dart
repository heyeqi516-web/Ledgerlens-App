import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/main.dart'
    show ClassicStatement, ClassicInsights, InsightKind, Amount, Overview;
import 'package:ledger/book.dart';
import 'package:ledger/period.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'book_test.dart' show basic, item;
import 'overview_test.dart' show boot;

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));

  ClassicStatement statement(
    LedgerBook book,
    Period p, {
    Flow flow = Flow.expense,
  }) => ClassicStatement(
    book,
    SpendingIndex(book.all),
    book.rangeFor(p),
    flow: flow,
  );

  test('the 29th compares only 29 days, transfers never inflate spending', () {
    final b = basic();
    b.add(item(10000, day: dayOffset(DateTime(2026, 11, 29))));
    b.add(item(7000, day: dayOffset(DateTime(2026, 11, 30))));
    b.add(item(30000, day: -18));
    b.add(item(70000, flow: Flow.income));
    b.transfer('a', 'b', 5000);
    final r = statement(b, Period.month);
    expect(r.label, '12月');
    expect(r.headline, '12月支出');
    expect((r.prior, r.covered, r.daily), (10000, 29, 1034));
    expect(
      (r.paid, r.received, r.net, r.transfers.length),
      (30000, 70000, 40000, 1),
    );
    expect(r.bins.length, 6);
    expect(r.bins.map((e) => e.label), ['7月', '8月', '9月', '10月', '11月', '12月']);
    expect(r.bins[4].paid, 17000);
    final earnings = statement(b, Period.month, flow: Flow.income);
    expect(earnings.total, 70000);
    expect(earnings.rows.length, 1);
    expect(earnings.headline, '12月收入');
  });

  test('new book average, anchored week at New Year and annual bins', () {
    final b = basic();
    b.add(item(1250));
    b.add(item(10000, flow: Flow.income));
    final r = statement(b, Period.week);
    expect(r.label, '2026年12月28日 – 2027年1月3日');
    expect(r.bins.map((v) => v.label), ['一', '今天', '三', '四', '五', '六', '日']);
    expect(r.previous?.length, 2);
    expect(r.comparisonName, '上周同期');
    final previous = ClassicStatement(
      b,
      SpendingIndex(b.all),
      b.rangeFor(Period.week, shift: -1),
      flow: Flow.expense,
    );
    expect(previous.label, '12月21日 – 27日');
    expect(previous.comparisonName, '上周');
    expect(previous.previous?.length, 7);
    expect(r.shifted(1), const DaySpan(6, 12));
    expect(r.daily, 1250);
    expect(statement(b, Period.month).daily, 1250);
    final year = statement(b, Period.year);
    expect(year.daily, 1250);
    expect(year.bins.length, 12);
    expect(year.bins.last.paid, 1250);
    b.weekStart = 7;
    expect(statement(b, Period.week).bins.first.label, '日');
  });

  test('statement cutoff is independent of natural budgets and preserves custom ranges', () {
    final b = basic()..statementDay = 18;
    b.add(item(3500, day: dayOffset(DateTime(2026, 12, 16))));
    b.add(item(1300, day: dayOffset(DateTime(2026, 12, 18))));
    b.add(item(1200));
    final r = statement(b, Period.month);
    expect(r.period, Period.month);
    expect(r.paid, 2500);
    expect(r.budget.spent, 6000);
    expect(r.bins.last.paid, 2500);
    expect(r.bins[4].paid, 3500);
    expect(r.covered, 12);
    const short = DaySpan(-3, 0);
    final only = ClassicStatement(b, SpendingIndex(b.all), short);
    expect(only.period, isNull);
    expect(only.paid, 1200);
    expect(only.shifted(-1), const DaySpan(-7, -4));
  });

  test('a December payday stays selected in January and compares equal elapsed days', () {
    setBookDay(DateTime(2027, 1, 5));
    final b = basic()..statementDay = 25;
    int day(int mo, int d) => dayOffset(DateTime(2026, mo, d));
    b.add(item(2500, day: day(11, 25)));
    b.add(item(4500, day: day(12, 7)));
    b.add(item(900, day: day(12, 24)));
    b.add(item(1100, day: day(12, 25)));
    b.add(item(1700, day: day(13, 3)));
    final r = statement(b, Period.month);
    expect(r.label, '2026年12月25日 – 2027年1月24日');
    expect(r.paid, 2800);
    expect(r.prior, 2500);
    expect(r.previous, DaySpan(day(11, 25), day(12, 6)));
    expect(r.shifted(1), DaySpan(day(13, 25), day(14, 24)));
    expect(r.budget.spent, 1700);
    expect(r.bins.last.paid, 2800);
  });

  test('custom day intervals feed the same fixed-cost and forecast totals', () {
    final b = basic();
    final p = b.add(
      const Entry(
        1,
        '08:30',
        '每九天',
        990,
        Kind.cloud,
        account: 'a',
        flow: Flow.planned,
        repeat: Repeat.daily,
        everyDays: 9,
      ),
    );
    final r = statement(b, Period.month);
    final count = b
        .occurrences(
          p,
          dayOffset(DateTime(2027)),
          dayOffset(DateTime(2027, 12, 31)),
        )
        .length;
    expect(r.bins.last.due, 990);
    expect(r.annual, count * 990);
    expect(r.fixed.single.due.cycleLabel, '每 9 天');
    expect(
      r.annual,
      b.scheduledExpense(
        dayOffset(DateTime(2027)),
        dayOffset(DateTime(2027, 12, 31)),
      ),
    );
  });

  test('forecasts stay distinct from posted rows before and after confirming a bill', () {
    final b = basic();
    final plan = b.add(
      const Entry(
        1,
        '10:00',
        '套餐',
        3200,
        Kind.cloud,
        account: 'a',
        flow: Flow.planned,
        repeat: Repeat.monthly,
      ),
    );
    b.add(
      const Entry(
        2,
        '11:00',
        '计划',
        700,
        Kind.home,
        account: 'a',
        flow: Flow.planned,
      ),
    );
    b.add(
      const Entry(
        2,
        '11:00',
        '已停',
        500,
        Kind.home,
        account: 'a',
        flow: Flow.planned,
        paused: true,
      ),
    );
    final r = statement(b, Period.month);
    expect((r.paid, r.bins.last.due), (0, 3900));
    expect((r.fixed.length, r.monthly, r.annual), (1, 3200, 38400));
    b.confirm(plan);
    final next = statement(b, Period.month);
    expect((next.paid, next.bins.last.due), (3200, 700));
    expect(next.fixed.single.due.day, dayOffset(DateTime(2027, 1, 30)));
  });

  test('limited calendar bounds do not wrap outside supported years', () {
    final b = basic();
    final first = ClassicStatement(
      b,
      SpendingIndex(b.all),
      Period.month.at(firstDay),
    );
    expect(first.shifted(-1), isNull);
    expect(first.bins.length, 1);
    final last = ClassicStatement(
      b,
      SpendingIndex(b.all),
      Period.year.at(lastDay),
    );
    expect(last.shifted(1), isNull);
    expect(last.bins.length, 12);
  });

  test('six-month example agrees with twelve full upcoming billing months', () {
    final b = LedgerBook.showcase();
    final r = statement(b, Period.month);
    expect(
      (r.paid, r.received, r.net, r.daily),
      (1308926, 2371730, 1062804, 45135),
    );
    expect(r.prior, 1321305);
    // Individually rounded headlines and a once-rounded difference can
    // legitimately differ by one fen.
    expect(r.prior - r.total, 12379);
    expect(r.difference.value, -12378);
    expect(
      (r.categories.length, r.shops.length, r.transfers.length),
      (11, 42, 4),
    );
    expect(r.fixed, hasLength(18));
    expect((r.monthly, r.annual), (190587, 2287049));
    expect(
      r.annual,
      b.scheduledExpense(
        dayOffset(DateTime(2027)),
        dayOffset(DateTime(2027, 12, 31)),
      ),
    );
  });

  ClassicInsights insights(LedgerBook book) =>
      ClassicInsights(book, SpendingIndex(book.all));

  test('receipt teaser and report share all applicable current statements', () {
    final b = LedgerBook.showcase();
    final advice = insights(b);
    expect(insights(b), same(advice));
    expect(advice.items.length, 12);
    expect(advice.items.map((i) => i.kind).toSet(), InsightKind.values.toSet());
    expect(advice.items.map((i) => i.id).toSet(), hasLength(12));
    expect(advice.items.map((i) => i.rows.isEmpty).any((e) => e), isFalse);
    expect(advice.items.first.title, '本月已超预算 ¥1,089.26');
    expect(advice.find('change')!.title, '购物比上月同期多 ¥1,604.40');
    expect(advice.find('drinks')!.rows, hasLength(12));
    expect(advice.find('drinks')!.note, contains('¥18.18'));
    expect(advice.find('delivery')!.rows, hasLength(19));
    expect(advice.find('delivery')!.note, contains('¥35.41'));
    expect(advice.find('recurring')!.rows, hasLength(18));
    expect(
      advice.find('recurring')!.title,
      contains(b.showTotal(advice.current.monthly)),
    );
    int yearly(int monthly) => b.convert(monthly * 12, 'USD')!;
    expect(advice.find('assistants')!.yearlySaving, yearly(12499 + 1999));
    expect(advice.find('music')!.yearlySaving, yearly(1199));
    expect(advice.find('storefront')!.note, contains('若官网便宜 20%'));
    expect(
      advice.find('storefront')!.yearlySaving,
      (2 * yearly(1999) / 5).round(),
    );
    final annual = advice.items.singleWhere(
      (i) => i.kind == InsightKind.annual,
    );
    expect(annual.note, contains(r'$120.00'));
    expect(annual.note, contains('假设年付按 10 个月'));
    expect(annual.yearlySaving, b.convert(2000, 'USD'));
    final renewal = advice.items.singleWhere(
      (i) => i.kind == InsightKind.renewal,
    );
    expect(renewal.title, contains('14 天后续费'));
    expect(renewal.rows.single.day, 14);
    expect(advice.find('shortage-Plasma 卡')!.note, contains(r'$122.82'));
    expect(advice.find('shortage-土耳其区')!.note, contains('₺4.40'));
    expect(advice.items.where((i) => i.yearlySaving != null), hasLength(4));

    b.rates.remove('USD');
    b.touch();
    final stale = insights(b);
    expect(stale, isNot(same(advice)));
    expect(stale.items.where((i) => i.yearlySaving != null), isEmpty);
    expect(stale.find('recurring')!.note, contains('缺少汇率'));
    expect(stale.find('shortage-Plasma 卡')!.note, contains(r'$122.82'));
    expect(insights(basic()).items, isEmpty);
  });

  test('changing payday does not move natural budget or reuse stale tips', () {
    final b = basic()..statementDay = 25;
    b.add(item(13000, day: -9));
    final early = insights(b);
    expect(early.current.paid, 0);
    expect(early.find('budget')!.rows.single.fen, 13000);
    expect(early.budgetStatement.paid, 13000);
    for (final day in [-12, -10, -1, 0]) {
      b.add(Entry(day, '13:45', '咖啡', 1200, Kind.coffee, account: 'a'));
    }
    final fromPayday = insights(b);
    expect(fromPayday.current.paid, 2400);
    expect(fromPayday.find('drinks')!.rows.length, 2);
    expect(fromPayday.budgetStatement.paid, 17800);
    b.statementDay = 1;
    final full = insights(b);
    expect(full, isNot(same(fromPayday)));
    expect(full.find('drinks')!.rows.length, 4);
    expect(full.budgetStatement, same(full.current));
    b.budget = 0;
    expect(insights(b).find('budget'), isNull);
    setBookDay(DateTime(2027, 1, 1));
    expect(insights(b), isNot(same(full)));
  });

  test(
    'only overlapping eligible services enter savings, with no made-up prices',
    () {
      final b = basic(100000);
      Entry plan(
        String name,
        int price, {
        bool paused = false,
        int limit = 0,
      }) => b.add(
        Entry(
          4,
          '08:00',
          name,
          price,
          Kind.cloud,
          account: 'a',
          flow: Flow.planned,
          repeat: Repeat.monthly,
          paused: paused,
          limit: limit,
        ),
      );
      final a = plan('ChatGPT Plus', 1680);
      plan('Claude', 5680, paused: true);
      plan('Copilot Pro', 2145, limit: 2);
      plan('视频会员', 930);
      final base = insights(b);
      expect(base.find('assistants'), isNull);
      expect(base.find('music'), isNull);
      expect(base.find('storefront'), isNull);
      expect(base.items.where((i) => i.kind == InsightKind.annual), isEmpty);
      plan('Google AI Pro', 2080);
      final pair = insights(b);
      expect(pair.find('assistants')!.yearlySaving, 2080 * 12);
      expect(pair.find('assistants')!.rows.first.id, a.id);
      b.remove(a);
      expect(insights(b).find('assistants'), isNull);
    },
  );

  test('annual reminders include final upcoming debit and ignore settled or paused entries', () {
    final b = basic();
    final finalDebit = b.add(
      const Entry(
        1,
        '09:30',
        '最后一期',
        4900,
        Kind.cloud,
        account: 'a',
        flow: Flow.planned,
        repeat: Repeat.yearly,
        limit: 1,
      ),
    );
    b.add(
      const Entry(
        3,
        '09:30',
        '已停用',
        800,
        Kind.cloud,
        account: 'a',
        flow: Flow.planned,
        repeat: Repeat.yearly,
        paused: true,
      ),
    );
    b.add(
      const Entry(
        31,
        '09:30',
        '下个月再看',
        800,
        Kind.cloud,
        account: 'a',
        flow: Flow.planned,
        repeat: Repeat.yearly,
      ),
    );
    final due = insights(b).items
        .singleWhere((i) => i.kind == InsightKind.renewal);
    expect(due.title, '最后一期 明天续费');
    b.confirm(finalDebit);
    expect(
      insights(b).items.where((i) => i.kind == InsightKind.renewal),
      isEmpty,
    );
  });

  test('successive music memberships never count as duplicate charges', () {
    final b = basic();
    b.add(
      const Entry(
        4,
        '09:30',
        'Spotify Premium',
        500,
        Kind.music,
        account: 'a',
        flow: Flow.planned,
        repeat: Repeat.monthly,
        limit: 2,
      ),
    );
    b.add(
      const Entry(
        100,
        '09:30',
        'Apple Music',
        1000,
        Kind.music,
        account: 'a',
        flow: Flow.planned,
        repeat: Repeat.monthly,
      ),
    );
    expect(insights(b).find('music'), isNull);
  });

  Finder key(String id) => find.byKey(Key(id));
  Future<void> hit(WidgetTester t, String id) async {
    final finder = key(id);
    if (finder.evaluate().isEmpty) {
      await t.scrollUntilVisible(
        finder,
        270,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 18,
      );
      await t.pumpAndSettle();
    }
    if (finder.hitTestable().evaluate().isEmpty) {
      await t.ensureVisible(finder);
      await t.pumpAndSettle();
    }
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester t, {
    Size size = const Size(360, 740),
    bool night = false,
    double scale = 1,
  }) async {
    await boot(t, size: size, scale: scale, night: night, classic: true);
    await hit(t, 'tab-3');
    expect(key('classic-summary'), findsOneWidget);
    expect(find.text('12月支出'), findsOneWidget);
  }

  testWidgets(
    'F24 period total glides, can be interrupted, and never reappears through a privacy change',
    (t) async {
      await open(t);
      final dynamic owner = t.state(find.byType(Overview));
      Amount total() => t.widget(
        find.descendant(
          of: key('classic-total'),
          matching: find.byType(Amount),
        ),
      );
      expect(total().fen, 1308926);
      await t.tap(key('classic-report-0'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 145));
      final progress = total().fen;
      expect(progress, greaterThan(46922));
      expect(progress, lessThan(1308926));
      expect(find.text('本周支出'), findsOneWidget);
      await t.tap(key('classic-report-2'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 87));
      expect(total().fen, greaterThan(progress));
      owner.change(() => owner.hidden = true);
      await t.pump();
      expect(total().hidden, isTrue);
      expect(total().fen, 0);
      await t.pumpAndSettle();
      owner.change(() {
        owner.hidden = false;
        owner.reduced = true;
      });
      await t.pump();
      expect(total().fen, 8058587);
      await t.tap(key('classic-report-0'));
      await t.pump();
      expect(total().fen, 46922);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'week, year, month and the date sheet share the same report range',
    (t) async {
      await open(t);
      expect(find.text('近 6 个月'), findsOneWidget);
      await hit(t, 'classic-report-0');
      expect(find.text('每天收支'), findsOneWidget);
      expect(find.text('本周支出'), findsOneWidget);
      await hit(t, 'classic-period');
      expect(find.text('2026年12月'), findsOneWidget);
      await hit(t, 'classic-slot--8');
      expect(find.text('上周支出'), findsOneWidget);
      await hit(t, 'classic-next');
      expect(find.text('本周支出'), findsOneWidget);
      await hit(t, 'classic-report-2');
      expect(find.text('每月收支'), findsOneWidget);
      await hit(t, 'classic-period');
      expect(find.text('选择年份'), findsOneWidget);
      await hit(t, 'classic-slot-${dayOffset(DateTime(2026))}');
      await hit(t, 'classic-report-1');
      await hit(t, 'classic-period');
      expect(find.text('月报起始日'), findsOneWidget);
      await hit(t, 'classic-slot-${dayOffset(DateTime(2026, 11))}');
      expect(find.text('11月支出'), findsOneWidget);
      await hit(t, 'classic-next');
      expect(find.text('12月支出'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'income, category ranking and merchant rows drill into item sheets',
    (t) async {
      await open(t);
      await hit(t, 'classic-counter-flow');
      expect(find.text('12月 · 收入来源'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.drag(key('classic-summary'), const Offset(0, -430));
      await t.pumpAndSettle();
      await hit(t, 'classic-all-groups');
      expect(find.text('12月 · 全部分类'), findsOneWidget);
      await hit(t, 'classic-rank-0');
      expect(find.byType(BottomSheet), findsNWidgets(2));
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await hit(t, 'classic-kind-1');
      expect(find.text('未选商户的支出按名称汇总'), findsNothing);
      expect(find.byKey(const Key('classic-merchant-0')), findsOneWidget);
      await hit(t, 'classic-merchant-0');
      expect(find.byType(BottomSheet), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await hit(t, 'classic-all-groups');
      expect(find.text('12月 · 全部商户'), findsOneWidget);
      expect(find.text('未选商户的支出按名称汇总'), findsOneWidget);
      await hit(t, 'classic-rank-0');
      expect(find.byType(BottomSheet), findsNWidgets(2));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'changing payday preserves the chosen historical reporting month',
    (t) async {
      await open(t);
      await hit(t, 'classic-prev');
      expect(find.text('11月支出'), findsOneWidget);
      await hit(t, 'classic-period');
      await hit(t, 'classic-statement-start');
      final payday = find.byKey(const Key('month-origin-15'));
      await t.ensureVisible(payday);
      await t.pumpAndSettle();
      await t.tap(payday);
      await t.pumpAndSettle();
      expect(find.text('11月15日 – 12月14日'), findsOneWidget);
      await hit(t, 'classic-next');
      expect(find.text('2026年12月15日 – 2027年1月14日'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('small dark screen can set budgets and navigate long content', (
    t,
  ) async {
    await open(t, size: const Size(320, 674), night: true, scale: 1.58);
    await hit(t, 'classic-cap-list');
    expect(find.text('分类预算'), findsWidgets);
    await hit(t, 'classic-cap-food');
    expect(find.textContaining('预算'), findsWidgets);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    for (int i = 0; i < 10; i++) {
      await t.drag(
        find.byKey(const PageStorageKey('classic-report')),
        const Offset(0, -290),
      );
      await t.pumpAndSettle();
    }
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'home opens advice directly on the current month while retaining yearly report',
    (t) async {
      await open(t);
      await hit(t, 'classic-report-2');
      await hit(t, 'tab-0');
      await hit(t, 'drawer-grip');
      expect(find.text('查看建议'), findsOneWidget);
      await hit(t, 'home-insights');
      final heading = key('classic-insights');
      expect(heading, findsOneWidget);
      expect(key('classic-idea-drinks'), findsNothing);
      await hit(t, 'more-insights');
      expect(find.text('本月已超预算 ¥1,089.26'), findsOneWidget);
      Future<void> back() async {
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
      }

      await hit(t, 'classic-over');
      expect(find.text('12月 · 全部分类'), findsOneWidget);
      await hit(t, 'classic-rank-0');
      expect(find.byType(BottomSheet), findsNWidgets(2));
      await back();
      await back();
      await hit(t, 'classic-change');
      expect(find.text('购物 · 同期对比'), findsOneWidget);
      await back();
      await hit(t, 'classic-idea-drinks');
      expect(find.text('咖啡奶茶 · 12月'), findsOneWidget);
      expect(find.text('12 笔'), findsOneWidget);
      await back();
      await hit(t, 'classic-idea-delivery');
      expect(find.text('外卖 · 12月'), findsOneWidget);
      expect(find.text('19 笔'), findsOneWidget);
      await back();
      await hit(t, 'tab-3');
      expect(find.text('2026年支出'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'savings and shortage advice reach the matching bills and projection',
    (t) async {
      await boot(
        t,
        classic: true,
        size: const Size(320, 674),
        night: true,
        scale: 1.5,
      );
      final dynamic owner = t.state(find.byType(Overview));
      owner.change(() => owner.prefs['film'] = true);
      await t.pumpAndSettle();
      await hit(t, 'drawer-grip');
      await hit(t, 'home-insights');
      await hit(t, 'more-insights');
      await hit(t, 'classic-idea-assistants');
      expect(find.text('Google AI Pro'), findsOneWidget);
      expect(find.text('ChatGPT Plus'), findsOneWidget);
      await t.tap(find.text('ChatGPT Plus'));
      await t.pumpAndSettle();
      expect(find.text('暂停'), findsOneWidget);
      for (int n = 0; n < 2; n++) {
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
      }
      await hit(t, 'classic-idea-storefront');
      expect(find.textContaining('若官网便宜 20%'), findsWidgets);
      expect(find.text('Claude Max 5x'), findsNothing);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      const shortage = 'classic-idea-shortage-Plasma 卡';
      await t.scrollUntilVisible(
        key(shortage),
        260,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 18,
      );
      await t.pumpAndSettle();
      expect(find.textContaining('122.82', findRichText: true), findsNothing);
      await hit(t, shortage);
      expect(find.text('首次不足'), findsOneWidget);
      expect(find.text('最大缺口'), findsOneWidget);
      expect(find.textContaining('122.82', findRichText: true), findsNothing);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      owner.change(() => owner.unveiled.add('Plasma 卡'));
      await t.pumpAndSettle();
      await hit(t, shortage);
      expect(find.text(r'$122.82'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'dismiss one tip or a category without disabling the other suggestions',
    (t) async {
      await open(t);
      await hit(t, 'tab-0');
      await hit(t, 'drawer-grip');
      await hit(t, 'home-insights');
      await hit(t, 'idea-menu-budget');
      await t.tap(find.text('本月隐藏这条'));
      await t.pumpAndSettle();
      expect(key('classic-over'), findsNothing);
      expect(key('classic-change'), findsOneWidget);
      await hit(t, 'idea-menu-change');
      await t.tap(find.text('不再提示这类'));
      await t.pumpAndSettle();
      expect(key('classic-change'), findsNothing);
      await hit(t, 'idea-menu-drinks');
      await t.tap(find.text('管理建议'));
      await t.pumpAndSettle();
      await hit(t, 'idea-type-change');
      await hit(t, 'ideas-restore');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(key('classic-over'), findsOneWidget);
      expect(key('classic-change'), findsOneWidget);
      await hit(t, 'tab-0');
      expect(key('home-insights'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('hidden totals remain private across report panels', (t) async {
    await boot(t, classic: true, size: const Size(394, 830));
    await t.tap(find.byIcon(Icons.visibility_outlined).first);
    await t.pumpAndSettle();
    expect(key('home-insights'), findsNothing);
    await hit(t, 'tab-3');
    void privateTotals() {
      expect(find.text('••••'), findsWidgets);
      expect(
        find.textContaining(RegExp(r'[¥$₺€]\s*\d|\d+%'), findRichText: true),
        findsNothing,
      );
    }

    privateTotals();
    await hit(t, 'classic-period');
    privateTotals();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await hit(t, 'classic-counter-flow');
    privateTotals();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.drag(key('classic-summary'), const Offset(0, -440));
    await t.pumpAndSettle();
    await hit(t, 'classic-all-groups');
    privateTotals();
    await hit(t, 'classic-rank-0');
    privateTotals();
    expect(t.takeException(), isNull);
  });
}
