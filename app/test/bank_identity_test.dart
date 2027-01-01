import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show device;
import 'package:material_ui/material_ui.dart' hide Flow;

import 'classic_ui_test.dart' show back;
import 'overview_test.dart' show boot;
import 'pass_test.dart' show bookOf, png;

const _bank = '建设银行';
Finder _key(String name) => find.byKey(Key(name));
Finder _within(Finder parent, Finder child) =>
    find.descendant(of: parent, matching: child);

Future<void> _tap(WidgetTester t, Finder item) async {
  expect(item, findsOneWidget);
  if (item.hitTestable().evaluate().isEmpty) {
    await Scrollable.ensureVisible(t.element(item), alignment: .5);
    await t.pumpAndSettle();
  }
  expect(item.hitTestable(), findsOneWidget);
  await t.tap(item.hitTestable());
  await t.pumpAndSettle();
  expect(t.takeException(), isNull);
}

String _value(WidgetTester t, String key) => t
    .widget<EditableText>(_within(_key(key), find.byType(EditableText)))
    .controller
    .text;

Future<void> _enter(WidgetTester t, String key, String value) async {
  await _tap(t, _key(key));
  await t.enterText(_key(key), value);
  await t.pumpAndSettle();
  expect(_value(t, key), value);
}

Future<void> _search(WidgetTester t, String action) async {
  await _tap(t, _key('dock-search'));
  await _enter(t, 'global-query', action);
  await _tap(t, _key('action-$action'));
}

Future<void> _edit(WidgetTester t, String id) async {
  await _tap(t, _key('manage-account-$id'));
  await _tap(t, _key('account-edit-details'));
  expect(_key('pass-preview'), findsOneWidget);
}

Future<void> _network(WidgetTester t, CardNetwork network) async {
  await _tap(t, _key('card-network'));
  await _tap(t, _within(find.byType(BottomSheet), find.text(network.label)));
  expect(
    _within(_key('pass-preview'), find.text(network.label)),
    findsOneWidget,
  );
}

Future<void> _selectBank(WidgetTester t, {bool icbc = false}) async {
  await _tap(t, _key('card-bank'));
  await _enter(t, 'bank-search', icbc ? '工行' : 'ccb');
  expect(_key(icbc ? 'bank-pick-18' : 'bank-pick-16'), findsNothing);
  await _tap(t, _key(icbc ? 'bank-pick-16' : 'bank-pick-18'));
  expect(
    _within(_key('card-bank'), find.text(icbc ? '工商银行' : _bank)),
    findsOneWidget,
  );
}

