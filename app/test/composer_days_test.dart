import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/main.dart';
import 'package:ledger/book.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'classic_entry_test.dart' show start, reveal;
import 'posting_test.dart' show tap, press;

void main() {
  for (final savePlan in [true, false]) {
    testWidgets(
      'subscription scheduling can be turned off and back on, save plan=$savePlan',
      (t) async {
        await start(t);
        final dynamic state = t.state(find.byType(Overview));
        final LedgerBook book = state.book;
        final plans = book.plans.keys.toSet(), rows = book.records.keys.toSet();
        await reveal(t, 'cat-cloud');
        await press(t, '19.90');
        final control = find.byKey(const Key('entry-date'));
        final place = t.getCenter(control);
        Future<void> settings() async {
          expect(t.getCenter(control), place);
          expect(find.byKey(const Key('entry-plan')), findsNothing);
          await tap(t, const Key('entry-date'));
          expect(
            find.byKey(const Key('entry-plan')).hitTestable(),
            findsOneWidget,
          );
          await tap(t, const Key('entry-plan'));
          expect(find.text('记为计划'), findsOneWidget);
        }

        Future<void> done() async {
          await tap(t, const Key('date-confirm'));
        }

        await settings();
        if (find.text('重复').evaluate().isEmpty) await tap(t, '记为计划');
        await tap(t, '重复');
        await tap(t, '每月');
        await done();
        await settings();
        await tap(t, '记为计划');
        expect(find.text('重复'), findsNothing);
        await done();
        expect(find.byKey(const Key('key-完成')), findsOneWidget);
        await settings();
        await tap(t, '记为计划');
        expect(find.text('每月'), findsWidgets);
        if (!savePlan) await tap(t, '记为计划');
        await done();
        await tap(t, Key(savePlan ? 'key-保存计划' : 'key-完成'));
        expect(book.plans.length, plans.length + (savePlan ? 1 : 0));
        expect(book.records.length, rows.length + (savePlan ? 0 : 1));
        final saved = savePlan
            ? book.plans.values.singleWhere((e) => !plans.contains(e.id))
            : book.records.values.singleWhere((e) => !rows.contains(e.id));
        expect(saved.raw, 1990);
        expect(saved.categoryId, 'cloud');
        expect(saved.repeat, savePlan ? Repeat.monthly : Repeat.once);
        expect(saved.planned, savePlan);
        if (!savePlan) {
          expect(saved.auto, false);
          expect(saved.remind, false);
        }
      },
    );
  }

  testWidgets(
    'date, time and a repeat preset post the selected plan in one confirmation',
    (t) async {
      await start(t, small: true);
      final dynamic owner = t.state(find.byType(Overview));
      final book = owner.book as LedgerBook;
      final before = book.plans.keys.toSet();
      await press(t, '18');
      await tap(t, const Key('entry-date'));
      await tap(t, const Key('date-shortcut-1'));
      await tap(t, const Key('date-clock'));
      await tap(t, const Key('date-keypad'));
      for (final n in '0735'.split('')) {
        await tap(t, Key('date-key-$n'));
      }
      await tap(t, const Key('date-keypad'));
      final cycle = find.byKey(const Key('entry-plan'));
      final position = t.getCenter(cycle);
      await tap(t, const Key('entry-plan'));
      expect(t.getCenter(cycle), position);
      await tap(t, const Key('date-repeat-weekly'));
      expect(t.getCenter(cycle), position);
      expect(find.text('每周'), findsOneWidget);
      await tap(t, const Key('date-confirm'));
      expect(find.text('计划 · 每周'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('entry-date')),
          matching: find.byIcon(Icons.event_repeat_rounded),
        ),
        findsOneWidget,
      );
      await tap(t, const Key('key-保存计划'));
      final saved = book.plans.values.singleWhere(
        (e) => !before.contains(e.id),
      );
      expect(
        (saved.day, saved.time, saved.repeat, saved.raw),
        (-1, '07:35', Repeat.weekly, 1800),
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'the keypad is fully hit-testable and cancelling loses no date or cycle data',
    (t) async {
      await start(t, small: true);
      await press(t, '18');
      final dynamic owner = t.state(find.byType(Overview));
      final book = owner.book as LedgerBook;
      await t.pump(const Duration(milliseconds: 600));
      final prior = book.draft!;
      await tap(t, const Key('entry-date'));
      final key = find.byKey(const Key('date-keypad'));
      expect(t.getSize(key), const Size.square(48));
      expect(t.getTopRight(key).dx, lessThanOrEqualTo(320 - 16));
      await t.tapAt(t.getTopRight(key) + const Offset(-2, 24));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('date-key-0')), findsOneWidget);
      await tap(t, const Key('date-field-3'));
      for (final n in '1223'.split('')) {
        await tap(t, Key('date-key-$n'));
      }
      await tap(t, const Key('date-keypad'));
      await tap(t, const Key('entry-plan'));
      await tap(t, '记为计划');
      await tap(t, '重复');
      await tap(t, '每月');
      expect(find.text('每月'), findsOneWidget);
      await tap(t, const Key('date-clock'));
      expect(find.text('12:23'), findsWidgets);
      await tap(t, const Key('entry-plan'));
      expect(find.text('每月'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.pump(const Duration(milliseconds: 600));
      expect(book.draft, same(prior));
      expect(find.byKey(const Key('key-完成')), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'custom day interval rejects zero and survives a draft and posting',
    (t) async {
      await start(t);
      final dynamic state = t.state(find.byType(Overview));
      final LedgerBook book = state.book;
      final before = book.plans.keys.toSet();
      await press(t, '12');
      await t.longPress(find.byKey(const Key('entry-date')));
      await t.pumpAndSettle();
      await tap(t, '记为计划');
      await tap(t, '重复');
      await t.ensureVisible(find.text('按天重复'));
      await t.pumpAndSettle();
      await tap(t, '按天重复');
      await tap(t, const Key('interval-0'));
      expect(find.text('请输入间隔天数'), findsOneWidget);
      await tap(t, const Key('interval-1'));
      await tap(t, const Key('interval-1'));
      await tap(t, '完成');
      expect(find.text('每 11 天'), findsOneWidget);
      await t.ensureVisible(find.text('完成').last);
      await t.pumpAndSettle();
      await tap(t, '完成');
      expect(find.text('计划 · 每 11 天'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(book.draft?['everyDays'], 11);
      await tap(t, '接着填');
      expect(find.text('计划 · 每 11 天'), findsOneWidget);
      await tap(t, const Key('key-保存计划'));
      final p = book.plans.values.singleWhere((e) => !before.contains(e.id));
      expect(p.everyDays, 11);
      expect(p.cycleLabel, '每 11 天');
      expect(p.occurrenceDay(2), p.day + 22);
      expect(t.takeException(), isNull);
    },
  );
}
