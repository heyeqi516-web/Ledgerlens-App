import 'hold_harness.dart';

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show Overview, enterKey;
import 'package:ledger/storage.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'classic_entry_test.dart' show start;
import 'classic_templates_test.dart' show id, pop, reveal;
import 'overview_test.dart' show boot;
import 'posting_test.dart' show tap, press;

dynamic _host(WidgetTester t) => t.state(find.byType(Overview));
LedgerBook _book(WidgetTester t) => _host(t).book as LedgerBook;

Future<LedgerBook> reopenEntryBook(WidgetTester t, LedgerBook book) async {
  return (await t.runAsync(() async {
    final root = await Directory.systemTemp.createTemp('ledger-entry-parity-');
    try {
      final lib = Library(root);
      await lib.open();
      lib.sample = book;
      expect(await lib.save(), isTrue, reason: lib.problem);
      final cold = Library(root);
      await cold.open();
      expect(cold.demo, isTrue);
      return cold.book;
    } finally {
      await root.delete(recursive: true);
    }
  }))!;
}

Future<void> _manage(WidgetTester t) async {
  await selectQuickHold(t);
  await t.longPress(find.byIcon(Icons.add_rounded).first);
  await t.pumpAndSettle();
  expect(id('quick-manage'), findsOneWidget);
  await tap(t, const Key('quick-manage'));
  expect(id('quick-add'), findsOneWidget);
}

