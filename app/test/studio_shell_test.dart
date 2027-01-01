import 'hold_harness.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'studio_harness.dart';
import 'posting_test.dart' show press, tap;

void main() {
  testWidgets('G turns the receipt from the tag but taps only flip the tag', (
    t,
  ) async {
    await bootStudio(t);
    final o = ownerOf(t);
    await hit(t, 'budget-angle');
    expect(find.text('预算上限'), findsOneWidget);
    expect(id('day-sheet'), findsNothing);
    expect(o.day, 0);
    await t.timedDrag(
      id('budget-angle'),
      const Offset(189, 1),
      const Duration(milliseconds: 310),
    );
    await t.pumpAndSettle();
    expect(o.day, -1);
    expect(id('day-sheet'), findsNothing);
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'G uses the production demo, one page above and continuous days on the ruler',
    (t) async {
      await bootStudio(t);
      final o = ownerOf(t);
      final b = o.book as LedgerBook;
      expect(o.classic, isTrue);
      expect(b.demo, isTrue);
      expect(b.records.length, 1061);
      expect(
        find.descendant(of: id('dock'), matching: find.text('日历')),
        findsNothing,
      );
      expect(b.postedTotal(b.postedOn(0)), 7885);
      await t.fling(id('deck'), const Offset(-310, 0), 4700);
      await t.pumpAndSettle();
      expect(o.day, 1);
      expect(find.byKey(const ValueKey('ticket-value-1')), findsOneWidget);
      await t.fling(id('deck'), const Offset(-310, 0), 4200);
      await t.pumpAndSettle();
      expect(o.day, 2);
      await hit(t, 'today-ticket');
      expect(o.day, 0);
      final g = await t.startGesture(t.getCenter(id('ruler')));
      await g.moveBy(const Offset(135, 0));
      await t.pump();
      expect(o.day, lessThanOrEqualTo(-2));
      expect(id('ticket-value-${o.day}'), findsOneWidget);
      await g.up();
      await t.pumpAndSettle();
      expect(o.day, lessThanOrEqualTo(-2));
      final d = o.day;
      await hit(t, 'ticket-date');
      expect(o.tab, 1);
      expect(o.calendar.day, d);
      await back(t);
      expect(o.day, d);
      expect(o.tab, 0);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'tab drag skips the add command and holding add opens quick actions',
    (t) async {
      await bootStudio(t);
      final o = ownerOf(t);
      final before = (o.book as LedgerBook).records.length;
      await t.dragFrom(t.getCenter(id('tab-0')), const Offset(201, 0));
      await t.pumpAndSettle();
      expect(o.tab, 3);
      await selectQuickHold(t);
      await t.longPress(id('tab-2'));
      await t.pumpAndSettle();
      expect(id('quick-manage'), findsOneWidget);
      await back(t);
      await go(t, 2);
      expect(id('key-9'), findsOneWidget);
      await back(t);
      expect(o.tab, 3);
      expect((o.book as LedgerBook).records.length, before);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'G add is bound to the displayed ticket and returns there after one save',
    (t) async {
      await bootStudio(t);
      final o = ownerOf(t);
      final b = o.book as LedgerBook;
      await t.drag(id('deck'), const Offset(155, 0));
      await t.pumpAndSettle();
      expect(o.day, -1);
      final prior = b.postedTotal(
        b.postedOn(-1).where((e) => e.flow == Flow.expense),
      );
      final current = b.postedOn(0).length;
      await go(t, 2);
      await press(t, '12.30');
      await tap(t, '完成');
      expect(o.tab, 0);
      expect(o.day, -1);
      expect(
        b.postedTotal(b.postedOn(-1).where((e) => e.flow == Flow.expense)),
        prior + 1230,
      );
      expect(b.postedOn(0).length, current);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'G income, expense and balance use the same payroll range, preserve the drawer and date',
    (t) async {
      await bootStudio(t);
      final o = ownerOf(t);
      final b = o.book as LedgerBook;
      o.mutate(() {
        b.statementDay = 31;
        o.month = o.presentMonth;
      });
      await t.pumpAndSettle();
      final wanted = b.statement(0);
      expect(o.month.month, dateAt(wanted.start).month);
      await hit(t, 'drawer-grip');
      final offset = o.scroll.offset as double;
      expect(offset, greaterThan(100));
      for (final (id, view) in [
        ('summary-income', 1),
        ('summary-net', 2),
        ('summary-expense', 0),
      ]) {
        await hit(t, id);
        expect(o.tab, 3);
        expect(o.window.span, wanted);
        expect(o.window.view, view);
        await back(t);
        expect(o.tab, 0);
        expect(o.scroll.offset, closeTo(offset, .1));
      }
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'G wallet on first launch shows balances, then conceals card titles, summary and unfolded details',
    (t) async {
      await bootStudio(t);
      final o = ownerOf(t);
      await go(t, 4);
      expect(id('wallet-总资产'), findsOneWidget);
      expect(id('wallet-负债'), findsOneWidget);
      expect(id('wallet-shortfall'), findsOneWidget);
      expect(find.textContaining('23,486.20'), findsOneWidget);
      await t.tapAt(t.getTopLeft(id('bank-1')) + const Offset(45, 27));
      await t.pumpAndSettle();
      expect(o.account, isNotNull);
      expect(id('film-preview'), findsNothing);
      await back(t);
      expect(o.tab, 4);
      expect(o.account, isNull);
      await t.tap(find.text('净资产').first);
      await t.pumpAndSettle();
      expect(o.hidden, isTrue);
      for (final amount in [
        '23,486.20',
        '26,119.60',
        '16,066.00',
        '1,926.00',
        '1,842.60',
        '822.43',
      ]) {
        expect(find.textContaining(amount, findRichText: true), findsNothing);
      }
      for (final x in t.widgetList<Amount>(find.byType(Amount))) {
        expect(x.hidden, isTrue);
      }
      expect(t.takeException(), isNull);
    },
  );
  for (final (w, h, font) in [
    (320.0, 610.0, 1.3),
    (360.0, 720.0, 1.0),
    (390.0, 844.0, 2.0),
    (430.0, 900.0, 1.0),
  ]) {
    testWidgets(
      'G primary amount and eye clear floating dock at $w × $h × $font',
      (t) async {
        await bootStudio(t, size: Size(w, h), scale: font, night: font == 2);
        final y = t.getTopLeft(id('dock')).dy;
        expect(t.getBottomRight(id('summary-expense')).dy, lessThan(y));
        expect(t.getBottomRight(id('toggle-amounts')).dy, lessThan(y));
        await hit(t, 'toggle-amounts');
        expect(ownerOf(t).hidden, isTrue);
        await go(t, 4);
        expect(t.takeException(), isNull);
      },
    );
  }
}
