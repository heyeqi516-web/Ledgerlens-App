import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show Amount, Overview;
import 'package:ledger/storage.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'bills_test.dart' show by, hit, pop;
import 'overview_test.dart' show boot;
import 'posting_test.dart' show tap;

final _wallet = find.byKey(const PageStorageKey('classic-wallet'));
dynamic _owner(WidgetTester t) => t.state(find.byType(Overview));

Future<LedgerBook> _open(WidgetTester t) async {
  await boot(t, classic: true, size: const Size(360, 745));
  _owner(t).prefs['film'] = true;
  await tap(t, 4);
  return _owner(t).book as LedgerBook;
}

Future<void> _card(WidgetTester t, int index) async {
  await t.tapAt(t.getTopLeft(by('bank-$index')) + const Offset(60, 35));
  await t.pumpAndSettle();
}

Future<void> _openFilm(WidgetTester t, Account card) async {
  await t.timedDrag(
    by('peel-${card.id}'),
    const Offset(-233, -43),
    const Duration(milliseconds: 486),
  );
  await t.pumpAndSettle();
  expect(_owner(t).unveiled, contains(card.id));
}

Future<void> _scroll(WidgetTester t, double where) async {
  final body = find.descendant(of: _wallet, matching: find.byType(Scrollable));
  t.state<ScrollableState>(body.first).position.jumpTo(where);
  await t.pumpAndSettle();
}

