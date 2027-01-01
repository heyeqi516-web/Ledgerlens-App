import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Flow;
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show Overview;
import 'package:ledger/period.dart' show Period;

import 'overview_test.dart' show boot;

void main() {
  Finder key(String name) => find.byKey(Key(name));
  Future<void> tap(WidgetTester t, String id) async {
    final target = key(id);
    if (target.hitTestable().evaluate().isEmpty) {
      await t.ensureVisible(target);
      await t.pump();
    }
    await t.tap(target);
    await t.pump();
    await t.pump(const Duration(milliseconds: 530));
    await t.pump();
  }

  Future<void> open(
    WidgetTester t, {
    Size size = const Size(360, 740),
    double scale = 1,
    bool night = false,
  }) async {
    setBookDay(sampleDay);
    await boot(
      t,
      classic: true,
      referenceSurface: true,
      size: size,
      scale: scale,
      night: night,
    );
    await tap(t, 'tab-1');
    expect(key('calendar-year'), findsOneWidget);
    expect(key('drain'), findsNothing);
  }

  testWidgets(
    'classic calendar switches months, changes day and restores today from title',
    (t) async {
      await open(t);
      expect(find.text('12月29日 周二 · 今天'), findsOneWidget);
      await tap(t, 'date--9');
      expect(find.text('12月20日 周日'), findsOneWidget);
      await t.timedDrag(
        key('calendar-swipe'),
        const Offset(250, 0),
        const Duration(milliseconds: 370),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 750));
      await t.pump();
      expect(find.text('11月1日 周日'), findsOneWidget);
      await tap(t, 'calendar-month-title');
      expect(find.text('12月29日 周二 · 今天'), findsOneWidget);
      await t.timedDrag(
        key('calendar-swipe'),
        const Offset(-255, 0),
        const Duration(milliseconds: 390),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 750));
      await t.pump();
      expect(find.text('1月1日 周五'), findsOneWidget);
      await tap(t, 'calendar-month-title');
      expect(find.text('12月29日 周二 · 今天'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'classic year view supports leap day and returns to selected month',
    (t) async {
      await open(t);
      await tap(t, 'calendar-year');
      expect(find.text('2026年'), findsOneWidget);
      await tap(t, 'year-previous');
      await tap(t, 'year-previous');
      expect(find.text('2024年'), findsOneWidget);
      await tap(t, 'month-2');
      await t.pump(const Duration(milliseconds: 450));
      await tap(t, 'date-${dayOffset(DateTime(2024, 2, 29))}');
      expect(find.text('2月29日 周四'), findsOneWidget);
      await tap(t, 'calendar-year');
      await tap(t, 'year-back');
      expect(find.text('2月29日 周四'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  Future<void> finish(WidgetTester t, [int ms = 540]) async {
    await t.pump();
    await t.pump(Duration(milliseconds: ms));
    await t.pump();
  }

  testWidgets('long press focuses a day and prevents taps through the sheet', (
    t,
  ) async {
    await open(t, size: const Size(320, 690), scale: 2);
    final dynamic host = t.state(find.byType(Overview));
    final LedgerBook book = host.book;
    host.change(() {
      book.add(
        const Entry(-1, '23:59', '试验流水', 100, Kind.food, account: '支付宝'),
      );
    });
    await finish(t);
    await t.longPress(key('date--1'));
    await finish(t);
    expect(host.calendar.day, -1);
    expect(find.byType(BottomSheet), findsOneWidget);
    final sheet = find.byType(BottomSheet);
    expect(
      find.descendant(of: sheet, matching: key('tear--1-23:59-试验流水')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: key('tear-0-08:21-地铁')),
      findsNothing,
    );
    final point =
        t.getTopLeft(key('calendar-month-title')) + const Offset(12, 8);
    expect(point.dy, lessThan(t.getTopLeft(sheet).dy));
    await t.tapAt(point);
    await finish(t);
    expect(find.byType(BottomSheet), findsNothing);
    expect(host.calendar.day, -1);
    await tap(t, 'date--1');
    expect(find.byType(BottomSheet), findsOneWidget);
    await t.tap(find.descendant(of: sheet, matching: find.text('记一笔')).last);
    await finish(t);
    expect(key('entry-date'), findsOneWidget);
    expect(
      find.descendant(
        of: key('entry-date'),
        matching: find.textContaining('昨天'),
      ),
      findsOneWidget,
    );
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'tapping each month total opens the corresponding report and keeps the day',
    (t) async {
      await open(t);
      final dynamic host = t.state(find.byType(Overview));
      await tap(t, 'date--9');
      for (final flow in [Flow.income, Flow.expense]) {
        await tap(t, 'calendar-month-${flow.name}');
        expect(host.tab, 3);
        expect(host.window.flow, flow);
        expect(host.window.span, Period.month.at(-9));
        await t.binding.handlePopRoute();
        await finish(t);
        expect(host.tab, 1);
        expect(host.calendar.day, -9);
        expect(find.text('12月20日 周日'), findsOneWidget);
      }
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'two fingers keep the classic month and the year button opens the grid',
    (t) async {
      await open(t);
      final dynamic host = t.state(find.byType(Overview));
      final center = t.getCenter(key('calendar-swipe'));
      final a = await t.startGesture(center - const Offset(105, 0), pointer: 7);
      final b = await t.startGesture(center + const Offset(105, 0), pointer: 8);
      await t.pump();
      await a.moveBy(const Offset(32, 0));
      await b.moveBy(const Offset(-36, 0));
      await t.pump();
      await a.up();
      await b.up();
      await finish(t);
      expect(key('year-back'), findsNothing);
      expect(host.calendar.day, 0);
      await tap(t, 'calendar-year');
      expect(key('year-back'), findsOneWidget);
      expect(host.calendar.day, 0);
      await tap(t, 'year-back');
      expect(find.byType(BottomSheet), findsNothing);
      await tap(t, 'date--1');
      expect(host.calendar.day, -1);
      final c = await t.startGesture(center - const Offset(75, 0), pointer: 9);
      final d = await t.startGesture(center + const Offset(75, 0), pointer: 10);
      await c.up();
      await d.up();
      await finish(t);
      expect(host.calendar.day, -1);
      await tap(t, 'date-0');
      expect(host.calendar.day, 0);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'transfer-only dates remain discoverable without adding to spending',
    (t) async {
      await open(t);
      final dynamic host = t.state(find.byType(Overview));
      final LedgerBook book = host.book;
      final day = dayOffset(DateTime(2024, 2, 29));
      expect(book.on(day), isEmpty);
      host.change(
        () => book.add(
          Entry(
            day,
            '11:47',
            '测试转账',
            10600,
            Kind.food,
            flow: Flow.transfer,
            account: '支付宝',
            to: '微信',
          ),
        ),
      );
      await finish(t);
      await tap(t, 'calendar-year');
      await tap(t, 'year-previous');
      await tap(t, 'year-previous');
      await tap(t, 'month-2');
      await finish(t);
      expect(find.bySemanticsLabel(RegExp('2024年2月29日，有流水')), findsOneWidget);
      await tap(t, 'date-$day');
      expect(key('tear-$day-11:47-测试转账'), findsOneWidget);
      expect(
        find.descendant(
          of: key('calendar-selected-day'),
          matching: find.textContaining('支出', findRichText: true),
        ),
        findsNothing,
      );
      await tap(t, 'date-$day');
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: key('tear-$day-11:47-测试转账'),
        ),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('the calendar remains accessible on a narrow dark screen', (
    t,
  ) async {
    await open(t, size: const Size(320, 676), scale: 1.55, night: true);
    expect(key('drain'), findsNothing);
    await tap(t, 'date--1');
    expect(find.text('12月28日 周一'), findsOneWidget);
    await tap(t, 'calendar-selected-day');
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
