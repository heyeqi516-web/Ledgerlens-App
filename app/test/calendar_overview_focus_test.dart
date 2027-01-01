import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;
import 'studio_harness.dart';
import 'studio_sample.dart' show dateCell;

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));

  testWidgets('day sheet reports a refund as negative net spending, once', (
    t,
  ) async {
    await boot(t, classic: true);
    final owner = ownerOf(t);
    final book = LedgerBook.blank(demo: true);
    final purchase = book.postEntry(
      const Entry(
        -30,
        '10:15',
        '原订单',
        3500,
        Kind.market,
        categoryId: 'market',
        account: '',
      ),
    );
    book.refund(purchase, 2600, day: 0, time: '12:00', account: '');
    book.add(const Entry(0, '13:30', '地铁', 300, Kind.train, account: ''));
    owner.change(() => owner.book = book);
    await t.pumpAndSettle();
    await hit(t, 'deck');
    expect(t.widget<Text>(id('day-count')).data, '2 笔 · 净支出 −¥23.00');
    expect(
      find.descendant(
        of: id('day-sheet'),
        matching: find.textContaining('23.00'),
      ),
      findsOneWidget,
    );
    owner.change(() => owner.hidden = true);
    await t.pumpAndSettle();
    expect(t.widget<Text>(id('day-count')).data, '2 笔 · 净支出 ••••');
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'a partial refund moves the largest category under its cap, and hidden totals clear immediately',
    (t) async {
      await boot(t, classic: true);
      final owner = ownerOf(t);
      final b = LedgerBook.blank(demo: true)..budget = 5000;
      b.caps[Kind.food.name] = 1000;
      final lunch = b.postEntry(
        const Entry(0, '10:15', '工作餐', 1800, Kind.food, account: ''),
      );
      b.add(const Entry(0, '12:00', '购物', 3000, Kind.market, account: ''));
      owner.change(() => owner.book = b);
      await t.pumpAndSettle();
      await hit(t, 'drawer-grip');
      await hit(t, 'summary-budget');
      Finder under(String key, String part) =>
          find.descendant(of: id(key), matching: find.textContaining(part));
      expect(under('budget-group-0', '超出'), findsOneWidget);
      expect(under('budget-group-0', '8.00'), findsWidgets);
      owner.mutate(
        () => b.refund(lunch, 1000, day: 0, time: '13:15', account: ''),
      );
      await t.pumpAndSettle();
      expect(under('budget-detail', '超出'), findsNothing);
      expect(under('budget-group-1', '8.00'), findsOneWidget);
      owner.change(() => owner.hidden = true);
      await t.pump();
      expect(under('budget-detail', '8.00'), findsNothing);
      expect(under('budget-detail', '¥'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'overview shows one real budget scale and only the nearest unpaid expense',
    (t) async {
      await boot(
        t,
        classic: true,
        size: const Size(320, 705),
        scale: 1.5,
        night: true,
      );
      final owner = ownerOf(t);
      final book = LedgerBook.blank(demo: true)
        ..weekBudget = 1000
        ..budget = 10000
        ..add(const Entry(0, '10:30', '午餐', 3000, Kind.food, account: ''))
        ..add(
          const Entry(
            0,
            '11:30',
            '补办证件',
            1200,
            Kind.home,
            account: '',
            excludeBudget: true,
          ),
        )
        ..add(
          const Entry(
            1,
            '10:40',
            '待收工资',
            100000,
            Kind.pay,
            account: '',
            flow: Flow.planned,
            plannedFlow: Flow.income,
          ),
        )
        ..add(
          const Entry(
            2,
            '11:30',
            '近期代扣',
            300,
            Kind.home,
            account: '',
            flow: Flow.planned,
          ),
        )
        ..add(
          const Entry(
            5,
            '11:30',
            '远期代扣',
            600,
            Kind.home,
            account: '',
            flow: Flow.planned,
          ),
        );
      owner.change(() => owner.book = book);
      await t.pumpAndSettle();
      await hit(t, 'drawer-grip');
      final budget = id('summary-budget');
      final scale = id('overview-budget-line');
      double progress() =>
          t.widget<TweenAnimationBuilder<double>>(scale).tween.end!;
      expect(progress(), closeTo(.3, .001));
      expect(
        find.descendant(of: budget, matching: find.textContaining('剩余预算')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: id('overview-next-bill'),
          matching: find.text('近期代扣'),
        ),
        findsOneWidget,
      );
      expect(find.text('远期代扣'), findsNothing);
      expect(find.text('待收工资'), findsNothing);
      expect(id('budget-focus'), findsNothing);
      await hit(t, 'summary-budget');
      await t.tapAt(
        t.getRect(id('budget-focus')).centerLeft + const Offset(20, 0),
      );
      await t.pumpAndSettle();
      expect(find.text('本周预算'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(progress(), 3);
      expect(
        find.descendant(of: budget, matching: find.textContaining('超出预算')),
        findsOneWidget,
      );
      await hit(t, 'summary-budget');
      expect(id('budget-detail'), findsOneWidget);
      expect(id('budget-adjust'), findsOneWidget);
      expect(
        find.descendant(
          of: id('budget-detail'),
          matching: find.textContaining('20.00'),
        ),
        findsWidgets,
      );
      await hit(t, 'budget-group-0');
      final breakdown = find.byType(BottomSheet).last;
      expect(
        find.descendant(of: breakdown, matching: find.text('午餐')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: breakdown, matching: find.text('补办证件')),
        findsNothing,
      );
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await hit(t, 'toggle-amounts');
      expect(scale, findsNothing);
      expect(find.textContaining('超出预算'), findsNothing);
      await hit(t, 'toggle-amounts');
      final all = find.text('全部');
      await Scrollable.ensureVisible(t.element(all), alignment: .4);
      await t.pumpAndSettle();
      await t.tap(all);
      await t.pumpAndSettle();
      expect(find.text('全部记录'), findsOneWidget);
      final sheet = find.byType(BottomSheet);
      expect(
        find.descendant(of: sheet, matching: find.text('午餐')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('近期代扣')),
        findsNothing,
      );
      expect(book.records.length, 2);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'month swipes remember the chosen day through February until a new tap',
    (t) async {
      await boot(t, classic: true);
      await go(t, 1);
      final calendar = ownerOf(t).calendar;
      Future<void> swipeTo(int month, int day, {bool back = false}) async {
        await t.fling(id('g-lens'), Offset(back ? 206 : -206, 0), 1600);
        await t.pumpAndSettle();
        expect(calendar.date, DateTime(2027, month, day));
      }

      await t.tapAt(dateCell(t, 2));
      await t.pumpAndSettle();
      expect(calendar.day, 2);
      await swipeTo(1, 31);
      await swipeTo(2, 28);
      await swipeTo(3, 31);
      await swipeTo(2, 28, back: true);
      await t.tapAt(dateCell(t, dayOffset(DateTime(2027, 2, 15))));
      await t.pumpAndSettle();
      await swipeTo(3, 15);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'monthly list groups other dates without repeating totals or selected vouchers',
    (t) async {
      await boot(t, classic: true, night: true, size: const Size(360, 820));
      final owner = ownerOf(t);
      final book = LedgerBook.blank(demo: true)
        ..add(
          const Entry(
            1,
            '08:00',
            '下月房租',
            21412,
            Kind.home,
            flow: Flow.planned,
            account: '',
            categoryId: 'home',
          ),
        )
        ..add(
          const Entry(
            2,
            '10:00',
            '稿费',
            123456,
            Kind.pay,
            flow: Flow.planned,
            plannedFlow: Flow.income,
            account: '',
            categoryId: 'pay',
          ),
        )
        ..add(
          const Entry(
            2,
            '15:00',
            '晚饭',
            3200,
            Kind.food,
            flow: Flow.planned,
            account: '',
            categoryId: 'food',
          ),
        );
      owner.change(() => owner.book = book);
      await t.pumpAndSettle();
      await go(t, 1);
      await t.tapAt(dateCell(t, 1));
      await t.pump();
      double opacity() => t
          .widget<SliverFadeTransition>(id('calendar-day-activity'))
          .opacity
          .value;
      expect(opacity(), inExclusiveRange(0, 1));
      expect(find.text('下月房租'), findsOneWidget);
      await t.pumpAndSettle();
      expect(opacity(), 1);
      expect(id('calendar-month-totals'), findsNothing);
      expect(id('calendar-upcoming-1'), findsNothing);
      final group = id('calendar-upcoming-2');
      await t.ensureVisible(group);
      await t.pumpAndSettle();
      expect(
        find.descendant(of: group, matching: find.text('共 2 笔')),
        findsOneWidget,
      );
      await hit(t, 'calendar-upcoming-2');
      expect(owner.calendar.day, 2);
      expect(owner.calendar.level, 2);
      expect(find.text('稿费'), findsOneWidget);
      expect(find.text('晚饭'), findsOneWidget);
      expect(find.text('下月房租'), findsNothing);
      expect(id('calendar-other-dates'), findsNothing);
      expect(book.records, isEmpty);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'reduced motion keeps selected-day records fully opaque from first paint',
    (t) async {
      await boot(t, classic: true);
      final owner = ownerOf(t);
      owner.change(() => owner.reduced = true);
      await t.pumpAndSettle();
      await go(t, 1);
      await t.tapAt(dateCell(t, -1));
      await t.pump();
      expect(owner.calendar.day, -1);
      expect(
        t
            .widget<SliverFadeTransition>(id('calendar-day-activity'))
            .opacity
            .value,
        1,
      );
      expect(t.takeException(), isNull);
    },
  );
}
