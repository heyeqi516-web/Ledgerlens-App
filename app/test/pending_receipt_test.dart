import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'bills_test.dart' show by, hit, pop;
import 'overview_test.dart' show boot;

dynamic _host(WidgetTester t) => t.state(find.byType(Overview));

Future<LedgerBook> _open(WidgetTester t, int day, {bool narrow = false}) async {
  await boot(
    t,
    classic: true,
    night: narrow,
    size: narrow ? const Size(320, 690) : const Size(360, 745),
    scale: narrow ? 1.6 : 1,
  );
  _host(t).settle(day);
  await t.pumpAndSettle();
  return _host(t).book as LedgerBook;
}

Finder _inSheet(Finder f) => find.descendant(of: by('day-sheet'), matching: f);
Amount _face(WidgetTester t, int day) =>
    t.widget<Amount>(by('ticket-value-$day'));

void main() {
  setUp(() => setBookDay(sampleDay));

  testWidgets(
    'two bills on Feb 1 open the selected day without a zero total or a composer',
    (t) async {
      final book = await _open(t, 34);
      final before = book.records.length;
      expect(find.text('中国电信宽带 等 2 项'), findsOneWidget);
      expect(find.textContaining('周一 · 待扣'), findsOneWidget);
      expect(_face(t, 34).fen, 16000);
      await hit(t, by('deck'));
      expect(_inSheet(find.text('待记账 2 笔')), findsOneWidget);
      expect(_inSheet(find.text('周期账单')), findsOneWidget);
      expect(_inSheet(find.text('¥102.00')), findsOneWidget);
      expect(_inSheet(find.text('¥58.00')), findsOneWidget);
      expect(_inSheet(find.text('记一笔')), findsNothing);
      expect(_inSheet(find.textContaining('¥0.00')), findsNothing);
      await hit(t, _inSheet(find.text('中国电信宽带')));
      expect(by('day-sheet'), findsNothing);
      expect(find.text('2月1日  周一'), findsOneWidget);
      expect(find.textContaining('下次扣款 1月1日'), findsOneWidget);
      await pop(t);
      expect(by('day-sheet'), findsNothing);
      expect(_face(t, 34).fen, 16000);
      expect(book.records.length, before);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'later preview applies only the next due occurrence once, supports undo and skip',
    (t) async {
      final book = await _open(t, 34);
      final p = book.plans.values.singleWhere((e) => e.title == '中国电信宽带');
      final jan = book.nextDue(p)!;
      final feb = book.occurrences(p, 34, 34).single;
      final before = book.records.length;
      await hit(t, by('deck'));
      await hit(t, _inSheet(find.text(p.title)));
      await t.tap(by('confirm-due'));
      await t.pump();
      await t.tap(by('confirm-due'));
      await t.pumpAndSettle();
      expect(book.linked.containsKey(jan.occurrenceKey), isTrue);
      expect(book.linked.containsKey(feb.occurrenceKey), isFalse);
      expect(book.records.length, before + 1);
      expect(book.nextDue(p)!.day, 34);
      expect(find.textContaining('下次扣款 2月1日'), findsOneWidget);
      expect(find.text('撤销'), findsNothing);
      await t.pump(const Duration(milliseconds: 450));
      await hit(t, find.text('撤销已扣'));
      expect(book.records.length, before);
      expect(book.nextDue(p)!.day, 3);
      expect(find.textContaining('下次扣款 1月1日'), findsOneWidget);
      await hit(t, find.text('跳过本期'));
      expect(book.pausedAuto, contains(jan.occurrenceKey));
      expect(book.pausedAuto, isNot(contains(feb.occurrenceKey)));
      expect(book.records.length, before);
      await hit(t, find.text('撤销'));
      expect(book.nextDue(p)!.day, 3);
      expect(find.text('2月1日  周一'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Feb 28 merges native prices at the current quote and rounds the sum once',
    (t) async {
      final book = await _open(t, 61);
      expect(find.text('ChatGPT Plus 等 3 项'), findsOneWidget);
      expect(find.text(r'$41.98'), findsOneWidget);
      expect(_face(t, 61).fen, 28091);
      await hit(t, by('deck'));
      expect(_inSheet(find.text('待记账 3 笔')), findsOneWidget);
      for (final price in const [r'$19.99', r'$11.99', r'$10.00']) {
        expect(_inSheet(find.text(price)), findsOneWidget);
      }
      await pop(t);
      _host(t).mutate(() {
        book.rates.remove('USD');
      });
      await t.pumpAndSettle();
      final native = _face(t, 61);
      expect((native.unit, native.fen), ('USD', 4198));
      expect(find.text('未折合'), findsWidgets);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'short drag returns and full tear opens a scheduled detail in private mode',
    (t) async {
      final book = await _open(t, 61, narrow: true);
      final before = book.records.length;
      final host = _host(t);
      host.change(() {
        host.hidden = true;
      });
      await t.pumpAndSettle();
      expect(_face(t, 61).hidden, isTrue);
      expect(find.text(r'$41.98'), findsNothing);
      await hit(t, by('deck'));
      expect(_inSheet(find.text(r'$19.99')), findsNothing);
      final stub = by('tear-61-07:00-ChatGPT Plus');
      await t.drag(stub, const Offset(26, 0));
      await t.pumpAndSettle();
      expect(by('day-sheet'), findsOneWidget);
      await t.drag(stub, const Offset(134, 0));
      await t.pumpAndSettle();
      expect(by('day-sheet'), findsNothing);
      expect(find.text('2月28日  周日'), findsOneWidget);
      expect(find.textContaining(r'$19.99'), findsNothing);
      expect(find.textContaining('133.77'), findsNothing);
      expect(book.records.length, before);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'posted and future receipts stay in separate sections and totals',
    (t) async {
      final book = await _open(t, 34);
      _host(t).change(() {
        book.add(
          const Entry(34, '07:42', '早餐', 1234, Kind.food, account: '支付宝'),
        );
        book.add(
          const Entry(
            34,
            '10:42',
            '待收补贴',
            25000,
            Kind.food,
            flow: Flow.planned,
            plannedFlow: Flow.income,
            account: '支付宝',
          ),
        );
      });
      await t.pumpAndSettle();
      expect(_face(t, 34).fen, 1234);
      await hit(t, by('deck'));
      expect(_inSheet(find.text('已记账 1 笔 · 待记账 3 笔')), findsOneWidget);
      for (final label in const ['已记账', '周期账单', '待收账单', '早餐', '待收补贴', '记一笔']) {
        expect(_inSheet(find.text(label)), findsOneWidget);
      }
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'one future foreign charge shows the current price and opens without a sheet',
    (t) async {
      await _open(t, 8);
      expect(_face(t, 8).fen, 9362);
      expect(
        find.descendant(of: by('deck'), matching: find.text(r'$13.99')),
        findsOneWidget,
      );
      await hit(t, by('deck'));
      expect(by('day-sheet'), findsNothing);
      expect(find.text('1月6日  周三'), findsOneWidget);
      expect(find.textContaining('下次扣款 1月6日'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'pending mixed directions and currencies never add income or a transfer to spend',
    (t) async {
      final book = await _open(t, 34);
      _host(t).change(() {
        book.add(
          const Entry(
            34,
            '08:20',
            '定时转账',
            60000,
            Kind.food,
            account: '支付宝',
            to: '微信',
            flow: Flow.planned,
            plannedFlow: Flow.transfer,
          ),
        );
        book.add(
          const Entry(
            34,
            '08:21',
            '定时收入',
            40000,
            Kind.food,
            account: '支付宝',
            flow: Flow.planned,
            plannedFlow: Flow.income,
          ),
        );
        // A stale historical amount cannot override the live FX quote.
        book.add(
          const Entry(
            34,
            '08:22',
            '外币账单',
            4000,
            Kind.cloud,
            account: '美国区',
            unit: 'USD',
            nativeAmount: 2000,
            flow: Flow.planned,
          ),
        );
      });
      await t.pumpAndSettle();
      expect(find.text('外币账单 等 5 项'), findsOneWidget);
      expect(find.text('待扣 3 笔'), findsOneWidget);
      expect(_face(t, 34).fen, 29383);
      await hit(t, by('deck'));
      for (final section in ['待记账 5 笔', '周期账单', '待收账单', '待转账']) {
        expect(_inSheet(find.text(section)), findsOneWidget);
      }
      expect(_inSheet(find.text('+¥400.00')), findsOneWidget);
      await pop(t);
      _host(t).mutate(() {
        book.rates['USD'] = const Quote(1000000, '2026-12-29', 'test');
      });
      await t.pumpAndSettle();
      expect(find.text('中国电信宽带 等 5 项'), findsOneWidget);
      expect(_face(t, 34).fen, 18000);
      _host(t).mutate(() {
        book.rates.remove('USD');
      });
      await t.pumpAndSettle();
      expect(_face(t, 34).fen, 16000);
      expect(find.text('1 笔未折合'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'an unsettled loan on Jan 10 never hides the single subscription or intercepts a tap',
    (t) async {
      final book = await _open(t, 12);
      expect(book.on(12).pending.length, 2);
      expect(_face(t, 12).fen, 83638);
      expect(
        find.descendant(of: by('deck'), matching: find.text('Claude Max 5x')),
        findsOneWidget,
      );
      await hit(t, by('deck'));
      expect(by('day-sheet'), findsNothing);
      expect(find.text('1月10日  周日'), findsOneWidget);
      expect(find.textContaining('下次扣款 1月10日'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'a small drag moves the receipt but keeps the same price widget until the selected day changes',
    (t) async {
      await _open(t, 34);
      final price = _face(t, 34);
      final key = by('ticket-value-34');
      final before = t.getCenter(key);
      final gesture = await t.startGesture(t.getCenter(by('deck')));
      await gesture.moveBy(const Offset(-23, 0));
      await t.pump(const Duration(milliseconds: 32));
      await gesture.moveBy(const Offset(-7, 0));
      await t.pump(const Duration(milliseconds: 16));
      expect(t.getCenter(key).dx, lessThan(before.dx));
      expect(_face(t, 34), same(price));
      await gesture.cancel();
      await t.pumpAndSettle();
      expect(t.getCenter(key).dx, closeTo(before.dx, .1));
      expect(t.takeException(), isNull);
    },
  );
}
