import 'hold_harness.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/period.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'studio_harness.dart';
import 'studio_window_test.dart' show segment;
import 'posting_test.dart' show press, tap;

Future<void> tomorrow(WidgetTester t) async {
  await t.drag(id('deck'), const Offset(-175, 0));
  await t.pumpAndSettle();
  expect(ownerOf(t).day, 1);
}

void main() {
  testWidgets(
    'G receipt back, deletion, undo and adding stay on the live day sheet',
    (t) async {
      await bootStudio(t);
      final o = ownerOf(t), b = o.book as LedgerBook;
      final entry = b.on(0).singleWhere((e) => e.title == '早餐');
      final key = 'day-item-${entry.id}';
      final size = b.records.length;
      String count() => t.widget<Text>(id('day-count')).data!;
      await hit(t, 'deck');
      expect(count(), '3 笔 · 支出 ¥78.85');
      await hit(t, key);
      await back(t);
      expect(count(), '3 笔 · 支出 ¥78.85');
      await hit(t, key);
      await tap(t, '删除');
      await hit(t, 'confirm-remove-entry');
      expect(id(key), findsNothing);
      expect(count(), '2 笔 · 支出 ¥71.75');
      expect(b.records.length, size - 1);
      await tap(t, '撤销');
      expect(id(key), findsOneWidget);
      expect(count(), '3 笔 · 支出 ¥78.85');
      await tap(t, '记一笔');
      await press(t, '6.15');
      await tap(t, '完成');
      expect(count(), '4 笔 · 支出 ¥85.00');
      expect(b.records.length, size + 1);
      await back(t);
      expect(id('day-sheet'), findsNothing);
      expect(o.day, 0);
      expect(o.tab, 0);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'the future ticket starts as a one-off plan, explicit immediate posting retains the chosen date',
    (t) async {
      await bootStudio(t);
      final o = ownerOf(t);
      final b = o.book as LedgerBook;
      final records = b.records.length, plans = b.plans.length;
      await tomorrow(t);
      await go(t, 2);
      expect(id('g-post-when'), findsOneWidget);
      expect(find.text('保存计划'), findsOneWidget);
      await press(t, '12.30');
      await tap(t, '保存计划');
      expect(b.plans.length, plans + 1);
      expect(b.records.length, records);
      expect(b.plans.values.last.day, 1);
      expect(b.plans.values.last.raw, 1230);
      expect(b.plans.values.last.repeat, Repeat.once);
      await go(t, 2);
      await press(t, '7.50');
      await segment(t, 'g-post-when', '立即入账');
      await tap(t, '确认入账');
      expect(b.plans.length, plans + 1);
      expect(b.records.length, records + 1);
      expect(b.records.values.last.day, 1);
      expect(b.records.values.last.raw, 750);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'G quick entry uses the previous ticket and never auto-posts a future sample',
    (t) async {
      await bootStudio(t);
      final o = ownerOf(t);
      final b = o.book as LedgerBook;
      final records = b.records.length;
      final entry = b.templates.firstWhere((e) => e.active).entry;
      final key = 'quick-${entry.id}';
      await t.drag(id('deck'), const Offset(160, 0));
      await t.pumpAndSettle();
      expect(o.day, -1);
      Future<void> quick() async {
        await selectQuickHold(t);
        await t.longPress(id('tab-2'));
        await t.pumpAndSettle();
        await t.tap(id(key).last);
        await t.pumpAndSettle();
      }

      await quick();
      expect(b.records.length, records + 1);
      expect(b.records.values.last.day, -1);
      await hit(t, 'today-ticket');
      await tomorrow(t);
      await quick();
      expect(b.records.length, records + 1);
      expect(find.text('保存计划'), findsOneWidget);
      expect(id('g-post-when'), findsOneWidget);
      await back(t);
      expect(b.records.length, records + 1);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'switching a transfer to a planned payment never silently drops a fee',
    (t) async {
      await bootStudio(t);
      final b = ownerOf(t).book as LedgerBook;
      final records = b.records.length, plans = b.plans.length;
      await tomorrow(t);
      await go(t, 2);
      await segment(t, 'g-post-when', '立即入账');
      await tap(t, '转账');
      await press(t, '20');
      await t.longPress(id('transfer-direction'));
      await t.pumpAndSettle();
      await tap(t, '转账手续费');
      await t.tap(id('key-1').last);
      await t.pumpAndSettle();
      await tap(t, '保存');
      await segment(t, 'g-post-when', '记为计划');
      await tap(t, '保存计划');
      expect(find.textContaining('计划不含手续费'), findsOneWidget);
      expect(b.records.length, records);
      expect(b.plans.length, plans);
      expect(find.textContaining('手续费 ¥1.00'), findsOneWidget);
      await segment(t, 'g-post-when', '立即入账');
      await tap(t, '确认入账');
      expect(b.records.length, records + 2);
      final e = b.records.values.where((e) => e.transfer).last;
      expect(e.day, 1);
      expect(e.raw, 2000);
      expect(b.feeOf(e)?.raw, 100);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'a cross-year selection separates monthly usage and never doubles an allocation',
    (t) async {
      await bootStudio(t);
      final o = ownerOf(t);
      final b = LedgerBook.blank()..budget = 16000;
      b.caps['food'] = 2000;
      for (final (d, n) in [(0, 450), (3, 760), (-5, 3000)]) {
        b.add(Entry(d, '12:00', '午餐', n, Kind.food, account: ''));
      }
      o.change(() {
        o.book = b;
        o.window.reset(0, 4, Flow.expense);
      });
      await go(t, 3);
      await segment(t, 'g-sections', '预算');
      expect(o.window.span, const DaySpan(0, 4));
      expect(
        find.descendant(
          of: id('g-period-budget-0'),
          matching: find.text('¥4.50  /  ¥160.00'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: id('g-period-budget-1'),
          matching: find.text('¥7.60  /  ¥160.00'),
        ),
        findsOneWidget,
      );
      await hit(t, 'g-period-budget-0');
      expect(find.text('1 笔'), findsOneWidget);
      await back(t);
      await t.scrollUntilVisible(
        id('g-categories-budget'),
        135,
        scrollable: find
            .descendant(
              of: find.byKey(const PageStorageKey('studio-report')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(
        find.descendant(
          of: id('g-categories-budget'),
          matching: find.text('¥140.00'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: id('g-categories-budget'),
          matching: find.text('超出 ¥14.50'),
        ),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    },
  );
}
