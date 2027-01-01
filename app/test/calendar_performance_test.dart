import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/calendar_ripples.dart';
import 'package:ledger/main.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;

Finder _key(String name) => find.byKey(Key(name));
CalendarRippleGrid _grid(WidgetTester t) =>
    t.widget<CalendarRippleGrid>(find.byType(CalendarRippleGrid).first);
dynamic _host(WidgetTester t) => t.state(find.byType(Overview));

Future<void> _advance(WidgetTester t, [int milliseconds = 650]) async {
  await t.pump();
  await t.pump(Duration(milliseconds: milliseconds));
  await t.pump();
}

Future<void> _switch(WidgetTester t, int tab) async {
  await t.tap(_key('tab-$tab'));
  await _advance(t);
}

Future<void> _open(WidgetTester t) async {
  await boot(
    t,
    classic: true,
    referenceSurface: true,
    size: const Size(360, 745),
  );
  await _switch(t, 1);
  expect(_key('date-0'), findsOneWidget);
}

void main() {
  setUp(() => setBookDay(sampleDay));

  testWidgets(
    'F02 F17 opening a busy day keeps cached month alive and all visible slips land before entry finishes',
    (t) async {
      await _open(t);
      await _switch(t, 0);
      final year = find.byKey(const Key('calendar-year'), skipOffstage: false);
      final retained = t.widget(year);
      final host = _host(t);
      final book = host.book as LedgerBook;
      final target = List.generate(45, (i) => -i).firstWhere(
        (i) => book.on(i).length >= 7 && book.on(i).every((e) => !e.planned),
      );
      final lines = book.on(target);
      host.settle(target, byTicket: true);
      await t.pumpAndSettle();
      await t.tap(_key('deck'));
      await t.pump();
      expect(_key('day-sheet'), findsOneWidget);
      expect(t.widget(year), same(retained));
      final dayBox = t.getSize(_key('day-sheet'));
      for (int i = 0; i < 5; i++) {
        await t.pump(const Duration(microseconds: 8334));
        expect(t.getSize(_key('day-sheet')), dayBox);
      }
      expect(_key('day-item-${lines.first.id}'), findsOneWidget);
      expect(t.widget(year), same(retained));
      await t.pumpAndSettle();
      expect(_key('day-item-${lines[2].id}'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(t.widget(year), same(retained));
      await t.tap(_key('deck'));
      await t.pump();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(_key('day-sheet'), findsNothing);
      await _switch(t, 1);
      expect(_host(t).calendar.day, 0);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'selecting a day only replaces the affected dates and list, without rebuilding the header',
    (t) async {
      await _open(t);
      final control = t.widget(_key('calendar-year'));
      final cells = _grid(t).children;
      expect(cells, hasLength(31));
      expect(
        find.descendant(
          of: find.byType(CalendarRippleGrid),
          matching: find.byWidgetPredicate(
            (w) => w is ImplicitlyAnimatedWidget,
          ),
        ),
        findsNothing,
      );
      await t.tap(_key('date--1'));
      await t.pump();
      final updated = _grid(t).children;
      final changed = [
        for (int i = 0; i < cells.length; i++)
          if (!identical(cells[i], updated[i])) i,
      ];
      expect(changed, [27, 28]);
      expect(t.widget(_key('calendar-year')), same(control));
      for (final day in [-4, -6, -2, 0]) {
        await t.tap(_key('date-$day'));
        await t.pump(const Duration(milliseconds: 40));
        expect(_host(t).calendar.day, day);
        expect(_grid(t).children.first, same(cells.first));
      }
      await _advance(t);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'month motion includes the first travel, reverses and keeps an upright scroll free',
    (t) async {
      await _open(t);
      final pager = t.widget<PageView>(_key('calendar-swipe')).controller!;
      final start = pager.offset;
      final anchor = t.getCenter(_key('calendar-swipe'));
      final h = _host(t);
      final initial = h.calendar.day;
      final g = await t.startGesture(anchor);
      await g.moveBy(const Offset(-3, 1));
      await t.pump();
      expect(pager.offset, start);
      await g.moveBy(const Offset(-3, 0));
      await t.pump();
      expect(pager.offset - start, closeTo(6, .01));
      await g.moveBy(const Offset(-54, 1));
      await t.pump();
      expect(pager.offset - start, closeTo(60, .01));
      await g.moveBy(const Offset(58, 1));
      await t.pump();
      expect(pager.offset - start, closeTo(2, .01));
      await g.cancel();
      await t.pumpAndSettle();
      expect(pager.offset, closeTo(start, .01));
      final v = await t.startGesture(anchor);
      await v.moveBy(const Offset(5, -7));
      await v.moveBy(const Offset(4, -35));
      await v.moveBy(const Offset(1, -52));
      await t.pump();
      expect((h.pages[1] as ScrollController).offset, greaterThan(10));
      expect(pager.offset, closeTo(start, .01));
      await v.cancel();
      await t.pumpAndSettle();
      expect(h.calendar.day, initial);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('no background animation or plug on the settled calendar', (
    t,
  ) async {
    await _open(t);
    await t.pumpAndSettle();
    final grid = _grid(t);
    await t.pump(const Duration(seconds: 2));
    expect(_grid(t), same(grid));
    expect(_key('drain'), findsNothing);
    expect(t.binding.transientCallbackCount, 0);
  });
  testWidgets(
    'month cache tracks transfers beside expenses, empty dates, privacy and changed week starts',
    (t) async {
      await _open(t);
      final host = _host(t);
      final LedgerBook book = host.book;
      final empty = [
        for (int d = -28; d <= 2; d++)
          if (book.on(d).isEmpty) d,
      ];
      expect(empty, isNotEmpty);
      final e = dateAt(empty.first);
      expect(
        find.bySemanticsLabel(RegExp('${e.year}年${e.month}月${e.day}日，没有记账')),
        findsOneWidget,
      );
      final old = _grid(t).children;
      host.change(() {
        book.add(
          const Entry(
            0,
            '09:01',
            '同行转账',
            50000,
            Kind.food,
            account: '支付宝',
            to: '微信',
            flow: Flow.transfer,
          ),
        );
      });
      await _advance(t);
      expect(_grid(t).children[28], isNot(same(old[28])));
      expect(
        find.bySemanticsLabel(RegExp('2026年12月29日，支出 .*有转账')),
        findsOneWidget,
      );
      final first = _grid(t).start;
      host.mutate(() {
        book.weekStart = book.weekStart == 1 ? 7 : 1;
        host.hidden = true;
      });
      await _advance(t);
      expect(_grid(t).start, isNot(first));
      expect(
        find.bySemanticsLabel(RegExp('2026年12月29日，金额已隐藏.*有转账')),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(RegExp('2026年12月29日，支出')), findsNothing);
      await t.tap(_key('date--3'));
      await _advance(t);
      expect(host.calendar.day, -3);
      expect(t.takeException(), isNull);
    },
  );
}
