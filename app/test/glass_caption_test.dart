import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show ClassicStatement;
import 'package:ledger/period.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;
import 'studio_harness.dart' show hit, id, ownerOf;

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));

  for (final dark in [false, true]) {
    testWidgets(
      'glass lifts without changing the tab layout and shares one blur, dark=$dark',
      (t) async {
        await boot(t, classic: true, night: dark, size: const Size(393, 852));
        final owner = ownerOf(t);
        owner.change(() => owner.prefs['dock'] = 1, local: true);
        await t.pumpAndSettle();
        final lens = id('dock-lens'), target = id('tab-0');
        final idle = t.getRect(lens);
        final slot = t.getRect(target);
        final backdrop = find.ancestor(
          of: lens,
          matching: find.byType(BackdropFilter),
        );
        expect(backdrop, findsOneWidget);
        expect(t.widget<BackdropFilter>(backdrop).enabled, isTrue);
        expect(
          find.descendant(
            of: id('dock'),
            matching: find.byType(BackdropFilter),
          ),
          findsNothing,
        );
        final press = await t.startGesture(slot.center);
        await t.pump();
        await t.pump(const Duration(milliseconds: 105));
        expect(t.getRect(lens).width, greaterThan(idle.width + 2));
        expect(t.getSize(lens), idle.size);
        expect(t.getRect(target), slot);
        await press.moveBy(const Offset(39, 0));
        await t.pump(const Duration(milliseconds: 16));
        expect(t.getCenter(lens).dx, closeTo(slot.center.dx + 39, .05));
        await press.moveBy(const Offset(-17, 0));
        await t.pump(const Duration(milliseconds: 16));
        expect(t.getCenter(lens).dx, closeTo(slot.center.dx + 22, .05));
        await press.cancel();
        await t.pumpAndSettle();
        expect(t.getRect(lens).width, closeTo(idle.width, .01));
        expect(t.getCenter(lens).dx, closeTo(slot.center.dx, .05));
        expect(ownerOf(t).tab, 0);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets('high contrast skips blur and reduced motion snaps directly', (
    t,
  ) async {
    await boot(t, classic: true, size: const Size(320, 655), night: true);
    final owner = ownerOf(t);
    owner.change(() => owner.prefs['dock'] = 1, local: true);
    await t.pumpAndSettle();
    final filter = find.ancestor(
      of: id('dock'),
      matching: find.byType(BackdropFilter),
    );
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(highContrast: true);
    await t.pumpAndSettle();
    expect(t.widget<BackdropFilter>(filter).enabled, isFalse);
    final decoration =
        t.widget<DecoratedBox>(id('dock-lens')).decoration as BoxDecoration;
    expect(decoration.border, isNotNull);
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures();
    owner.change(() => owner.reduced = true, local: true);
    await t.pumpAndSettle();
    expect(t.widget<BackdropFilter>(filter).enabled, isFalse);
    await t.tap(id('tab-3'));
    await t.pump();
    expect(
      t.getCenter(id('dock-lens')).dx,
      closeTo(t.getCenter(id('tab-3')).dx, .01),
    );
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'a narrow overrun stub keeps its seam when hidden or under budget',
    (t) async {
      await boot(t, classic: true, size: const Size(320, 675), scale: 1.6);
      final owner = ownerOf(t);
      final book = LedgerBook.blank(demo: true)..budget = 10000;
      book.add(const Entry(0, '11:00', '日用', 10001, Kind.food, account: ''));
      owner.change(() => owner.book = book);
      await t.pumpAndSettle();
      await hit(t, 'drawer-grip');
      final main = id('summary-budget-main'), stub = id('summary-budget-stub');
      final width = t.getSize(id('summary-budget')).width;
      final seam = t.getTopLeft(stub).dx;
      expect(t.getSize(main).width / width, closeTo(.65, .001));
      expect(t.getSize(stub).width / width, closeTo(.35, .001));
      expect(
        find.descendant(of: stub, matching: find.text('超出预算')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: stub, matching: find.text('¥0.01')),
        findsOneWidget,
      );
      owner.change(() => owner.hidden = true);
      await t.pump();
      expect(id('budget-stub'), findsNothing);
      expect(t.getTopLeft(stub).dx, seam);
      expect(find.text('超出预算'), findsNothing);
      owner.change(() {
        owner.hidden = false;
        book.budget = 30000;
        book.touch();
      });
      await t.pumpAndSettle();
      expect(
        find.descendant(of: stub, matching: find.text('剩余预算')),
        findsOneWidget,
      );
      expect(t.getTopLeft(stub).dx, seam);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'report shows the direction and period at large type and on custom selections',
    (t) async {
      await boot(t, classic: true, size: const Size(320, 685), scale: 1.55);
      final owner = ownerOf(t);
      await hit(t, 'tab-3');
      final compare = id('classic-compare');
      expect(
        find.descendant(of: compare, matching: find.text('比上月同期少 ¥123.78')),
        findsOneWidget,
      );
      expect(t.getSize(compare).height, greaterThan(40));
      final book = LedgerBook.blank(demo: true);
      book.add(const Entry(-7, '09:00', '早饭', 1000, Kind.food, account: ''));
      book.add(const Entry(-4, '09:00', '早饭', 1400, Kind.food, account: ''));
      owner.change(() {
        owner.book = book;
        owner.window.reset(-4, -2, Flow.expense);
        owner.window.custom = true;
      });
      await t.pumpAndSettle();
      expect(
        find.descendant(of: compare, matching: find.text('比前3天多 ¥4.00')),
        findsOneWidget,
      );
      final trace = id('report-trace');
      final height = t.getTopLeft(trace).dy;
      await hit(t, 'classic-measure-1');
      expect(t.getTopLeft(trace).dy, closeTo(height, .05));
      expect(
        find.descendant(of: compare, matching: find.text('前3天 ¥10.00')),
        findsOneWidget,
      );
      await hit(t, 'classic-measure-0');
      owner.change(
        () => book.add(
          const Entry(-7, '16:00', '水果', 400, Kind.food, account: ''),
        ),
      );
      await t.pumpAndSettle();
      expect(
        find.descendant(of: compare, matching: find.text('与前3天持平')),
        findsOneWidget,
      );
      expect(t.getTopLeft(trace).dy, closeTo(height, .05));
      owner.change(() => owner.hidden = true);
      await t.pumpAndSettle();
      expect(compare, findsNothing);
      expect(find.textContaining('比前3天'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  test('prior labels distinguish full periods, a point on the trace and non-calendar cycles', () {
    final b = LedgerBook.blank();
    ClassicStatement statement(DaySpan span) =>
        ClassicStatement(b, SpendingIndex(b.all), span);
    final past = statement(Period.month.at(0, shift: -1));
    expect(past.comparisonName, '上月');
    expect(past.comparisonLabel(focused: true), '上月同期');
    expect(statement(Period.year.at(0)).comparisonName, '去年同期');
    expect(
      statement(const DaySpan(-4, 2)).comparisonLabel(custom: true),
      '上一段同期',
    );
    expect(statement(const DaySpan(-4, -4)).comparisonName, '前一天');
    b.statementDay = 15;
    expect(statement(b.statement(0)).comparisonName, '上期同期');
  });
}