void main() {
  setUp(() => setBookDay(sampleDay));

  testWidgets(
    'two CCB accounts keep independent nicknames, tails, banks and payment networks',
    (t) async {
      await boot(
        t,
        classic: true,
        night: true,
        size: const Size(320, 666),
        scale: 1.4,
      );
      final b = bookOf(t);
      final count = b.accounts.length;
      final n = b.records.length;
      const alias = '旅行备用';
      Future<Account> create(
        String tail,
        CardNetwork network, {
        String? name,
      }) async {
        final ids = b.accounts.map((a) => a.id).toSet();
        await _search(t, '添加账户');
        expect(_value(t, 'bank-name'), isEmpty);
        await _selectBank(t);
        expect(_value(t, 'bank-name'), _bank);
        await _enter(t, 'bank-tail', tail);
        if (name != null) {
          expect(
            _within(_key('pass-preview'), find.text('$_bank · $tail')),
            findsOneWidget,
          );
          await _enter(t, 'bank-name', name);
        }
        await _network(t, network);
        expect(
          _within(_key('pass-preview'), find.text(name ?? _bank)),
          findsOneWidget,
        );
        expect(_within(_key('card-bank'), find.text(_bank)), findsOneWidget);
        await _tap(t, _key('card-save'));
        final card = b.accounts.singleWhere((a) => !ids.contains(a.id));
        expect(
          (card.bank, card.name, card.tail, card.network),
          (_bank, name ?? _bank, tail, network),
        );
        return card;
      }

      final first = await create('1670', CardNetwork.mastercard);
      final second = await create('0259', CardNetwork.unionPay, name: alias);
      expect(second.id, isNot(first.id));
      expect(b.records.length, n);
      b.transfer(first.id, second.id, 1350, day: 0, time: '13:42');
      await _search(t, '账户管理');
      await _edit(t, second.id);
      expect(_value(t, 'bank-name'), alias);
      expect(_value(t, 'bank-tail'), '0259');
      expect(_within(_key('card-bank'), find.text(_bank)), findsOneWidget);
      expect(_within(_key('card-network'), find.text('银联')), findsOneWidget);
      // A word that normally suggests another bank must not change the issuer.
      await _enter(t, 'bank-name', '招行转入专用');
      await _network(t, CardNetwork.mastercard);
      expect(_within(_key('pass-preview'), find.text('建')), findsOneWidget);
      await _tap(t, _key('card-save'));
      final changed = b.card(second.id)!;
      expect(
        (changed.name, changed.bank, changed.tail, changed.network),
        ('招行转入专用', _bank, '0259', CardNetwork.mastercard),
      );
      await _edit(t, second.id);
      await _tap(t, _key('card-bank'));
      await _tap(t, _key('bank-clear'));
      expect(_value(t, 'bank-name'), '招行转入专用');
      await _tap(t, _key('card-save'));
      final cleared = b.card(second.id)!;
      expect(
        (cleared.bank, cleared.name, cleared.network, cleared.tail),
        ('', '招行转入专用', CardNetwork.mastercard, '0259'),
      );
      await _edit(t, second.id);
      expect(_within(_key('card-bank'), find.text('不选')), findsOneWidget);
      for (final symbol in ['建', '招']) {
        expect(_within(_key('pass-preview'), find.text(symbol)), findsNothing);
      }
      await _tap(t, _key('card-save'));
      expect(b.card(second.id)!.bank, '');
      final unchanged = b.card(first.id)!;
      expect(
        (unchanged.bank, unchanged.name, unchanged.tail, unchanged.network),
        (_bank, _bank, '1670', CardNetwork.mastercard),
      );
      expect((b.accounts.length, b.records.length), (count + 2, n + 1));
      expect((b.balance(first.id), b.balance(second.id)), (-1350, 1350));
    },
  );

  testWidgets(
    'automatic name tracks a changed bank while manual name and artwork survive a custom issuer',
    (t) async {
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        device,
        (call) async => call.method == 'pickEmblem' ? png : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(device, null));
      await boot(t, classic: true);
      final b = bookOf(t);
      await _search(t, '添加账户');
      await _selectBank(t);
      expect(_value(t, 'bank-name'), _bank);
      await _selectBank(t, icbc: true);
      expect(_value(t, 'bank-name'), '工商银行');
      const nickname = '工资入账', custom = '白桦银行';
      await _enter(t, 'bank-name', nickname);
      await _tap(t, _key('card-issuer'));
      await _enter(t, 'issuer-search', '农业');
      await _tap(t, _key('issuer-17'));
      expect(_value(t, 'bank-name'), nickname);
      await _tap(t, _key('card-bank'));
      await _enter(t, 'bank-search', custom);
      await back(t);
      expect(_within(_key('card-bank'), find.text('工商银行')), findsOneWidget);
      await _tap(t, _key('card-bank'));
      await _enter(t, 'bank-search', custom);
      await _tap(t, _key('bank-custom'));
      expect(_value(t, 'bank-name'), nickname);
      await _tap(t, _key('card-save'));
      final saved = b.accounts.singleWhere((a) => a.name == nickname);
      expect((saved.bank, saved.icon, saved.emblem), (custom, 17, ''));

      await _search(t, '账户管理');
      await _edit(t, saved.id);
      expect(_within(_key('card-bank'), find.text(custom)), findsOneWidget);
      await _tap(t, _key('card-icon'));
      await _tap(t, _key('mark-photo'));
      await _selectBank(t);
      expect(_key('photo-mark'), findsOneWidget);
      await _tap(t, _key('card-save'));
      final withPhoto = b.card(saved.id)!;
      expect(
        (withPhoto.bank, withPhoto.name, withPhoto.emblem),
        (_bank, nickname, png),
      );
      await _edit(t, saved.id);
      await _selectBank(t, icbc: true);
      await _tap(t, _key('card-save'));
      final replaced = b.card(saved.id)!;
      expect(
        (replaced.bank, replaced.name, replaced.emblem),
        ('工商银行', nickname, png),
      );
    },
  );

  testWidgets(
    'a nickname can replace the legacy bank name without losing its logo',
    (t) async {
      await boot(t, classic: true);
      final b = bookOf(t);
      const id = 'legacy-issuer-only';
      b.accounts.insert(
        0,
        Account(id, '建设银行', 4580, type: AccountType.bank, tail: '0077'),
      );
      b.touch();
      await _search(t, '账户管理');
      await _edit(t, id);
      await _enter(t, 'bank-name', '工资卡');
      await _tap(t, _key('card-save'));
      final next = decodeBook(encodeBook(b));
      final c = next.card(id)!;
      expect(
        (c.bank, c.icon, c.name, c.tail, next.balance(id)),
        ('建设银行', 18, '工资卡', '0077', 4580),
      );
    },
  );

  for (final photo in [false, true]) {
    testWidgets(
      'pre-bank account retains its ${photo ? "custom" : "legacy"} icon and signed posting on cancel and ordinary save',
      (t) async {
        await boot(t, classic: true);
        final b = bookOf(t);
        final old = LedgerBook.blank();
        const id = 'qa-bank-legacy';
        final icon = photo ? 20 : 3;
        old.accounts.add(
          Account(
            id,
            '建行旧卡',
            84365,
            type: AccountType.debit,
            tail: '0098',
            icon: icon,
            emblem: photo ? png : '',
            network: CardNetwork.visa,
          ),
        );
        final data = encodeBook(old);
        expect((data['accounts'] as List).single, isNot(contains('bank')));
        final imported = decodeBook(data).card(id)!;
        expect(imported.bank, isNull);
        b.accounts.insert(0, imported);
        b.touch();
        final posted = b.postEntry(
          const Entry(
            0,
            '09:15',
            '旧卡早餐',
            1350,
            Kind.food,
            account: id,
            categoryId: 'food',
          ),
        );
        final records = b.records.length;
        expect(b.balance(id), 83015);
        await _search(t, '账户管理');
        await _edit(t, id);
        expect(_value(t, 'bank-name'), imported.name);
        expect(_value(t, 'bank-tail'), '0098');
        if (!photo) {
          expect(_within(_key('card-bank'), find.text(_bank)), findsOneWidget);
        }
        await _tap(t, _key('card-save'));
        final stored = b.card(id)!;
        expect(_key('manage-account-$id').hitTestable(), findsOneWidget);
        expect(
          (stored.name, stored.type, stored.tail, stored.network),
          ('建行旧卡', AccountType.debit, '0098', CardNetwork.visa),
        );
        expect(
          (stored.bank, stored.icon, stored.emblem),
          (null, icon, photo ? png : ''),
        );
        expect(
          (b.balance(id), stored.opening, b.records.length),
          (83015, 84365, records),
        );
        expect(
          (b.records[posted.id]!.account, b.records[posted.id]!.raw),
          (id, 1350),
        );
        final before = jsonEncode(encodeBook(b));
        await _edit(t, id);
        await _selectBank(t, icbc: true);
        await _enter(t, 'bank-name', '取消本次修改');
        await _network(t, CardNetwork.mastercard);
        await back(t);
        expect(_key('manage-account-$id').hitTestable(), findsOneWidget);
        expect(jsonEncode(encodeBook(b)), before);
      },
    );
  }
}
