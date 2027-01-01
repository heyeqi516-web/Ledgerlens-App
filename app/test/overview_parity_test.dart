import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart';
import 'package:ledger/period.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;
import 'bills_test.dart' show by, hit, pop;
import 'coverage_test.dart' show oldBook;

dynamic stateOf(WidgetTester t) => t.state(find.byType(Overview));

Future<void> holdSearch(WidgetTester t) async {
  await t.longPress(by('dock-search'));
  await t.pumpAndSettle();
}

void main() {
  setUp(() => setBookDay(sampleDay));
  Finder inside(String key, String label) =>
      find.descendant(of: by(key), matching: find.text(label));

  testWidgets(
    'weekly tile opens this ledger week at the report top, then returns to the drawer',
    (t) async {
      await boot(t, classic: true);
      final h = stateOf(t), book = h.book as LedgerBook;
      h.mutate(() => book.weekStart = DateTime.sunday);
      await t.pumpAndSettle();
      await hit(t, by('tab-3'));
      await hit(t, by('classic-prev'));
      await t.drag(
        find.byKey(const PageStorageKey('classic-report')),
        const Offset(0, -320),
      );
      await t.pumpAndSettle();
      expect(h.pages[3].offset, greaterThan(0));
      await hit(t, by('tab-0'));
      await hit(t, by('drawer-grip'));
      await hit(t, by('indicator-0'));
      final span = book.rangeFor(Period.week);
      expect(h.tab, 3);
      expect(h.window.span, span);
      expect(h.window.chosenPeriod, Period.week);
      expect(h.window.custom, isFalse);
      expect(h.window.flow, Flow.expense);
      expect(h.pages[3].offset, closeTo(0, .01));
      expect(find.text('本周支出'), findsWidgets);
      await pop(t);
      expect(h.tab, 0);
      expect(by('indicator-0').hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'repayment tile counts only outstanding obligations and respects card covers and privacy',
    (t) async {
      await boot(
        t,
        classic: true,
        night: true,
        size: const Size(320, 640),
        scale: 1.8,
      );
      final h = stateOf(t);
      final book = LedgerBook.blank(demo: true);
      final credit = Account('credit', '白金卡', -1250, type: AccountType.credit);
      book.accounts.addAll([
        credit,
        Account('old', '已还清', 0, type: AccountType.debt),
        Account(
          'car',
          '车贷',
          -30000,
          type: AccountType.installment,
          included: false,
        ),
        Account('loan', '应收', 5000, type: AccountType.loan),
        Account('pocket', '透支钱包', -9999),
      ]);
      h.change(() {
        h.book = book;
        h.prefs['film'] = true;
        h.prefs['indicator.0'] = 'debts';
      });
      await t.pumpAndSettle();
      await hit(t, by('drawer-grip'));
      expect(inside('indicator-0', '2 笔待还'), findsOneWidget);
      expect(inside('indicator-0', '••••'), findsOneWidget);
      h.change(() => h.unveiled.add(credit.id));
      await t.pumpAndSettle();
      expect(inside('indicator-0', '¥312.50'), findsOneWidget);
      expect(
        find.descendant(
          of: by('indicator-0'),
          matching: find.byType(LinearProgressIndicator),
        ),
        findsNothing,
      );
      await hit(t, by('indicator-0'));
      expect(find.text('待还总额'), findsOneWidget);
      expect(find.text('1 笔欠款 ¥300  ·  1 张信用卡 ¥12.50'), findsOneWidget);
      await pop(t);
      h.change(() => h.hidden = true);
      await t.pumpAndSettle();
      expect(inside('indicator-0', '••••'), findsOneWidget);
      expect(find.text('¥312.50'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'unpriced entries and accounts never become firm totals in the tile or chooser',
    (t) async {
      await boot(
        t,
        classic: true,
        night: true,
        size: const Size(320, 640),
        scale: 1.8,
      );
      final h = stateOf(t);
      final book = oldBook();
      book.accounts.add(Account('other', '境外账户', 200, unit: 'EUR'));
      h.change(() {
        h.book = book;
        h.prefs['indicator.1'] = 'balance';
      });
      await t.pumpAndSettle();
      await hit(t, by('drawer-grip'));
      for (final name in ['indicator-0', 'indicator-1']) {
        expect(inside(name, '待折合'), findsOneWidget);
      }
      await Scrollable.ensureVisible(
        t.element(by('indicator-0')),
        alignment: .4,
      );
      await t.pumpAndSettle();
      await t.longPress(by('indicator-0'));
      await t.pumpAndSettle();
      expect(inside('metric-week', '待折合'), findsOneWidget);
      expect(inside('metric-balance', '待折合'), findsOneWidget);
      expect(inside('metric-net', '待补报价'), findsOneWidget);
      expect(inside('metric-due', '待补报价'), findsOneWidget);
      h.change(() => h.hidden = true);
      await t.pumpAndSettle();
      for (final name in [
        'metric-week',
        'metric-balance',
        'metric-net',
        'metric-due',
      ]) {
        expect(inside(name, '••••'), findsOneWidget);
      }
      await pop(t);
      expect(t.takeException(), isNull);
    },
  );
  final actions = <String, Finder Function()>{
    '记支出': () => by('cat-food'),
    '记收入': () => by('cat-interest'),
    '转账': () => by('from'),
    '随手记': () => by('quick-manage'),
    '游戏充值': () => by('catalog-filter-二次元'),
    '周期账单': () => by('bill-auto'),
    '欠款': () => find.text('待还总额'),
    '问助手': () => by('assistant-query'),
    '全部设置': () => by('book-settings'),
  };
  for (final action in actions.entries) {
    testWidgets(
      'F45 F56 long press maps ${action.key} and preserves the short tap on search',
      (t) async {
        await boot(t, classic: true);
        final h = stateOf(t);
        final b = h.book as LedgerBook;
        final count = (b.records.length, b.plans.length);
        await holdSearch(t);
        expect(by('direct-actions'), findsOneWidget);
        for (final key in actions.keys) {
          expect(by('direct-$key'), findsOneWidget);
        }
        expect(by('direct-clear'), findsNothing);
        expect(find.text('记一笔支出'), findsOneWidget);
        expect(find.text('记一笔收入'), findsOneWidget);
        expect(find.text('账户之间转账'), findsOneWidget);
        await hit(t, by('direct-${action.key}'));
        expect(h.prefs['favorite'], action.key);
        await hit(t, by('dock-search'));
        expect(by('global-query'), findsOneWidget);
        await pop(t);
        await holdSearch(t);
        expect(action.value(), findsWidgets);
        expect((b.records.length, b.plans.length), count);
        await pop(t);
        expect(by('deck'), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'F55 F56 cancel the shortcut chooser on a dark small phone, reset via settings',
    (t) async {
      await boot(
        t,
        classic: true,
        night: true,
        scale: 1.8,
        size: const Size(320, 640),
      );
      final h = stateOf(t);
      await holdSearch(t);
      await hit(t, by('receipt-close'));
      expect(h.prefs['favorite'], isNull);
      await holdSearch(t);
      await hit(t, by('direct-全部设置'));
      expect(h.prefs['favorite'], '全部设置');
      await holdSearch(t);
      await hit(t, by('book-settings'));
      await hit(t, by('search-hold-action'));
      expect(
        find.descendant(
          of: by('direct-全部设置'),
          matching: find.byIcon(Icons.check_rounded),
        ),
        findsOneWidget,
      );
      await hit(t, by('direct-clear'));
      expect(h.prefs['favorite'], '');
      expect(find.text('未设置'), findsWidgets);
      await pop(t);
      await pop(t);
      await holdSearch(t);
      expect(by('direct-actions'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  for (final look in [2, 3, 4, 1]) {
    testWidgets(
      'F55 F56 classic dock style $look accepts both swipe directions and exposes a separate search',
      (t) async {
        await boot(t, classic: true, size: const Size(360, 720));
        final h = stateOf(t);
        h.change(() => h.prefs['dock'] = look);
        await t.pumpAndSettle();
        Future<void> sweep(int from, int to) async {
          final start = t.getCenter(by('tab-$from'));
          final end = t.getCenter(by('tab-$to'));
          await t.timedDragFrom(
            start,
            end - start,
            const Duration(milliseconds: 430),
          );
          await t.pumpAndSettle();
          expect(h.tab, to);
        }

        await sweep(0, 4);
        await sweep(4, 1);
        await sweep(1, 0);
        await holdSearch(t);
        expect(by('direct-actions'), findsOneWidget);
        await pop(t);
        expect(h.tab, 0);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'F03 F05 a visible card chooser reacts to concealment and keeps the two roles distinct',
    (t) async {
      await boot(t, classic: true, scale: 1.8, size: const Size(320, 640));
      final h = stateOf(t);
      await hit(t, by('drawer-grip'));
      final left = by('indicator-0');
      await Scrollable.ensureVisible(t.element(left), alignment: .4);
      await t.pumpAndSettle();
      await t.longPress(left);
      await t.pumpAndSettle();
      expect(find.text('左边小卡'), findsOneWidget);
      expect(inside('metric-net', '对调'), findsOneWidget);
      expect(find.text('¥10,053.60'), findsWidgets);
      h.change(() => h.hidden = true);
      await t.pumpAndSettle();
      expect(find.text('¥10,053.60'), findsNothing);
      expect(
        find.descendant(of: by('metric-net'), matching: find.text('••••')),
        findsOneWidget,
      );
      await hit(t, by('metric-net'));
      expect(h.prefs['indicator.0'], 'net');
      expect(h.prefs['indicator.1'], 'week');
      expect(
        find.descendant(of: left, matching: find.text('账单缺口')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: by('indicator-1'), matching: find.text('本周支出')),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    },
  );
}
