import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/main.dart'
    show ClassicStatement, StatementTrace, Overview, Amount;
import 'package:ledger/book.dart';
import 'package:ledger/period.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;
import 'book_test.dart' show item, basic;

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));

  test('scrubbed totals, prior deltas and budget crossings share the posted ledger', () {
    final b = LedgerBook.showcase(), index = SpendingIndex(b.all);
    final r = ClassicStatement(b, index, b.rangeFor(Period.month));
    final path = StatementTrace(r, index.budgetOnly);
    expect(path.points.length, 29);
    expect(path.points.last.total, 1308926);
    expect(path.points.last.delta, -12378);
    expect(path.crossed, -4);
    expect(path.leaders.last?.delta, 160440);
    expect(path.leaders.last?.name, '购物');
    for (var i = 0; i < path.points.length; i++) {
      final p = path.points[i];
      expect(p.prior!.length, p.current.length);
      expect(p.current.end, p.bucket.end);
      final groups = b.changes(
        r.stats.rows(p.current, flow: r.flow),
        r.stats.rows(p.prior!, flow: r.flow),
        posted: true,
        includePreviousOnly: true,
      );
      expect(
        path.leaders[i]?.delta.abs() ?? 0,
        groups
            .map((g) => (g.current - g.previous).abs())
            .fold<int>(0, (a, d) => a > d ? a : d),
      );
    }
  });

  test('disappearing categories still lead when their drop is the largest', () {
    final book = basic();
    book.add(Entry(-36, '09:00', '地铁', 11500, Kind.train, account: 'a'));
    book.add(item(2000, day: -1));
    final index = SpendingIndex(book.all);
    final r = ClassicStatement(book, index, book.rangeFor(Period.month));
    final path = StatementTrace(r, index.budgetOnly);
    expect(path.leaders.last?.name, '交通');
    expect(path.leaders.last?.delta, -11500);
    expect(path.leaders.last?.now, 0);
  });

  test(
    'long selections retain every date once, and income uses its own series',
    () {
      final b = LedgerBook.showcase(), index = SpendingIndex(b.all);
      final report = ClassicStatement(
        b,
        index,
        const DaySpan(-460, -5),
        flow: Flow.income,
      );
      final samples = StatementTrace(report, index.budgetOnly).points;
      expect(samples.length, lessThanOrEqualTo(92));
      expect(samples.first.bucket.start, report.span.start);
      expect(samples.last.bucket.end, report.span.end);
      expect(samples.last.total, report.received);
      for (int i = 1; i < samples.length; i++) {
        expect(samples[i - 1].bucket.end + 1, samples[i].bucket.start);
      }
    },
  );
  Finder by(String id) => find.byKey(Key(id));
  Future<void> tap(WidgetTester t, String id) async {
    await t.tap(by(id));
    await t.pumpAndSettle();
  }

  test(
    'budget rules require matching dates, posted values and future charges',
    () {
      final b = basic()..weekBudget = 4000;
      ClassicStatement report(Period period, {Flow flow = Flow.expense}) =>
          ClassicStatement(
            b,
            SpendingIndex(b.all),
            b.rangeFor(period),
            flow: flow,
          );
      final purchase = b.postEntry(item(5000, day: -1));
      b.refund(purchase, 1200, day: 0, time: '15:00', account: 'a');
      final month = report(Period.month);
      expect((month.paid, month.budget.spent), (3800, 3800));
      expect((month.traceBudget, month.barsBudget), (12000, 12000));
      final week = report(Period.week);
      expect((week.traceBudget, week.barsBudget), (4000, null));
      final annual = report(Period.year);
      expect((annual.traceBudget, annual.barsBudget), (null, 12000));
      final income = report(Period.month, flow: Flow.income);
      expect((income.traceBudget, income.barsBudget), (null, null));
      b.statementDay = 15;
      final shifted = report(Period.month);
      expect((shifted.traceBudget, shifted.barsBudget), (null, null));
      b.statementDay = 1;
      b.add(
        const Entry(
          1,
          '11:00',
          '不计入的预扣',
          888,
          Kind.food,
          account: 'a',
          flow: Flow.planned,
          excludeBudget: true,
        ),
      );
      final future = report(Period.month);
      expect((future.traceBudget, future.barsBudget), (12000, null));
      final excluded = b.postEntry(
        item(1234, day: -2).copy(excludeBudget: true),
      );
      b.refund(excluded, 1234, day: 0, time: '18:00', account: 'a');
      final netZero = report(Period.month);
      expect(netZero.paid, netZero.budget.spent);
      expect(netZero.traceBudget, isNull);
    },
  );

  testWidgets(
    'budget lines respect scale, change mode, hidden balances and missing prices',
    (t) async {
      await boot(
        t,
        classic: true,
        night: true,
        size: const Size(320, 680),
        scale: 1.5,
      );
      final dynamic owner = t.state(find.byType(Overview));
      final b = basic()..budget = 30000;
      b.add(item(10000, day: -1));
      b.add(item(5000, day: -32));
      owner.change(() => owner.book = b);
      await t.pumpAndSettle();
      await tap(t, 'tab-3');
      final plot = by('report-trend-plot');
      CustomPainter? rule() => t.widget<CustomPaint>(plot).foregroundPainter;
      expect(rule(), isNotNull);
      expect((rule() as dynamic).aboveBase, 72);
      expect(by('report-trace-budget'), findsOneWidget);
      expect(t.getSemantics(by('report-trace')).label, contains('预算 ¥300.00'));
      await tap(t, 'classic-measure-1');
      expect(by('report-trace-budget'), findsNothing);
      expect(t.getSemantics(by('report-trace')).label, isNot(contains('预算')));
      // The independent bars remain absolute monthly totals in change mode.
      expect(rule(), isNotNull);
      await tap(t, 'classic-measure-0');
      await tap(t, 'report-info');
      expect(find.textContaining('当前月预算 ¥300.00'), findsOneWidget);
      owner.change(() => owner.hidden = true);
      await t.pumpAndSettle();
      expect(find.textContaining('¥300.00'), findsNothing);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(by('report-trace-budget'), findsNothing);
      expect(rule(), isNull);
      owner.change(() {
        owner.hidden = false;
        b.rates.remove('BTC');
        b.add(
          const Entry(
            0,
            '13:00',
            '未折合账单',
            0,
            Kind.food,
            unit: 'BTC',
            nativeAmount: 1,
            account: '',
          ),
        );
      });
      await t.pumpAndSettle();
      expect(rule(), isNull);
      expect(by('report-trace-budget'), findsNothing);
      expect(find.text('1 笔未折合'), findsWidgets);
      expect(find.textContaining('合计只含已折合记录'), findsNothing);
      await tap(t, 'report-price-info');
      expect(find.textContaining('合计只含已折合记录'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'over-budget drill-down ignores excluded charges even in the same category',
    (t) async {
      await boot(t, classic: true);
      final dynamic owner = t.state(find.byType(Overview));
      final b = LedgerBook.blank(demo: true)..budget = 1000;
      b.add(
        const Entry(
          0,
          '09:00',
          '早餐',
          1600,
          Kind.food,
          account: '',
          categoryId: 'food',
        ),
      );
      b.add(
        const Entry(
          0,
          '10:00',
          '团建午餐',
          3200,
          Kind.food,
          account: '',
          categoryId: 'food',
          excludeBudget: true,
        ),
      );
      owner.change(() => owner.book = b);
      await t.pumpAndSettle();
      await tap(t, 'tab-3');
      await t.drag(by('classic-summary'), const Offset(0, -480));
      await t.pumpAndSettle();
      await Scrollable.ensureVisible(
        t.element(by('classic-over')),
        alignment: .55,
      );
      await t.pumpAndSettle();
      await tap(t, 'classic-over');
      final sheet = find.byType(BottomSheet);
      expect(
        find.descendant(of: sheet, matching: find.text('¥16.00')),
        findsWidgets,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('¥48.00')),
        findsNothing,
      );
      await tap(t, 'classic-rank-0');
      expect(
        find.descendant(of: sheet.last, matching: find.text('1 笔')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet.last, matching: find.text('团建午餐')),
        findsNothing,
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('a common year-end date is only shown after selecting a point', (
    t,
  ) async {
    setBookDay(DateTime(2026, 12, 31));
    await boot(t, classic: true);
    await tap(t, 'tab-3');
    final dynamic owner = t.state(find.byType(Overview));
    final LedgerBook b = owner.book;
    for (final (tab, period, count) in [
      (1, Period.month, 6),
      (0, Period.week, 7),
      (2, Period.year, 12),
    ]) {
      await tap(t, 'classic-report-$tab');
      final index = SpendingIndex(b.all);
      final r = ClassicStatement(b, index, b.rangeFor(period));
      final end = StatementTrace(r, index.budgetOnly).points.last;
      expect(end.bucket.end, 0);
      expect(by('report-date-detail'), findsNothing);
      expect(by('report-trace-end'), findsNothing);
      expect(by('report-expand-trend'), findsNothing);
      expect(
        find.descendant(of: by('classic-period'), matching: find.text(r.label)),
        findsOneWidget,
      );
      final bars = t.widget<RepaintBoundary>(by('report-trend-bars'));
      expect((bars.child! as Row).children, hasLength(count));
      final rect = t.getRect(by('report-trace'));
      await t.tapAt(rect.centerRight - const Offset(20, 0));
      await t.pumpAndSettle();
      expect(
        find.descendant(
          of: by('report-date-detail'),
          matching: find.textContaining(end.bucket.label),
        ),
        findsOneWidget,
      );
      if (period == Period.year) {
        await tap(t, 'report-trace-end');
        expect(by('report-date-detail'), findsNothing);
        expect(by('report-trace-end'), findsNothing);
      }
    }
    expect(t.takeException(), isNull);
  });

  testWidgets('dragging a date updates the delta and opens only that day', (
    t,
  ) async {
    await boot(t, classic: true);
    await tap(t, 'tab-3');
    await tap(t, 'classic-measure-1');
    final dynamic owner = t.state(find.byType(Overview));
    final LedgerBook b = owner.book;
    final index = SpendingIndex(b.all);
    final r = ClassicStatement(b, index, b.rangeFor(Period.month));
    final path = StatementTrace(r, index.budgetOnly);
    final rect = t.getRect(by('report-trace'));
    final target =
        rect.centerLeft + Offset(20 + (rect.width - 40) * 19 / 28, 0);
    final g = await t.startGesture(rect.centerRight - const Offset(26, 0));
    await g.moveTo(target);
    await t.pump();
    await g.moveTo(target + const Offset(.5, 0));
    await g.up();
    await t.pumpAndSettle();
    final total = t.widget<Amount>(
      find.descendant(of: by('classic-total'), matching: find.byType(Amount)),
    );
    expect(total.fen, path.points[19].delta);
    expect(by('report-trace-end'), findsOneWidget);
    await tap(t, 'report-date-detail');
    final bucket = path.points[19].bucket;
    final sheet = find.byType(BottomSheet);
    expect(sheet, findsOneWidget);
    expect(
      find.descendant(of: sheet, matching: find.text(bucket.label)),
      findsWidgets,
    );
    final rows = r.stats.rows(bucket, flow: r.flow);
    expect(
      find.descendant(of: sheet, matching: find.text('${rows.length} 笔')),
      findsOneWidget,
    );
    await tap(t, 'classic-sheet-close');
    await tap(t, 'report-trace-end');
    await tap(t, 'report-largest-change');
    expect(find.text('购物'), findsWidgets);
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(
      find.descendant(
        of: sheet,
        matching: find.textContaining('差额 +¥1,604.40'),
      ),
      findsOneWidget,
    );
    await tap(t, 'classic-sheet-close');
    await tap(t, 'report-crossing-date');
    final day = path.crossed!;
    expect(
      find.descendant(of: sheet, matching: find.text(DaySpan(day, day).label)),
      findsWidgets,
    );
    await tap(t, 'classic-sheet-close');
    owner.change(() => owner.hidden = true);
    await t.pumpAndSettle();
    expect(by('report-trace'), findsNothing);
    expect(by('report-largest-change'), findsNothing);
    expect(by('report-date-detail'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'ring and two-period bars keep the selected category across the transition',
    (t) async {
      await boot(t, classic: true, night: true, size: const Size(354, 780));
      await tap(t, 'tab-3');
      await t.drag(by('classic-summary'), const Offset(0, -438));
      await t.pumpAndSettle();
      final ring = t.getRect(by('classic-donut'));
      await t.tapAt(ring.center + Offset(0, ring.width * .42));
      await t.pumpAndSettle();
      final dynamic owner = t.state(find.byType(Overview));
      expect(owner.window.selected, '餐饮');
      await t.tap(by('report-shape'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 225));
      final w = t.getSize(by('classic-donut')).width;
      expect(w, greaterThan(ring.width));
      await t.pumpAndSettle();
      expect(w, lessThan(t.getSize(by('classic-donut')).width));
      expect(find.text('本期 · 餐饮'), findsOneWidget);
      await tap(t, 'report-prior-category');
      expect(find.byType(BottomSheet), findsOneWidget);
      await tap(t, 'classic-sheet-close');
      await tap(t, 'report-shape');
      expect(t.getSize(by('classic-donut')).width, ring.width);
      expect(owner.window.selected, '餐饮');
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'large type keeps the two comparison bars aligned with their captions',
    (t) async {
      await boot(
        t,
        classic: true,
        night: true,
        size: const Size(360, 810),
        scale: 2,
      );
      await tap(t, 'tab-3');
      await t.drag(by('classic-summary'), const Offset(0, -520));
      await t.pumpAndSettle();
      await tap(t, 'report-shape');
      final chart = t.getRect(by('classic-donut'));
      final now = t.getRect(by('report-now-category'));
      final old = t.getRect(by('report-prior-category'));
      expect(old.top, closeTo(chart.center.dy, .1));
      expect(old.top - now.bottom, closeTo(chart.bottom - old.bottom, .1));
      expect(t.takeException(), isNull);
    },
  );
}
