import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart';
import 'package:ledger/period.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;
import 'studio_harness.dart';

LedgerBook oldBook() {
  final b = LedgerBook.blank(demo: true)..budget = 20000;
  const missing = Entry(
    0,
    '11:12',
    '境外旧消费',
    0,
    Kind.coffee,
    unit: 'USD',
    account: '',
    nativeAmount: 1234,
    quoted: false,
  );
  b.add(missing, captureQuote: false);
  b.add(missing.copy(day: -36), captureQuote: false);
  b.add(missing.copy(day: 1, flow: Flow.planned), captureQuote: false);
  b.add(
    const Entry(0, '15:33', '当天零食', 500, Kind.food, account: ''),
    captureQuote: false,
  );
  b.add(
    const Entry(
      0,
      '13:05',
      '当天收入',
      2100,
      Kind.pay,
      flow: Flow.income,
      account: '',
    ),
    captureQuote: false,
  );
  return b;
}

void main() {
  setUp(() => setBookDay(sampleDay));
  const day = DaySpan(0, 0);

  test('F52 F57 old missing price does not become a zero day or a firm remaining budget', () {
    final b = oldBook();
    final stats = SpendingIndex(b.all);
    final now = stats.coverage(day);
    expect(now, (missing: 1, estimated: 0));
    expect(stats.coverage(day, flow: Flow.income).exact, isTrue);
    expect(stats.coverage(const DaySpan(1, 7)).exact, isTrue);
    expect(stats.coverage(const DaySpan(-36, 1)).missing, 2);
    expect(stats.coverage(const DaySpan(-35, -1)).missing, 0);
    expect(stats.sum(day, 0), 500);
    expect(stats.sum(day, 1), 2100);
    Json widget({bool hide = false}) =>
        desktopDigest(b, stats, {}, hidden: hide);
    final first = widget();
    expect(first['days']['2026-12-29'], {'paid': '待折合', 'income': '¥21.00'});
    expect(first['months']['2026-12'], {
      'paid': '待折合',
      'income': '¥21.00',
      'balance': '待折合',
    });
    expect(first['budgets'][first['budgetDates']['2026-12-29']], {
      'unavailable': true,
    });
    b.rates['USD'] = const Quote(5000000, '2026-12-29', 'test');
    b.touch();
    expect(
      widget(),
      first,
      reason: 'a new rate cannot rewrite the old receipt',
    );
    b.base = 'USD';
    final usd = stats.forBook(b);
    expect(usd.coverage(day), (missing: 0, estimated: 2));
    expect(usd.coverage(day, flow: Flow.expense), (missing: 0, estimated: 1));
    expect(usd.sum(day, 0), 1334);
    expect(usd.net(day), -914);
    expect(widget()['days']['2026-12-29'], {
      'paid': r'≈$13.34',
      'income': r'≈$4.20',
    });
    expect(widget()['months']['2026-12']['remaining'], r'≈$26.66');
    final masked = jsonEncode(widget(hide: true));
    for (final detail in ['待折合', '≈', '境外旧消费', '13.34', 'USD']) {
      expect(masked, isNot(contains(detail)));
    }
  });

  test('only income missing keeps an expense budget usable, including a non-today day', () {
    final b = LedgerBook.blank()..budget = 12000;
    b.add(
      const Entry(
        -1,
        '16:12',
        '旧收入',
        0,
        Kind.pay,
        account: '',
        flow: Flow.income,
        unit: 'JPY',
        nativeAmount: 1200,
        quoted: false,
      ),
      captureQuote: false,
    );
    final ix = SpendingIndex(b.all);
    expect(ix.coverage(Period.month.at(0), flow: Flow.expense).exact, isTrue);
    final digest = desktopDigest(b, ix, {
      'widget.show.personal': true,
    }, hidden: false);
    expect(digest['days']['2026-12-28']['income'], '待折合');
    final m = digest['months']['2026-12'];
    expect(m['remaining'], '¥120.00');
    expect(m['paid'], '¥0.00');
    expect(m['balance'], '待折合');
  });

  for (final g in [true, false]) {
    testWidgets(
      'F24 F28 F52 the price note points to affected entries and hides with the ledger (G=$g)',
      (t) async {
        if (g) {
          await bootStudio(t);
        } else {
          await boot(t, classic: true, size: const Size(390, 844));
        }
        final o = ownerOf(t), b = oldBook();
        o.change(() {
          o.book = b;
        });
        await t.pumpAndSettle();
        Finder inside(String key, String label) =>
            find.descendant(of: id(key), matching: find.text(label));
        expect(inside('budget-angle', '待折合'), findsOneWidget);
        expect(inside('summary-prices', '1 笔未折合'), findsOneWidget);
        await hit(t, 'drawer-grip');
        expect(id('summary-prices').hitTestable(), findsOneWidget);
        await hit(t, 'summary-prices');
        Finder listed(String name) => find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text(name),
        );
        expect(listed('境外旧消费'), findsOneWidget);
        expect(listed('当天零食'), findsNothing);
        expect(listed('当天收入'), findsNothing);
        await t.tap(listed('境外旧消费'));
        await t.pumpAndSettle();
        expect(find.text('编辑'), findsWidgets);
        expect(find.text(r'$12.34'), findsWidgets);
        await back(t);
        o.change(() {
          o.hidden = true;
        });
        await t.pumpAndSettle();
        expect(id('summary-prices'), findsNothing);
        expect(find.text('待折合'), findsNothing);
        o.change(() {
          o.hidden = false;
        });
        await t.pumpAndSettle();
        await go(t, 1);
        expect(find.textContaining('未折合'), findsWidgets);
        await go(t, 3);
        expect(find.textContaining(g ? '缺价' : '未折合'), findsWidgets);
        if (g) {
          expect(inside('g-value-0', '待折合'), findsOneWidget);
          expect(inside('g-value-2', '待折合'), findsOneWidget);
          expect(inside('g-value-1', '待折合'), findsNothing);
        } else {
          expect(inside('classic-budget', '待折合'), findsOneWidget);
          expect(find.textContaining('每天可用'), findsNothing);
          expect(inside('classic-summary', '待折合'), findsNWidgets(2));
        }
        o.change(() {
          o.hidden = true;
        });
        await t.pumpAndSettle();
        expect(find.text('待折合'), findsNothing);
        expect(find.textContaining('未折合'), findsNothing);
        expect(find.textContaining('缺价'), findsNothing);
        expect(t.takeException(), isNull);
      },
    );
  }
}
