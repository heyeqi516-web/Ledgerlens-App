import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show Amount, Ledger, Overview, device;
import 'package:ledger/period.dart' show stamp;
import 'package:ledger/storage.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'bills_test.dart' show by, hit, pop;
import 'pass_test.dart' show setField, showAndTap;
import 'posting_test.dart' show press, tap;

// Use a separate on-disk personal ledger for each journey. Only the platform
// channel is replaced. UI mutations have to schedule their own writes.
Future<Library> _empty(WidgetTester t) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(375, 790);
  t.view.padding = const FakeViewPadding(top: 28, bottom: 16);
  final bridge = t.binding.defaultBinaryMessenger;
  bridge.setMockMethodCallHandler(device, (call) async => null);
  final root = (await t.runAsync(
    () => Directory.systemTemp.createTemp('ledger-journey-'),
  ))!;
  addTearDown(() async {
    bridge.setMockMethodCallHandler(device, null);
    t.view.reset();
    setBookDay(sampleDay);
    // An assertion can interrupt a Windows write before _close drains it.
    for (int retry = 0; await root.exists(); retry++) {
      try {
        await root.delete(recursive: true);
        break;
      } on PathAccessException {
        if (retry >= 3) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  });
  final library = Library(root);
  await t.runAsync(() => library.open(target: false));
  expect(library.demo, isFalse);
  expect(library.book.accounts, isEmpty);
  expect(library.book.records, isEmpty);
  await t.pumpWidget(Ledger(library: library));
  await t.pumpAndSettle();
  expect(by('use-personal'), findsNothing);
  return library;
}

Future<void> _close(WidgetTester t, Library lib) async {
  await t.pumpWidget(const SizedBox.shrink());
  await t.pumpAndSettle();
  // Real I/O completions enqueue continuations on the widget test's clock.
  // Drain the production queue without calling save() from the test.
  var written = false;
  lib.flush().then((_) => written = true);
  for (int n = 0; !written && n < 400; n++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await t.pump();
  }
  expect(written, isTrue, reason: 'Saving the personal ledger did not finish');
  expect(lib.failed, isFalse, reason: lib.problem);
  expect(t.takeException(), isNull);
}

Future<Library> _restart(WidgetTester t, Library prior) async {
  final expected = Library.export(prior.book);
  await _close(t, prior);
  final reopened = Library(prior.root);
  await t.runAsync(() => reopened.open());
  expect(reopened.demo, isFalse);
  expect(Library.export(reopened.book), expected);
  await t.pumpWidget(Ledger(library: reopened));
  await t.pumpAndSettle();
  return reopened;
}

Future<void> _compose(WidgetTester t) async {
  await hit(t, find.byIcon(Icons.add_rounded).first);
  expect(by('merchant'), findsOneWidget);
}

Future<void> _card(
  WidgetTester t,
  String name,
  String amount, {
  String currency = 'CNY',
  bool fromPicker = false,
}) async {
  await hit(
    t,
    fromPicker ? find.text('添加账户') : find.byIcon(Icons.add_rounded).first,
  );
  await setField(t, 'bank-name', name);
  if (currency != 'CNY') await showAndTap(t, Key('bank-money-$currency'));
  if (amount != '0') {
    await showAndTap(t, const Key('card-balance'));
    for (final c in amount.split('')) {
      await tap(t, Key('amount-$c'));
    }
    await tap(t, '完成');
  }
  await showAndTap(t, const Key('card-save'));
  expect(by('card-save'), findsNothing);
}

void _amount(WidgetTester t, Finder within, int value) {
  final finder = find
      .descendant(of: within, matching: find.byType(Amount))
      .first;
  final shown = t.widget<Amount>(finder);
  expect(
    (shown.sign, shown.fen, shown.unit, shown.hidden),
    (value < 0 ? '−' : '', value.abs(), 'CNY', false),
  );
  expect(
    find.descendant(
      of: finder,
      matching: find.textContaining(
        rawUnits(value.abs(), 2, group: true),
        findRichText: true,
      ),
    ),
    findsOneWidget,
  );
}

Future<void> _totals(
  WidgetTester t,
  LedgerBook book, {
  required int paid,
  required int received,
  required int net,
  required int lines,
  required int cards,
}) async {
  expect(book.records.length, lines);
  expect(
    (
      book.all.sum(Flow.expense),
      book.all.sum(Flow.income),
      book.position().net,
    ),
    (paid, received, net),
  );
  await tap(t, 0);
  final home = find
      .ancestor(
        of: find.text('${today.month}月支出'),
        matching: find.byType(Column),
      )
      .first;
  _amount(t, home, paid);
  final posted = book.records.values
      .where((e) => !e.transfer && !e.correction)
      .length;
  expect(
    find.descendant(of: home, matching: find.text('$posted 笔')),
    findsOneWidget,
  );
  if (received > 0) {
    expect(find.text('+${cash(received, 'CNY')}'), findsWidgets);
  }
  await tap(t, 3);
  _amount(t, by('classic-total'), paid);
  expect(
    find.descendant(
      of: by('classic-counter-flow'),
      matching: find.text(cash(received, 'CNY')),
    ),
    findsOneWidget,
  );
  await tap(t, 4);
  expect(find.text('$cards 个账户'), findsOneWidget);
  _amount(t, find.byKey(const PageStorageKey('classic-wallet')), net);
  await tap(t, 0);
  expect(t.takeException(), isNull);
}

Future<void> _openReceipt(WidgetTester t, [Entry? e]) async {
  await hit(t, by('deck'));
  if (e != null) {
    await hit(t, by('tear-${e.day}-${e.time}-${e.title}'));
  }
  expect(find.text('再记一笔'), findsOneWidget);
}

Future<void> _delete(WidgetTester t) async {
  await hit(t, find.byIcon(Icons.delete_outline_rounded));
  await hit(t, by('confirm-remove-entry'));
}

Future<void> _enterPanel(WidgetTester t, Finder target, String value) async {
  await hit(t, target);
  for (final digit in value.split('')) {
    await hit(t, by('key-$digit'));
  }
  await hit(t, find.text('保存'));
}

void main() {
  testWidgets(
    'F31 F32 the first-account prompt keeps earlier unbound spending out of the opening balance on disk',
    (t) async {
      var lib = await _empty(t);
      await _compose(t);
      await tap(t, const Key('cat-food'));
      await press(t, '12.50');
      await tap(t, const Key('key-完成'));
      final original = lib.book.records.values.single.id;
      await tap(t, 4);
      expect(find.text('记一笔欠款'), findsOneWidget);
      await hit(t, find.text('添加第一个账户'));
      await setField(t, 'bank-name', '生活费');
      await showAndTap(t, const Key('card-balance'));
      for (final key in ['5', '0', '0']) {
        await tap(t, Key('amount-$key'));
      }
      await tap(t, '完成');
      await showAndTap(t, const Key('card-save'));
      final id = lib.book.usable.single.id;
      expect(lib.book.balance(id), 50000);
      lib = await _restart(t, lib);
      expect(lib.book.records[original]!.account, isEmpty);
      expect(lib.book.balance(id), 50000);
      await _totals(
        t,
        lib.book,
        paid: 1250,
        received: 0,
        net: 50000,
        lines: 1,
        cards: 1,
      );
      await _close(t, lib);
    },
  );

  testWidgets(
    'F08 F12 unbound continuous posting updates all tabs and survives a real restart',
    (t) async {
      var lib = await _empty(t);
      await _compose(t);
      expect(find.text('无账户'), findsOneWidget);
      await tap(t, const Key('cat-food'));
      await press(t, '12.35');
      await tap(t, const Key('key-再记'));
      expect(lib.book.records.values.single.fen, 1235);
      await tap(t, const Key('cat-coffee'));
      await press(t, '7.65');
      await tap(t, const Key('key-再记'));
      expect(lib.book.on(0).sum(Flow.expense), 2000);
      await tap(t, '收入');
      await tap(t, const Key('cat-interest'));
      await press(t, '60.8');
      await tap(t, const Key('key-完成'));
      expect(by('merchant'), findsNothing);
      expect(lib.book.records.values.every((e) => e.account.isEmpty), isTrue);
      expect(lib.book.draft, isNull);
      await _totals(
        t,
        lib.book,
        paid: 2000,
        received: 6080,
        net: 0,
        lines: 3,
        cards: 0,
      );
      lib = await _restart(t, lib);
      await _totals(
        t,
        lib.book,
        paid: 2000,
        received: 6080,
        net: 0,
        lines: 3,
        cards: 0,
      );
      await _close(t, lib);
    },
  );

  testWidgets(
    'F31 F14 archived card keeps its history and net, restore before changing or deleting an old payment',
    (t) async {
      var lib = await _empty(t);
      await tap(t, 4);
      await _card(t, '日常卡', '200');
      final cardId = lib.book.accounts.single.id;
      await tap(t, 0);
      await _compose(t);
      expect(find.text('日常卡'), findsOneWidget);
      await press(t, '12.34');
      await tap(t, const Key('key-完成'));
      final id = lib.book.records.values.single.id;
      expect(lib.book.balance(cardId), 18766);
      await tap(t, 4);
      await showAndTap(t, '编辑');
      await showAndTap(t, '归档账户');
      await tap(t, '归档');
      expect(lib.book.card(cardId)!.archived, isTrue);
      await _totals(
        t,
        lib.book,
        paid: 1234,
        received: 0,
        net: 18766,
        lines: 1,
        cards: 0,
      );
      lib = await _restart(t, lib);
      final b = lib.book;
      expect(b.card(cardId)!.archived, isTrue);
      await _compose(t);
      await tap(t, const Key('entry-account'));
      expect(by('choose-account-$cardId'), findsNothing);
      await pop(t);
      await pop(t);
      await _openReceipt(t);
      await hit(t, find.byKey(const Key('bill-edit')));
      await press(t, '9');
      await tap(t, const Key('key-完成'));
      expect(find.text('请先恢复归档账户或更换账户'), findsOneWidget);
      expect((b.records[id]!.fen, b.balance(cardId)), (1234, 18766));
      await pop(t);
      await pop(t);
      await tap(t, 4);
      await hit(t, find.text('0 个账户'));
      await hit(t, find.text('日常卡'));
      await hit(t, find.text('恢复账户'));
      await pop(t);
      expect(b.card(cardId)!.archived, isFalse);
      await tap(t, 0);
      await _openReceipt(t);
      await hit(t, find.byKey(const Key('bill-edit')));
      await press(t, '9');
      await tap(t, const Key('key-完成'));
      expect((b.records[id]!.fen, b.balance(cardId)), (900, 19100));
      await _delete(t);
      expect(b.records, isEmpty);
      expect(b.balance(cardId), 20000);
      await tap(t, '撤销');
      expect((b.records[id]!.fen, b.balance(cardId)), (900, 19100));
      expect(by('deck'), findsOneWidget);
      await _totals(
        t,
        b,
        paid: 900,
        received: 0,
        net: 19100,
        lines: 1,
        cards: 1,
      );
      await _openReceipt(t);
      await _delete(t);
      lib = await _restart(t, lib);
      await _totals(
        t,
        lib.book,
        paid: 0,
        received: 0,
        net: 20000,
        lines: 0,
        cards: 1,
      );
      expect(lib.book.balance(cardId), 20000);
      await _close(t, lib);
    },
  );

  testWidgets(
    'F34 F35 custom cross-rate, fee, edit, undo, deletion and restart reconcile both balances',
    (t) async {
      var lib = await _empty(t);
      await tap(t, 4);
      await _card(t, '转出卡', '200');
      await _card(t, '接收卡', '0', currency: 'USD');
      final source = lib.book.accounts.first.id;
      final target = lib.book.accounts.last.id;
      expect(lib.book.card(target)!.unit, 'USD');
      await tap(t, 0);
      await hit(t, by('dock-search'));
      await t.enterText(by('global-query'), '汇率与币价');
      await t.pumpAndSettle();
      await hit(t, by('action-汇率与币价'));
      await hit(t, by('price-USD'));
      await hit(t, by('price-key-7'));
      await hit(t, by('price-save'));
      expect(lib.book.rate('USD'), 7000000);
      await pop(t);
      await tap(t, 0);
      await _compose(t);
      await tap(t, '转账');
      await tap(t, const Key('into'));
      expect(by('choose-account-$source'), findsOneWidget);
      expect(by('choose-account-'), findsNothing);
      await hit(t, by('choose-account-$target'));
      await press(t, '70');
      expect(find.text('转账手续费'), findsNothing);
      expect(find.textContaining('实际到账'), findsNothing);
      await t.longPress(find.byKey(const Key('transfer-direction')));
      await t.pumpAndSettle();
      await _enterPanel(t, find.textContaining('实际到账'), '10.25');
      await _enterPanel(t, find.text('转账手续费'), '0.35');
      await tap(t, const Key('key-完成'));
      final transfer = lib.book.records.values.singleWhere((e) => e.transfer);
      final fee = lib.book.feeOf(transfer)!;
      void reconciled(int sent, int arrived, int charge) {
        final b = lib.book;
        final payment = b.records[transfer.id]!;
        expect(b.records.length, 2);
        expect(
          (payment.account, payment.to, payment.raw, payment.received),
          (source, target, sent, arrived),
        );
        final cost = b.feeOf(payment)!;
        expect(
          (cost.id, cost.account, cost.fen, cost.flow),
          (fee.id, source, charge, Flow.expense),
        );
        expect(
          (b.balance(source), b.balance(target)),
          (20000 - sent - charge, arrived),
        );
        expect(b.position().net, 20000 - sent - charge + arrived * 7);
        expect(
          (b.on(0).sum(Flow.expense), b.on(0).sum(Flow.income)),
          (charge, 0),
        );
      }

      reconciled(7000, 1025, 35);
      await _totals(
        t,
        lib.book,
        paid: 35,
        received: 0,
        net: 20140,
        lines: 2,
        cards: 2,
      );
      lib = await _restart(t, lib);
      reconciled(7000, 1025, 35);
      await _openReceipt(t, lib.book.records[transfer.id]!);
      expect(find.text('成交汇率'), findsOneWidget);
      expect(find.text(r'$10.25'), findsOneWidget);
      expect(find.text('¥0.35'), findsOneWidget);
      await hit(t, find.byKey(const Key('bill-edit')));
      await press(t, '80');
      await _enterPanel(t, find.textContaining('实际到账'), '11.50');
      await _enterPanel(t, find.text('手续费 ¥0.35'), '0.50');
      await tap(t, const Key('key-完成'));
      reconciled(8000, 1150, 50);
      await tap(t, '撤销');
      reconciled(7000, 1025, 35);
      expect(find.text(r'$10.25'), findsOneWidget);
      await _delete(t);
      expect(lib.book.records, isEmpty);
      expect((lib.book.balance(source), lib.book.balance(target)), (20000, 0));
      await tap(t, '撤销');
      reconciled(7000, 1025, 35);
      await pop(t);
      lib = await _restart(t, lib);
      reconciled(7000, 1025, 35);
      await _openReceipt(t, lib.book.records[transfer.id]!);
      await _delete(t);
      await pop(t);
      lib = await _restart(t, lib);
      await _totals(
        t,
        lib.book,
        paid: 0,
        received: 0,
        net: 20000,
        lines: 0,
        cards: 2,
      );
      expect(lib.book.balance(target), 0);
      await _close(t, lib);
    },
  );

  testWidgets(
    'F08 F14 last-month expense found in search is repeated today, edited and deleted without touching the copy',
    (t) async {
      var lib = await _empty(t);
      await tap(t, 4);
      await _card(t, '备用金', '100');
      final card = lib.book.accounts.single.id;
      await tap(t, 0);
      await _compose(t);
      await press(t, '8.25');
      await tap(t, const Key('entry-date'));
      await tap(t, const Key('date-keypad'));
      await tap(t, const Key('date-field-0'));
      final lastMonth = DateTime(today.year, today.month, 0);
      final date = stamp(lastMonth).replaceAll('-', '');
      for (final c in '${date}1640'.split('')) {
        await tap(t, Key('date-key-$c'));
      }
      await tap(t, const Key('date-confirm'));
      await tap(t, const Key('entry-note'));
      await t.enterText(find.byType(TextFormField).last, '周末书市');
      await t.pumpAndSettle();
      await tap(t, '完成');
      await tap(t, const Key('key-完成'));
      final original = lib.book.records.values.single;
      expect(
        (original.time, original.day, original.account),
        ('16:40', dayOffset(lastMonth), card),
      );
      expect(lib.book.on(0), isEmpty);
      expect(lib.book.balance(card), 9175);
      await tap(t, 3);
      _amount(t, by('classic-total'), 0);
      await hit(t, by('classic-prev'));
      _amount(t, by('classic-total'), 825);
      await tap(t, 0);
      await hit(t, by('dock-search'));
      await setField(t, 'global-query', '周末书市');
      expect(find.textContaining('1 笔 · 支出 ¥8.25'), findsOneWidget);
      await hit(t, by('hit-${original.id}'));
      await hit(t, find.text('再记一笔'));
      await press(t, '6');
      await tap(t, const Key('key-完成'));
      expect(lib.book.records.length, 2);
      final copy = lib.book.on(0).single;
      expect((copy.fen, copy.note, copy.account), (600, original.note, card));
      expect(copy.id, isNot(original.id));
      expect(lib.book.balance(card), 8575);
      await hit(t, find.text('编辑'));
      await press(t, '9.30');
      await tap(t, const Key('key-完成'));
      expect(
        (lib.book.records[original.id]!.fen, lib.book.balance(card)),
        (930, 8470),
      );
      await pop(t);
      expect(find.textContaining('2 笔 · 支出 ¥15.30'), findsOneWidget);
      await pop(t);
      await tap(t, 3);
      _amount(t, by('classic-total'), 930);
      await hit(t, by('classic-next'));
      _amount(t, by('classic-total'), 600);
      lib = await _restart(t, lib);
      await hit(t, by('dock-search'));
      await setField(t, 'global-query', '周末书市');
      await hit(t, by('hit-${original.id}'));
      await hit(t, find.byIcon(Icons.delete_outline_rounded));
      await hit(t, find.text('保留'));
      expect(lib.book.records.length, 2);
      await _delete(t);
      expect(by('hit-${original.id}'), findsNothing);
      expect(by('hit-${copy.id}'), findsOneWidget);
      expect(find.textContaining('1 笔 · 支出 ¥6.00'), findsOneWidget);
      expect(lib.book.records.values.single.id, copy.id);
      await pop(t);
      await _totals(
        t,
        lib.book,
        paid: 600,
        received: 0,
        net: 9400,
        lines: 1,
        cards: 1,
      );
      await tap(t, 3);
      await hit(t, by('classic-prev'));
      _amount(t, by('classic-total'), 0);
      await _close(t, lib);
    },
  );

  testWidgets(
    'F34 incomplete transfer cannot post and a new recipient gets exactly the debited amount',
    (t) async {
      var lib = await _empty(t);
      await tap(t, 4);
      await _card(t, '工资卡', '135.77');
      final from = lib.book.accounts.single.id;
      await showAndTap(t, '转账');
      await press(t, '12.34');
      await tap(t, const Key('key-完成'));
      expect(find.text('请选择不同的转出和转入账户'), findsOneWidget);
      expect(lib.book.records, isEmpty);
      expect(lib.book.balance(from), 13577);
      await tap(t, const Key('into'));
      expect(by('choose-account-$from'), findsNothing);
      await _card(t, '零钱', '0', fromPicker: true);
      final to = lib.book.accounts.last.id;
      expect(
        find.descendant(of: by('into'), matching: find.text('零钱')),
        findsOneWidget,
      );
      await tap(t, const Key('key-完成'));
      final posted = lib.book.records.values.single;
      expect(
        (posted.flow, posted.account, posted.to, posted.raw, posted.received),
        (Flow.transfer, from, to, 1234, 1234),
      );
      expect((lib.book.balance(from), lib.book.balance(to)), (12343, 1234));
      expect(lib.book.position().net, 13577);
      await _totals(
        t,
        lib.book,
        paid: 0,
        received: 0,
        net: 13577,
        lines: 1,
        cards: 2,
      );
      await tap(t, '撤销');
      expect(lib.book.records, isEmpty);
      expect((lib.book.balance(from), lib.book.balance(to)), (13577, 0));
      lib = await _restart(t, lib);
      expect((lib.book.balance(from), lib.book.balance(to)), (13577, 0));
      expect(lib.book.draft, isNull);
      await _totals(
        t,
        lib.book,
        paid: 0,
        received: 0,
        net: 13577,
        lines: 0,
        cards: 2,
      );
      await _close(t, lib);
    },
  );
  testWidgets(
    'F03 F04 F55 F56 layout, theme, shortcuts and an edited budget survive a cold open',
    (t) async {
      var lib = await _empty(t);
      await hit(t, by('budget-angle'));
      await hit(t, by('amount-8'));
      await hit(t, by('amount-0'));
      await hit(t, find.text('完成'));
      expect(lib.book.budget, 8000);
      await hit(t, by('budget-angle'));
      expect(find.text('预算 ¥80'), findsOneWidget);
      await t.longPress(by('budget-angle'));
      await t.pumpAndSettle();
      for (final digit in '120'.split('')) {
        await hit(t, by('amount-$digit'));
      }
      await hit(t, find.text('完成'));
      expect(lib.book.budget, 12000);
      expect(find.text('预算 ¥80'), findsNothing);
      await t.longPress(by('dock-search'));
      await t.pumpAndSettle();
      await hit(t, by('direct-全部设置'));
      await t.longPress(by('dock-search'));
      await t.pumpAndSettle();
      await hit(t, by('appearance'));
      await hit(t, find.text('深色'));
      await hit(t, find.text('震动反馈'));
      await hit(t, by('layout'));
      await hit(t, find.text('汇总'));
      await hit(t, find.text('左边小卡'));
      await hit(t, by('metric-net'));
      await hit(t, find.text('今日价签'));
      await pop(t);
      await hit(t, by('control-style'));
      await hit(t, find.text('金穗'));
      lib = await _restart(t, lib);
      final dynamic h = t.state(find.byType(Overview));
      expect(lib.book.budget, 12000);
      expect(lib.preferences['theme'], 'dark');
      expect(lib.preferences['favorite'], '全部设置');
      expect(lib.preferences['dock'], 4);
      expect(lib.preferences['summaryFirst'], isTrue);
      expect(lib.preferences['indicator.0'], 'net');
      expect(lib.preferences['indicator.1'], 'week');
      expect(lib.preferences['tag'], isFalse);
      expect(h.haptics, isFalse);
      expect(by('budget-angle'), findsNothing);
      expect(h.scroll.offset, greaterThan(100));
      await t.longPress(by('dock-search'));
      await t.pumpAndSettle();
      expect(by('book-settings'), findsOneWidget);
      await _close(t, lib);
    },
  );

  testWidgets(
    'F02 F39 F40 F41 F52 an early debit persists once and a later undo survives auto-post and restart',
    (t) async {
      setBookDay(sampleDay);
      var lib = await _empty(t);
      const account = 'real-file-test';
      final b = lib.book;
      b.accounts.add(Account(account, '测试付款', 50000));
      b.rates['USD'] = Quote(7200000, stamp(today), '手动', manual: true);
      final plan = b.add(
        const Entry(
          1,
          '07:00',
          '连续月扣',
          7200,
          Kind.food,
          account: account,
          categoryId: 'food',
          flow: Flow.planned,
          repeat: Repeat.monthly,
          auto: true,
        ),
      );
      final key = plan.occurrenceKey;
      final dueAt = dateAt(1).add(const Duration(hours: 12));
      expect(await t.runAsync(() => lib.save()), isTrue);
      lib = await _restart(t, lib);

      Future<void> openFirst() async {
        await hit(t, by('dock-search'));
        await hit(t, find.text('周期账单'));
        await hit(t, by('bill-row-${plan.id}'));
        expect(find.text('标记已扣'), findsOneWidget);
        expect(find.text('撤销已扣'), findsNothing);
      }

      await openFirst();
      await hit(t, find.text('标记已扣'));
      expect(lib.book.balance(account), 42800);
      final frozen = lib.book.linked[key]!;
      expect(lib.book.records[frozen]!.bookedRates?['USD']?.micros, 7200000);
      await t.pump(const Duration(seconds: 5));
      expect(find.text('撤销已扣'), findsOneWidget);
      expect(lib.book.records, hasLength(1));
      await hit(t, find.text('撤销已扣'));
      expect(lib.book.balance(account), 50000);
      expect(lib.book.records, isEmpty);
      lib = await _restart(t, lib);
      expect(lib.book.autoHolds, contains(key));
      expect(lib.book.postDue(start: 0, clock: dueAt), 0);
      expect(lib.book.balance(account), 50000);
      expect(lib.book.nextDue(lib.book.plans[plan.id]!)!.day, 1);
      await openFirst();
      await hit(t, find.text('标记已扣'));
      final second = lib.book.linked[key]!;
      expect(second, isNot(frozen));
      lib = await _restart(t, lib);
      expect(lib.book.records.keys, [second]);
      expect(lib.book.linked[key], second);
      expect(lib.book.nextDue(lib.book.plans[plan.id]!)!.day, greaterThan(1));
      expect(lib.book.postDue(start: 0, clock: dueAt), 0);
      expect(lib.book.balance(account), 42800);
      await _close(t, lib);
    },
  );

  testWidgets(
    'F14 F39 unbound foreign payment keeps its booked quote through edit, copy and draft restart',
    (t) async {
      var lib = await _empty(t);
      final book = lib.book;
      final date = stamp(today);
      book.rates['USD'] = Quote(7250000, date, '手动', manual: true);
      final plan = book.add(
        const Entry(
          1,
          '08:00',
          '订阅测试',
          7250,
          Kind.food,
          account: '',
          categoryId: 'food',
          flow: Flow.planned,
          repeat: Repeat.monthly,
          unit: 'USD',
          nativeAmount: 1000,
        ),
      );
      final item = book.confirm(plan, time: '09:11')!;
      book.rates['USD'] = Quote(7600000, date, '手动', manual: true);
      book.touch();
      expect(await t.runAsync(() => lib.save()), isTrue);
      lib = await _restart(t, lib);

      await _openReceipt(t);
      await hit(t, find.text('编辑'));
      await setField(t, 'entry-note', '只改备注');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      await tap(t, const Key('key-完成'));
      void original() {
        final saved = lib.book.records[item.id]!;
        expect((saved.unit, saved.raw, saved.fen), ('USD', 1000, 7250));
        expect((saved.account, saved.note), ('', '只改备注'));
        expect(lib.book.linked[item.occurrence], item.id);
      }

      original();

      await hit(t, find.text('再记一笔'));
      await setField(t, 'entry-note', '稍后再记');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      await pop(t);
      expect(lib.book.draft?['unit'], 'USD');
      lib = await _restart(t, lib);
      original();
      expect(lib.book.draft?['unit'], 'USD');
      await hit(t, find.byKey(const Key('draft-ticket')));
      expect(find.text('稍后再记'), findsOneWidget);
      expect(find.text('无账户 · USD'), findsOneWidget);
      await tap(t, const Key('key-完成'));
      expect(lib.book.draft, isNull);
      lib = await _restart(t, lib);
      original();
      final copy = lib.book.records.values.singleWhere((e) => e.id != item.id);
      expect((copy.unit, copy.raw, copy.fen), ('USD', 1000, 7600));
      expect((copy.account, copy.note, copy.occurrence), ('', '稍后再记', ''));
      expect(lib.book.on(0).sum(Flow.expense), 14850);
      await _close(t, lib);
    },
  );

  testWidgets(
    'F14 F35 reselecting a transfer account preserves manual receipt, fee and balances after reload',
    (t) async {
      var lib = await _empty(t);
      final book = lib.book;
      book.accounts.addAll([
        Account('fromCny', '转出账户', 20000),
        Account('toUsd', '美元钱包', 0, unit: 'USD'),
        Account('otherCny', '另一转出卡', 0),
        Account('otherUsd', '另一美元卡', 0, unit: 'USD'),
      ]);
      book.rates['USD'] = Quote(7250000, stamp(today), '手动', manual: true);
      final transfer = book.postEntry(
        const Entry(
          0,
          '13:05',
          '跨币测试',
          10000,
          Kind.train,
          flow: Flow.transfer,
          account: 'fromCny',
          to: 'toUsd',
          targetUnit: 'USD',
          intoAmount: 1300,
        ),
        fee: 200,
      );
      final fee = book.feeOf(transfer)!;
      book.rates['USD'] = Quote(7500000, stamp(today), '手动', manual: true);
      book.touch();
      expect(await t.runAsync(() => lib.save()), isTrue);
      lib = await _restart(t, lib);
      await _openReceipt(t, lib.book.records[transfer.id]!);
      await hit(t, find.text('编辑'));
      await t.longPress(find.byType(Amount).last);
      await t.pumpAndSettle();
      await hit(t, find.text('保存'));
      expect(find.text(r'实际到账 $13.00'), findsOneWidget);
      for (final (side, id) in [
        ('into', 'toUsd'),
        ('from', 'fromCny'),
        ('into', 'otherUsd'),
        ('from', 'otherCny'),
        ('into', 'toUsd'),
        ('from', 'fromCny'),
      ]) {
        await hit(t, by(side));
        await hit(t, by('choose-account-$id'));
        expect(find.text(r'实际到账 $13.00'), findsOneWidget);
        expect(find.text('手续费 ¥2.00'), findsOneWidget);
      }
      await hit(t, by('transfer-direction'));
      expect(find.text('手续费 ¥2.00'), findsNothing);
      await hit(t, by('transfer-direction'));
      expect(find.text('手续费 ¥2.00'), findsOneWidget);
      expect(find.text(r'实际到账 $13.00'), findsOneWidget);
      await setField(t, 'entry-note', '保留原成交额');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      await tap(t, const Key('key-完成'));
      lib = await _restart(t, lib);
      final saved = lib.book.records[transfer.id]!;
      final cost = lib.book.feeOf(saved)!;
      expect(lib.book.records, hasLength(2));
      expect((saved.raw, saved.received, saved.note), (10000, 1300, '保留原成交额'));
      expect((cost.id, cost.account, cost.raw), (fee.id, 'fromCny', 200));
      expect(
        (lib.book.balance('fromCny'), lib.book.balance('toUsd')),
        (9800, 1300),
      );
      expect(lib.book.on(0).sum(Flow.expense), 200);
      await _close(t, lib);
    },
  );
  for (final (unit, raw, fen, rate) in [
    ('JPY', 110, 550, 50000),
    ('BTC', 1, 0, 400000000000),
  ]) {
    testWidgets(
      'F14 unbinding a $unit account preserves the native scale on an old entry',
      (t) async {
        var lib = await _empty(t);
        final book = lib.book;
        book.rates[unit] = Quote(rate, stamp(today), '手动', manual: true);
        book.accounts.add(Account('foreign', '外币卡', 0, unit: unit));
        final item = book.add(
          Entry(
            0,
            '11:12',
            '单笔测试',
            fen,
            Kind.food,
            categoryId: 'food',
            account: 'foreign',
            unit: unit,
            nativeAmount: raw,
            quoted: true,
          ),
        );
        expect(await t.runAsync(() => lib.save()), isTrue);
        lib = await _restart(t, lib);
        await _openReceipt(t);
        await hit(t, find.text('编辑'));
        await hit(t, by('entry-account'));
        await hit(t, by('choose-account-'));
        expect(find.text('无账户 · $unit'), findsOneWidget);
        await tap(t, const Key('key-完成'));
        lib = await _restart(t, lib);
        final saved = lib.book.records[item.id]!;
        expect(
          (saved.unit, saved.raw, saved.fen, saved.hasQuote),
          (unit, raw, fen, true),
        );
        expect(saved.account, isEmpty);
        expect(lib.book.balance('foreign'), 0);
        await _close(t, lib);
      },
    );
  }
}