Future<void> _twice(WidgetTester t, Finder target) async {
  if (target.hitTestable().evaluate().isEmpty) {
    await t.ensureVisible(target);
    await t.pumpAndSettle();
  }
  final point = t.getCenter(target);
  await t.tapAt(point);
  await t.pump(const Duration(milliseconds: 45));
  await t.tapAt(point);
  await t.pumpAndSettle();
}

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));

  testWidgets(
    'F06 rapid taps post once, undo restores the card and a later tap works',
    (t) async {
      await boot(t, classic: true);
      final b = _book(t), template = _template(t);
      final old = b.records.length, paid = b.month(today).sum(Flow.expense);
      final balance = b.balance(template.account);
      expect((paid, template.raw), (1308926, 1590));
      await tap(t, const Key('drawer-grip'));
      final tile = id('quick-${template.id}');
      await _twice(t, tile);
      expect(b.records.length, old + 1);
      expect(b.month(today).sum(Flow.expense), 1310516);
      expect(b.balance(template.account), balance - 1590);
      await tap(t, '撤销');
      expect(b.records.length, old);
      expect(b.month(today).sum(Flow.expense), paid);
      expect(b.balance(template.account), balance);
      await t.pump(const Duration(milliseconds: 700));
      await t.tap(tile);
      await t.pumpAndSettle();
      expect(b.records.length, old + 1);
      await t.pump(const Duration(seconds: 6));
      await t.pumpAndSettle();
      expect(find.text('撤销'), findsNothing);
      expect(
        (await reopenEntryBook(t, b)).balance(template.account),
        balance - 1590,
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F07 disable, reorder and enable survive reload without editing prior posts',
    (t) async {
      await boot(t, classic: true);
      final b = _book(t), entry = _template(t);
      final before = b.records.length, balance = b.balance(entry.account);
      final original = b.templates.map((q) => q.entry.id).toList();
      await _manage(t);
      final coffee = find.textContaining('咖啡  ¥15.90');
      await t.tap(id('quick-enable-${entry.id}'));
      await t.pumpAndSettle();
      expect(b.templates.first.active, isFalse);
      final destination = t.getCenter(id('quick-row-${original[1]}'));
      final gesture = await t.startGesture(t.getCenter(coffee));
      await t.pump(const Duration(milliseconds: 600));
      await gesture.moveTo(destination);
      await t.pump();
      await gesture.up();
      await t.pumpAndSettle();
      final moved = b.templates.map((q) => q.entry.id).toList();
      expect(moved.first, isNot(original.first));
      final cold = await reopenEntryBook(t, b);
      expect(cold.templates.map((q) => q.entry.id), moved);
      expect(
        cold.templates.singleWhere((q) => q.entry.id == entry.id).active,
        isFalse,
      );
      expect(
        (cold.records.length, cold.balance(entry.account)),
        (before, balance),
      );
      await pop(t);
      await tap(t, const Key('drawer-grip'));
      expect(id('quick-${entry.id}'), findsNothing);
      await _manage(t);
      await t.tap(id('quick-enable-${entry.id}'));
      await t.pumpAndSettle();
      await pop(t);
      expect(id('quick-${entry.id}'), findsOneWidget);
      final restored = await reopenEntryBook(t, b);
      expect(
        restored.templates.singleWhere((q) => q.entry.id == entry.id).active,
        isTrue,
      );
      expect(
        (restored.records.length, restored.balance(entry.account)),
        (before, balance),
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F07 a rapid double save creates one template and keeps its manager open',
    (t) async {
      await boot(t, classic: true);
      final b = _book(t), before = _book(t).templates.length;
      await _manage(t);
      await tap(t, const Key('quick-add'));
      await t.enterText(id('quick-name'), '往返');
      await t.pumpAndSettle();
      await tap(t, const Key('quick-amount'));
      await tap(t, const Key('amount-4'));
      await tap(t, '完成');
      await _twice(t, id('quick-save'));
      expect(b.templates.length, before + 1);
      expect(
        b.templates.singleWhere((q) => q.entry.title == '往返').entry.raw,
        400,
      );
      expect(id('quick-add'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F08 F09 F12 empty, incomplete and rapid repeat never create phantom records',
    (t) async {
      await start(t);
      final b = _book(t), before = _book(t).records.keys.toSet();
      await press(t, '9.80+');
      await tap(t, const Key('key-完成'));
      expect(b.records.keys.toSet(), before);
      await press(t, '2.501');
      expect(find.text('9.80 + 2.50'), findsOneWidget);
      await _twice(t, id('key-再记'));
      expect(find.textContaining('已记入'), findsOneWidget);
      expect(find.textContaining('请输入正数'), findsNothing);
      expect(b.records.length, before.length + 1);
      await tap(t, '收入');
      await tap(t, const Key('cat-interest'));
      await press(t, '123');
      await t.longPress(id('key-⌫'));
      await t.pumpAndSettle();
      await press(t, '5.6');
      await _twice(t, id('key-完成'));
      final added = b.records.values
          .where((e) => !before.contains(e.id))
          .toList();
      expect(added.map((e) => (e.flow, e.raw)), [
        (Flow.expense, 1230),
        (Flow.income, 560),
      ]);
      expect(b.draft, isNull);
      expect(t.takeException(), isNull);
    },
  );

  test('F09 keypad precision, backspace and unfinished expressions use integer minor units', () {
    String type(String input, String currency) => input
        .split('')
        .fold('', (typed, key) => enterKey(typed, key, places(currency)));
    expect(type('0008.090', 'CNY'), '8.09');
    expect(type('12.', 'JPY'), '12');
    expect(type('48.', 'KRW'), '48');
    expect(type('0.000000129', 'BTC'), '0.00000012');
    expect(type('15⌫9', 'CNY'), '19');
    expect(type('10+−2', 'CNY'), '10−2');
    expect(calculate(type('9.80+2.50', 'CNY')), 1230);
    expect(calculate(type('7+', 'CNY')), isNull);
    expect(calculate(type('0.00000012+0.00000001', 'BTC'), digits: 8), 13);
  });

  testWidgets(
    'F10 changing categories promotes their merchants and posting remembers the association',
    (t) async {
      await start(t);
      final b = _book(t), old = _book(t).records.keys.toSet();
      await tap(t, const Key('merchant'));
      expect(find.text('打车出行'), findsOneWidget);
      expect(
        t.getCenter(find.text('打车出行')).dy,
        lessThan(t.getCenter(find.text('吃饭外卖')).dy),
      );
      expect(id('shop-打车出行-Uber'), findsOneWidget);
      await pop(t);
      await tap(t, const Key('cat-coffee'));
      await tap(t, const Key('merchant'));
      expect(
        t.getCenter(find.text('咖啡奶茶')).dy,
        lessThan(t.getCenter(find.text('吃饭外卖')).dy),
      );
      await t.enterText(id('shop-search'), '棕榈茶铺');
      await t.pumpAndSettle();
      await tap(t, '使用「棕榈茶铺」');
      await press(t, '18.5');
      await tap(t, const Key('key-完成'));
      final cold = await reopenEntryBook(t, b);
      final added = cold.records.values.singleWhere((e) => !old.contains(e.id));
      expect(
        (added.title, added.categoryId, added.raw),
        ('棕榈茶铺', 'coffee', 1850),
      );
      expect(cold.merchants['棕榈茶铺'], 'coffee');
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F08 F34 F36 explicit funding preserves the target even when it was the last payer',
    (t) async {
      await boot(t, classic: true);
      final b = _book(t);
      final destination = b.card('支付宝')!;
      final source = b.usable.firstWhere((a) => a.id != destination.id);
      expect(source.unit, destination.unit);
      destination.opening -= b.balance(destination.id) - 1000;
      b.touch();
      final before = b.balance(destination.id), old = b.balance(source.id);
      final net = b.position().net, count = b.records.length;
      b.options['recent'] = destination.id;
      await tap(t, 4);
      await t.tapAt(t.getTopLeft(id('bank-2')) + const Offset(60, 35));
      await t.pumpAndSettle();
      expect(id('peel-支付宝'), findsNothing);
      await Scrollable.ensureVisible(t.element(id('forecast')), alignment: .5);
      await t.pumpAndSettle();
      expect(id('forecast').hitTestable(), findsOneWidget);
      await tap(t, const Key('forecast'));
      await t.ensureVisible(find.text('转入'));
      await t.pumpAndSettle();
      await tap(t, '转入');
      expect(
        find.descendant(of: id('into'), matching: find.text(destination.name)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: id('from'), matching: find.text(source.name)),
        findsOneWidget,
      );
      await press(t, '11.25');
      await tap(t, const Key('key-完成'));
      expect(
        (b.balance(source.id), b.balance(destination.id)),
        (old - 1125, before + 1125),
      );
      expect(b.position().net, net);
      expect(b.records.length, count + 1);
      final moved = b.records.values.singleWhere(
        (e) => e.transfer && e.day == 0 && e.raw == 1125,
      );
      expect((moved.account, moved.to), (source.id, destination.id));
      await pop(t);
      await tap(t, '撤销');
      expect((b.balance(source.id), b.balance(destination.id)), (old, before));
      expect(b.records.length, count);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F34 F36 when only the short account remains, funding asks for a source and never consumes that account',
    (t) async {
      await boot(t, classic: true);
      final b = _book(t);
      final recipient = b.card('支付宝')!;
      for (final other in b.usable.where((a) => a.id != recipient.id)) {
        other.archived = true;
      }
      recipient.opening -= b.balance(recipient.id) - 1000;
      b.touch();
      final count = b.records.length;
      expect(b.usable.single, recipient);
      await tap(t, 4);
      expect(id('peel-支付宝'), findsNothing);
      await Scrollable.ensureVisible(t.element(id('forecast')), alignment: .5);
      await t.pumpAndSettle();
      expect(id('forecast').hitTestable(), findsOneWidget);
      await tap(t, const Key('forecast'));
      await t.ensureVisible(find.text('转入'));
      await t.pumpAndSettle();
      await tap(t, '转入');
      expect(
        find.descendant(of: id('into'), matching: find.text(recipient.name)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: id('from'), matching: find.text('选择账户')),
        findsOneWidget,
      );
      await press(t, '12.08');
      await tap(t, const Key('key-完成'));
      expect(find.text('请选择不同的转出和转入账户'), findsOneWidget);
      expect(b.records.length, count);
      expect(b.balance(recipient.id), 1000);
      await tap(t, const Key('from'));
      expect(id('choose-account-支付宝'), findsNothing);
      expect(id('choose-account-huabei'), findsNothing);
      expect(find.text('添加账户'), findsWidgets);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F08 F34 receivables, debts and instalments cannot be picked as everyday wallets',
    (t) async {
      await boot(t, classic: true);
      final b = _book(t);
      final financing = [
        AccountType.loan,
        AccountType.advance,
        AccountType.debt,
        AccountType.installment,
      ];
      final cards = [
        for (final kind in financing)
          Account('test-${kind.name}', '测试${kind.label}', 0, type: kind),
      ];
      b.accounts.insertAll(0, cards);
      b.options['recent'] = cards.first.id;
      b.touch();
      await t.tap(find.byIcon(Icons.add_rounded).first);
      await t.pumpAndSettle();
      await tap(t, const Key('entry-account'));
      for (final a in cards) {
        expect(id('choose-account-${a.id}'), findsNothing);
      }
      expect(id('choose-account-工行信用卡'), findsOneWidget);
      await pop(t);
      await pop(t);
      final historical = b.add(
        Entry(-1, '12:03', '旧借入', 502, Kind.food, account: cards.last.id),
      );
      await tap(t, const Key('dock-search'));
      await t.enterText(id('global-query'), '旧借入');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      await tap(t, '编辑');
      await tap(t, const Key('entry-account'));
      expect(id('choose-account-${cards.last.id}'), findsOneWidget);
      expect(id('choose-account-${cards.first.id}'), findsNothing);
      await pop(t);
      await pop(t);
      expect(b.records[historical.id]!.account, cards.last.id);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F10 F11 spoken merchant, date and clock controls close without changing a draft, increment with rollover and commit',
    (t) async {
      await start(t);
      Future<void> readTap(Pattern label) async {
        final node = find.semantics.byLabel(label);
        expect(node.evaluate(), hasLength(1), reason: '$label');
        t.semantics.tap(node);
        await t.pumpAndSettle();
      }

      await readTap('交通，选在哪花的');
      expect(id('shop-search'), findsOneWidget);
      await readTap('关闭');
      expect(id('shop-search'), findsNothing);
      await tap(t, const Key('entry-date'));
      await readTap('12月28日 周一');
      await readTap('关闭');
      expect(
        find.descendant(
          of: id('entry-date'),
          matching: find.textContaining('今天 '),
        ),
        findsOneWidget,
      );
      await tap(t, const Key('entry-date'));
      await readTap('12月29日 周二，今天');
      await readTap(RegExp('^时间，'));
      await tap(t, const Key('date-shortcut-0'));
      final mins = find.semantics.byLabel('分钟');
      final hours = find.semantics.byLabel('小时');
      expect(hours.evaluate().single.value, '0 点');
      expect(mins.evaluate().single.value, '0 分');
      t.semantics.decrease(mins);
      await t.pumpAndSettle();
      expect(mins.evaluate().single.value, '59 分');
      t.semantics.increase(hours);
      await t.pumpAndSettle();
      expect(hours.evaluate().single.value, '1 点');
      await readTap('分钟');
      expect(id('date-field-4'), findsOneWidget);
      await tap(t, const Key('date-key-1'));
      await tap(t, const Key('date-key-7'));
      await _twice(t, id('date-confirm'));
      expect(id('merchant'), findsOneWidget);
      expect(find.text('今天 01:17'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F13 an immediate resume restores the amount, clearing and closing leaves no draft or posting',
    (t) async {
      await start(t);
      final b = _book(t), old = _book(t).records.length;
      final prior = b.month(today).sum(Flow.expense);
      expect(b.draft, isNull);
      await press(t, '35.78');
      await pop(t);
      expect(b.draft?['amount'], '35.78');
      expect(find.text('接着填'), findsOneWidget);
      await t.pump(const Duration(milliseconds: 1750));
      await tap(t, '接着填');
      expect(find.textContaining('35.78'), findsOneWidget);
      expect(id('merchant'), findsOneWidget);
      expect(b.records.length, old);
      await t.longPress(id('key-⌫'));
      await t.pumpAndSettle();
      await pop(t);
      expect(find.text('接着填'), findsNothing);
      expect(b.draft, isNull);
      final cold = await reopenEntryBook(t, b);
      expect(cold.draft, isNull);
      expect(cold.records.length, old);
      expect(cold.month(today).sum(Flow.expense), prior);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F07 grip closes the template picker and unsaved editor without changing the list',
    (t) async {
      await boot(t, classic: true);
      final b = _book(t), old = [..._book(t).templates];
      final close = id('receipt-close');
      await selectQuickHold(t);
      await t.longPress(find.byIcon(Icons.add_rounded).first);
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel('关闭'), findsOneWidget);
      await _twice(t, close);
      expect(id('quick-manage'), findsNothing);
      expect(id('deck'), findsOneWidget);
      await _manage(t);
      await tap(t, const Key('quick-add'));
      expect(find.text('添加随手记'), findsOneWidget);
      await _twice(t, close);
      expect(id('quick-add'), findsOneWidget);
      expect(b.templates, orderedEquals(old));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F11 F13 expired resume prompt does not erase the dated draft on disk or book it',
    (t) async {
      await start(t);
      final b = _book(t), old = _book(t).records.length;
      await press(t, '20+0.35');
      await tap(t, const Key('entry-date'));
      await tap(t, const Key('date-keypad'));
      await tap(t, const Key('date-field-0'));
      for (final c in '202612280005'.split('')) {
        await tap(t, Key('date-key-$c'));
      }
      await tap(t, '完成');
      await pop(t);
      expect(find.text('接着填'), findsOneWidget);
      await t.pump(const Duration(milliseconds: 6100));
      await t.pumpAndSettle();
      expect(find.text('接着填'), findsNothing);
      final cold = await reopenEntryBook(t, b);
      expect(cold.records.length, old);
      expect(cold.draft?['date'], '2026-12-28');
      expect(cold.draft?['time'], '00:05');
      expect(cold.draft?['amount'], '20+0.35');
      expect(Library.export(cold), isNot(contains('20+0.35')));
      await tap(t, const Key('drawer-grip'));
      await tap(t, const Key('draft-ticket'));
      expect(find.text('20 + 0.35'), findsOneWidget);
      await tap(t, const Key('key-完成'));
      final saved = b.records.values.singleWhere(
        (e) => e.time == '00:05' && e.fen == 2035,
      );
      expect(saved.day, -1);
      expect(b.records.length, old + 1);
      expect((await reopenEntryBook(t, b)).draft, isNull);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F14 opening breakfast replaces the day drawer and back returns straight to the selected day',
    (t) async {
      await boot(t, classic: true);
      final b = _book(t), before = _book(t).records.length;
      final breakfast = b.on(0).singleWhere((e) => e.title == '早餐');
      expect((breakfast.time, breakfast.raw), ('07:50', 710));
      await tap(t, const Key('deck'));
      expect(id('day-sheet'), findsOneWidget);
      expect(find.text('3 笔 · 支出 ¥78.85'), findsOneWidget);
      await tap(t, Key('day-item-${breakfast.id}'));
      expect(id('day-sheet'), findsNothing);
      expect(find.text('再记一笔'), findsOneWidget);
      expect(find.text('编辑'), findsWidgets);
      expect(find.textContaining('07:50'), findsWidgets);
      await pop(t);
      expect(find.text('再记一笔'), findsNothing);
      expect(id('day-sheet'), findsNothing);
      expect(id('deck'), findsOneWidget);
      expect(_host(t).day, 0);
      expect(b.records.length, before);
      expect(b.on(0).sum(Flow.expense), 7885);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F15 renamed hidden categories retain their rows, parent budget and search after a restart',
    (t) async {
      await boot(t, classic: true);
      final b = _book(t);
      final entry = b.add(
        const Entry(
          0,
          '17:17',
          '手冲',
          1500,
          Kind.coffee,
          account: '',
          categoryId: 'coffee',
        ),
      );
      b.caps['coffee'] = 20000;
      b.touch();
      final span = b.statement(0), records = b.records.length;
      final old = b.allocations(span)['coffee']!;
      await tap(t, const Key('dock-search'));
      await reveal(t, 'action-分类');
      await tap(t, const Key('category-coffee'));
      await t.enterText(id('category-name'), '手作饮料');
      await t.pumpAndSettle();
      final status = find.text('录入时显示');
      await t.ensureVisible(status);
      await t.pumpAndSettle();
      await t.tap(status);
      await t.pumpAndSettle();
      await reveal(t, 'save-category');
      await pop(t);
      await t.tap(find.byIcon(Icons.add_rounded).first);
      await t.pumpAndSettle();
      expect(id('cat-coffee'), findsNothing);
      final cold = await reopenEntryBook(t, b);
      expect(cold.category('coffee')!.hidden, isTrue);
      expect(cold.records.length, records);
      expect(cold.caps['coffee'], 20000);
      expect(cold.allocations(span)['coffee'], old);
      expect(cold.rootLabel(cold.records[entry.id]!), '手作饮料');
      expect(
        FinderIndex(cold).filter('手作饮料').any((e) => e.id == entry.id),
        isTrue,
      );
      expect(t.takeException(), isNull);
    },
  );
}

Entry _template(WidgetTester t) => _book(t).templates.first.entry;