void main() {
  setUp(() => setBookDay(sampleDay));

  testWidgets(
    'F31 F35 F52 balances use live rates while receipts, related totals and vouchers keep their posting dates',
    (t) async {
      final b = await _open(t);
      final card = b.card('支付宝')!;
      late Entry original;
      _owner(t).change(() {
        b.base = 'USD';
        b.rates['USD'] = const Quote(7200000, '2026-12-28', '首次报价');
        original = b.add(
          const Entry(0, '23:05', '联程车票', 7200, Kind.train, account: '支付宝'),
        );
        b.add(
          const Entry(0, '23:03', '联程车票', 3600, Kind.train, account: '支付宝'),
        );
        b.rates['USD'] = const Quote(8000000, '2026-12-29', '当前报价');
        b.touch();
      });
      await t.pumpAndSettle();
      final net = find
          .descendant(of: _wallet, matching: find.byType(Amount))
          .first;
      expect(t.widget<Amount>(net).unit, 'USD');
      expect(t.widget<Amount>(net).fen, b.position().net);
      expect(b.postedValue(original), 1000);
      expect(b.balance(card.id), 173460);
      await _card(t, 2);
      await _openFilm(t, card);
      expect(find.text(r'≈ $216.83'), findsOneWidget);
      // The interactive projection now precedes the monthly totals.
      await _scroll(t, 375);
      expect(find.text('¥3,673.50').hitTestable(), findsOneWidget);
      await _scroll(t, 1300);
      final voucher = find.byKey(ObjectKey(original));
      expect(
        find.descendant(of: voucher, matching: find.textContaining(r'$10.00')),
        findsOneWidget,
      );
      await hit(t, voucher);
      expect(find.text(r'$10.00'), findsWidgets);
      expect(find.textContaining(r'2 笔 · $15.00'), findsOneWidget);
      expect(find.text('按现价估算'), findsNothing);
      expect(find.text(r'$9.00'), findsNothing);
      expect(find.text('¥72.00'), findsWidgets);
      await pop(t);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F31 F33 F52 a non-tracking pass values its original monthly charges without the current quote',
    (t) async {
      final b = await _open(t);
      final card = b.card('美国区')!;
      _owner(t).change(() {
        b.rates['USD'] = const Quote(8000000, '2026-12-29', '当前报价');
        b.touch();
      });
      await t.pumpAndSettle();
      final native = b.cardActivity(card).spent;
      final posted = b.postedTotal(
        b
            .month(today)
            .where((e) => e.account == card.id && e.flow == Flow.expense),
      );
      expect(native, 7095);
      expect(posted, isNot(b.convert(native, card.unit)));
      expect(b.balance(card.id), 0);
      await _card(t, 5);
      final amount = '≈ −${cash(posted, b.base)}';
      expect(find.text(amount), findsNothing);
      await _openFilm(t, card);
      expect(find.text(amount), findsOneWidget);
      expect(find.text('≈ −¥567.60'), findsNothing);
      await hit(t, find.text('贴回膜'));
      expect(find.text(amount), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F33 F36 the masked bill preview, complete timeline and current principal agree after a balance adjustment',
    (t) async {
      final book = await _open(t);
      final card = book.card('支付宝')!;
      final end = dayOffset(DateTime(2027, 1, 31));
      final pending = book.billForecast(card, end);
      expect(pending.steps.single.entry.title, '中国移动话费');
      expect((pending.initial, pending.finalBalance), (184260, 178460));
      final all = book.forecast(card, end);
      expect(all.steps.last.entry.settlementId, 'huabei');
      expect((all.steps.length, all.finalBalance), (2, 96460));
      await _card(t, 2);
      expect(by('forecast-relative'), findsOneWidget);
      expect(by('forecast-curve'), findsNothing);
      expect(find.textContaining('2 笔计划'), findsOneWidget);
      expect(find.textContaining('1,784.60', findRichText: true), findsNothing);
      expect(find.textContaining('964.60', findRichText: true), findsNothing);
      await hit(t, by('forecast'));
      expect(find.text('计划收支'), findsOneWidget);
      expect(by('forecast-relative'), findsWidgets);
      expect(by('g-cash-curve'), findsNothing);
      expect(find.textContaining('964.60', findRichText: true), findsNothing);
      await pop(t);
      await _scroll(t, 0);
      await _openFilm(t, card);
      expect(by('forecast-relative'), findsNothing);
      expect(by('forecast-curve'), findsOneWidget);
      expect(find.textContaining('预计  ¥964.60'), findsOneWidget);
      expect(find.textContaining('1,784.60', findRichText: true), findsNothing);
      await _scroll(t, 442);
      expect(find.text('周期账单'), findsOneWidget);
      final due = find.text('截至下月底 · 1 笔');
      expect(due, findsOneWidget);
      await hit(t, due);
      expect(find.text('支付宝 · 周期账单'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(BottomSheet).last,
          matching: find.text('中国移动话费'),
        ),
        findsOneWidget,
      );
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('全部 3 笔'), findsNothing);
      expect(find.textContaining('黑胶 VIP 年付'), findsNothing);
      await hit(t, by('forecast'));
      expect(find.text('¥964.60'), findsWidgets);
      expect(by('g-cash-curve'), findsOneWidget);
      expect(by('cash-selected-plan'), findsOneWidget);
      await t.drag(by('g-cash-curve'), const Offset(-160, 0));
      await t.pumpAndSettle();
      expect(
        find.descendant(
          of: by('cash-selected-plan'),
          matching: find.textContaining('中国移动话费'),
        ),
        findsOneWidget,
      );
      await pop(t);
      await _scroll(t, 0);

      final expense = book.month(today).sum(Flow.expense);
      await hit(t, find.text('调余额'));
      for (final char in '100'.split('')) {
        await hit(t, by('amount-$char'));
      }
      await hit(t, find.text('完成'));
      expect(book.balance(card.id), 10000);
      expect(book.month(today).sum(Flow.expense), expense);
      expect(find.textContaining('最多差  ¥778.00'), findsOneWidget);
      expect(book.forecast(card, end).gap, 77800);
      await hit(t, find.text('贴回膜'));
      expect(find.textContaining('42.00', findRichText: true), findsNothing);
      expect(find.textContaining('778.00', findRichText: true), findsNothing);
      _owner(t).change(() => _owner(t).hidden = true);
      await t.pumpAndSettle();
      expect(by('forecast'), findsNothing);
      expect(by('peel-支付宝'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'masked forecast pixels cannot reveal the opening balance, even when the path crosses zero',
    (t) async {
      final b = await _open(t);
      final owner = _owner(t);
      await _card(t, 2);
      final a = b.usable[2];
      Future<List<int>> pixels() async {
        final plot = by('forecast-relative');
        final size = t.getSize(plot);
        final painter = t.widget<CustomPaint>(plot).painter!;
        return (await t.runAsync(() async {
          final record = ui.PictureRecorder();
          painter.paint(Canvas(record), size);
          final image = record.endRecording();
          final frame = await image.toImage(
            size.width.ceil(),
            size.height.ceil(),
          );
          image.dispose();
          final bytes = await frame.toByteData();
          frame.dispose();
          return bytes!.buffer.asUint8List();
        }))!;
      }

      final normal = await pixels();
      expect(normal.any((e) => e != 0), isTrue);
      owner.mutate(() => b.correct(a.id, 10000));
      await t.pumpAndSettle();
      expect(b.forecast(a, b.cardBillEnd).gap, 77800);
      expect(await pixels(), normal);
      await hit(t, by('forecast'));
      expect(find.text('最大缺口'), findsOneWidget);
      expect(find.textContaining('778.00', findRichText: true), findsNothing);
      expect(find.bySemanticsLabel(RegExp(r'778[.]00|100[.]00')), findsNothing);
      owner.change(() => owner.hidden = true);
      await t.pump();
      expect(by('forecast-relative'), findsNothing);
      expect(by('g-cash-curve'), findsNothing);
      expect(find.text('最大缺口'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F34 F35 F36 funding a shortage fixes that card as the recipient even when it is the current wallet selection',
    (t) async {
      final book = await _open(t);
      final card = book.card('Plasma 卡')!;
      final forecast = book.billForecast(
        card,
        dayOffset(DateTime(2027, 1, 31)),
      );
      expect(forecast.firstShortage, dayOffset(DateTime(2027, 1, 10)));
      expect((forecast.initial, forecast.gap), (6905, 12282));
      final net = book.position().net;
      await _card(t, 4);
      expect(find.textContaining('1月10日不足'), findsWidgets);
      expect(find.textContaining('122.82', findRichText: true), findsNothing);
      await _openFilm(t, card);
      expect(find.textContaining('122.82', findRichText: true), findsWidgets);
      await hit(t, by('forecast'));
      expect(find.text('最大缺口'), findsOneWidget);
      await hit(t, find.text('转入'));
      expect(
        find.descendant(of: by('into'), matching: find.text(card.name)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: by('from'), matching: find.text(card.name)),
        findsNothing,
      );
      await pop(t);
      expect(book.balance(card.id), 6905);
      expect(book.position().net, net);
      expect(book.draft, isNull);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F33 F37 the covered credit pass hides the aggregate, never duplicates a row and restores its mask on return',
    (t) async {
      final b = await _open(t);
      final bank = b.card('工行信用卡')!;
      final heading = find.textContaining('还欠 ');
      await _scroll(t, 571);
      expect(by('loan-row-工行信用卡'), findsNothing);
      expect(by('loan-row-huabei'), findsOneWidget);
      expect(find.textContaining('16,066', findRichText: true), findsNothing);
      expect(t.widget<Text>(heading.first).data, contains('••••'));
      await _scroll(t, 0);
      await _card(t, 1);
      await _openFilm(t, bank);
      await _card(t, 1);
      await _scroll(t, 571);
      expect(t.widget<Text>(heading.first).data, contains('16,066'));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      try {
        await t.pumpAndSettle();
        expect(t.widget<Text>(heading.first).data, contains('••••'));
        expect(find.textContaining('16,066', findRichText: true), findsNothing);
      } finally {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      }
      await t.pumpAndSettle();
      await hit(t, find.text('欠款'));
      expect(find.text('待还总额'), findsOneWidget);
      expect(find.textContaining('16,066', findRichText: true), findsWidgets);
      expect(find.textContaining('1月10日还 ¥820'), findsWidgets);
      expect(find.text('3月1日还清 · 62 天后'), findsOneWidget);
      final due = find.text('1月18日还款 · 20 天后');
      final available = find.text('可用 ¥18,074');
      expect(due, findsOneWidget);
      expect(available, findsOneWidget);
      expect(t.getCenter(available).dx, greaterThan(t.getCenter(due).dx));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F33 F37 global privacy also covers available credit, earnings and progress in loan rows',
    (t) async {
      await _open(t);
      final host = _owner(t);
      host.change(() => host.hidden = true);
      await t.pumpAndSettle();
      await _scroll(t, 553);
      await hit(t, find.text('欠款'));
      expect(find.text('信用卡欠款'), findsOneWidget);
      expect(find.text('1月18日还款 · 20 天后'), findsOneWidget);
      for (final amount in [
        '18,074',
        '1,926',
        '16,066',
        '1,640',
        '2,460',
        '9,320',
        '820',
        '40%',
      ]) {
        expect(find.textContaining(amount, findRichText: true), findsNothing);
        expect(
          find.bySemanticsLabel(RegExp(RegExp.escape(amount))),
          findsNothing,
        );
      }
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F37 fill all principal from the payment target, post once, reload, then undo',
    (t) async {
      final b = await _open(t);
      final loan = b.card('huabei')!;
      final old = b.position().net;
      final spent = b.month(today).sum(Flow.expense);
      await _scroll(t, 553);
      await hit(t, by('loan-row-huabei'));
      await hit(t, by('repay'));
      final full = find.descendant(
        of: by('payment-full'),
        matching: find.text('全额'),
      );
      expect(full, findsOneWidget);
      await hit(t, full);
      await hit(t, by('key-完成'));
      final item = b.records.values.singleWhere(
        (e) => e.settlementId == loan.id && e.day == 0,
      );
      expect((item.account, item.raw), ('支付宝', 164000));
      for (final copy in [b, Library.preview(Library.export(b))]) {
        final c = copy.card(loan.id)!;
        expect(copy.outstanding(c), 0);
        expect(copy.balance('支付宝'), 20260);
        expect(copy.position().net, old);
        expect(copy.month(today).sum(Flow.expense), spent);
        expect(
          copy.upcoming(0, 365).where((e) => e.settlementId == loan.id),
          isEmpty,
        );
      }
      await hit(t, by('loan-payment-${item.id}'));
      await hit(t, find.text('撤回这笔'));
      await hit(t, find.text('撤回这笔'));
      expect(b.balance('支付宝'), 184260);
      expect(b.outstanding(loan), 164000);
      expect(b.position().net, old);
      expect(b.month(today).sum(Flow.expense), spent);
      expect(t.takeException(), isNull);
    },
  );
}
