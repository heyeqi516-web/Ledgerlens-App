import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show Overview, device;
import 'package:material_ui/material_ui.dart' hide Flow;

import 'classic_ui_test.dart' show back;
import 'overview_test.dart' show boot;

Finder _key(String name) => find.byKey(Key(name));

Future<void> _press(WidgetTester t, Finder target) async {
  expect(target, findsOneWidget);
  if (target.hitTestable().evaluate().isEmpty) {
    await Scrollable.ensureVisible(t.element(target), alignment: .5);
    await t.pumpAndSettle();
  }
  expect(target.hitTestable(), findsOneWidget);
  await t.tap(target.hitTestable());
  await t.pumpAndSettle();
  expect(t.takeException(), isNull);
}

Future<LedgerBook> _start(WidgetTester t) async {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(device, (call) async {
    if (call.method == 'secret') return false;
    if (call.method == 'reminders') return {'granted': true};
    return null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(device, null));
  await boot(
    t,
    classic: true,
    night: true,
    scale: 1.4,
    size: const Size(320, 646),
  );
  final dynamic owner = t.state(find.byType(Overview));
  return owner.book as LedgerBook;
}

Future<void> _settings(WidgetTester t) async {
  await _press(t, _key('tab-4'));
  await _press(t, find.byIcon(Icons.settings_outlined));
}

Future<void> _accounts(WidgetTester t) async {
  await _press(t, _key('dock-search'));
  await t.enterText(_key('global-query'), '账户管理');
  await t.pumpAndSettle();
  await _press(t, _key('action-账户管理'));
}

void main() {
  setUp(() => setBookDay(sampleDay));
  testWidgets(
    'merchant rule and artwork sheets preserve a draft but Back discards it',
    (t) async {
      final b = await _start(t);
      b.categories.add(
        Category('qa-taxi', '出租车费', Kind.train, parent: 'train'),
      );
      b.touch();
      await _settings(t);
      await _press(t, _key('book-settings'));
      await _press(t, _key('merchant-settings'));
      await _press(t, _key('merchant-category-train'));
      final shop = _key('merchant-item-加油站');
      await _press(t, shop);
      final before = jsonEncode(encodeBook(b));
      final field = _key('merchant-name');
      await t.enterText(field, '南站出租车');
      await t.pumpAndSettle();
      await _press(t, _key('merchant-rule'));
      await _press(t, _key('posting-parent-train'));
      await _press(t, _key('posting-sub-qa-taxi'));
      expect(
        find.descendant(of: _key('merchant-rule'), matching: find.text('出租车费')),
        findsOneWidget,
      );
      await _press(t, _key('merchant-art'));
      expect(t.widget<TextField>(_key('mark-query')).controller!.text, '南站出租车');
      await back(t);
      expect(t.widget<TextField>(field).controller!.text, '南站出租车');
      expect(
        find.descendant(of: _key('merchant-rule'), matching: find.text('出租车费')),
        findsOneWidget,
      );
      await back(t);
      expect(shop.hitTestable(), findsOneWidget);
      expect(_key('merchant-item-南站出租车'), findsNothing);
      expect(jsonEncode(encodeBook(b)), before);
      await back(t);
      expect(_key('merchant-settings').hitTestable(), findsOneWidget);
      await back(t);
      expect(_key('book-settings').hitTestable(), findsOneWidget);
    },
  );

  testWidgets(
    'account search opens the right journal and cancelling an edited posting preserves both balances',
    (t) async {
      final b = await _start(t);
      final first = Account('qa-a', '青禾卡', 610000);
      final other = Account('qa-b', '澄江卡', 320000);
      b.accounts.insertAll(0, [first, other]);
      b.touch();
      final item = b.postEntry(
        Entry(
          0,
          '08:00',
          '青禾早茶',
          2571,
          Kind.food,
          account: first.id,
          categoryId: 'food',
        ),
      );
      b.postEntry(
        Entry(
          0,
          '08:00',
          '澄江早茶',
          2900,
          Kind.food,
          account: other.id,
          categoryId: 'food',
        ),
      );
      final before = (
        b.balance(first.id),
        b.balance(other.id),
        b.records.length,
      );
      await _accounts(t);
      await _press(t, _key('manage-account-${first.id}'));
      await _press(t, find.text('账户流水'));
      expect(find.text('澄江早茶'), findsNothing);
      await _press(t, find.text('青禾早茶'));
      await _press(t, find.text('编辑'));
      await _press(t, _key('entry-account'));
      await _press(t, _key('choose-account-${other.id}'));
      expect(
        find.descendant(
          of: _key('entry-account'),
          matching: find.text(other.name),
        ),
        findsOneWidget,
      );
      await back(t);
      expect(find.text('编辑').hitTestable(), findsOneWidget);
      expect(b.records[item.id]!.account, first.id);
      expect((
        b.balance(first.id),
        b.balance(other.id),
        b.records.length,
      ), before);
      await back(t);
      expect(_key('manage-account-${first.id}').hitTestable(), findsOneWidget);
    },
  );

  for (final editor in [false, true]) {
    testWidgets(
      'sealed balance stays private and untouched on Done in ${editor ? "account editor" : "adjustment"}',
      (t) async {
        final b = await _start(t);
        final card = Account('qa-sealed', '山海卡', 74638561);
        b.accounts.insert(0, card);
        b.touch();
        final before = (b.balance(card.id), b.records.length);
        expect(before.$1, 74638561);
        final dynamic host = t.state(find.byType(Overview));
        expect(host.hidden, isFalse);
        host.change(() => host.prefs['film'] = true);
        await t.pumpAndSettle();
        expect(host.unveiled, isEmpty);
        final amount = RegExp(r'746,?385\.61');
        void protected() {
          expect(find.textContaining(amount, findRichText: true), findsNothing);
          expect(find.bySemanticsLabel(amount), findsNothing);
        }

        await _accounts(t);
        await _press(t, _key('manage-account-${card.id}'));
        protected();
        if (editor) {
          await _press(t, _key('account-edit-details'));
          protected();
          await _press(t, _key('card-balance'));
        } else {
          await _press(t, find.text('校正余额'));
        }
        expect(_key('amount-selection'), findsOneWidget);
        protected();
        await _press(t, find.text('完成').last);
        if (editor) {
          protected();
          await _press(t, _key('card-save'));
        }
        expect(_key('manage-account-${card.id}').hitTestable(), findsOneWidget);
        expect(host.unveiled, isEmpty);
        expect((b.balance(card.id), b.records.length), before);
      },
    );
  }

  testWidgets(
    'budget, week and reminder drafts return to the originating settings row without applying',
    (t) async {
      final b = await _start(t);
      await _settings(t);
      await _press(t, _key('book-settings'));
      final budgets = (b.budget, b.weekBudget, b.weekStart, b.statementDay);
      await _press(t, _key('weekly-budget'));
      await _press(t, _key('amount-9'));
      await _press(t, _key('amount-2'));
      expect(find.textContaining('92', findRichText: true), findsWidgets);
      await back(t);
      expect(_key('weekly-budget').hitTestable(), findsOneWidget);
      await _press(t, find.text('每周起始日'));
      expect(find.text('周日'), findsWidgets);
      await back(t);
      expect(find.text('每周起始日').hitTestable(), findsOneWidget);
      expect((b.budget, b.weekBudget, b.weekStart, b.statementDay), budgets);
      await back(t);
      await _press(t, find.text('消息通知'));
      final clock = _key('reminder-time');
      final oldTime = find.descendant(of: clock, matching: find.text('09:00'));
      expect(oldTime, findsOneWidget);
      await _press(t, clock);
      await _press(t, _key('date-shortcut-2'));
      expect(_key('date-confirm'), findsOneWidget);
      await back(t);
      expect(oldTime, findsOneWidget);
      await back(t);
      expect(find.text('消息通知').hitTestable(), findsOneWidget);
      await _press(t, find.text('消息通知'));
      expect(oldTime, findsOneWidget);
    },
  );

  testWidgets(
    'appearance layout picker cancels in place and swaps paired indicators exactly once',
    (t) async {
      await _start(t);
      final dynamic host = t.state(find.byType(Overview));
      final prefs = host.prefs as Map;
      await _settings(t);
      await _press(t, _key('appearance'));
      await _press(t, _key('layout'));
      final left = find.text('左边小卡');
      final pair = (prefs['indicator.0'], prefs['indicator.1']);
      await _press(t, left);
      expect(_key('metric-net'), findsOneWidget);
      await back(t);
      expect((prefs['indicator.0'], prefs['indicator.1']), pair);
      await _press(t, left);
      await _press(t, _key('metric-net'));
      expect((prefs['indicator.0'], prefs['indicator.1']), ('net', 'week'));
      await back(t);
      expect(_key('layout').hitTestable(), findsOneWidget);
      await back(t);
      expect(_key('appearance').hitTestable(), findsOneWidget);
    },
  );
}
