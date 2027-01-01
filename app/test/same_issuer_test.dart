import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/storage.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;
import 'classic_ui_test.dart' show openAction;
import 'pass_test.dart' show setField, showAndTap, bookOf;

void main() {
  setUp(() => setBookDay(sampleDay));
  testWidgets(
    'issue 1: preview and save two cards from the same bank, then transfer and restore',
    (t) async {
      await boot(t, classic: true);
      final b = bookOf(t);
      for (final (tail, name) in [
        ('1234', '建设银行'),
        ('6789', '建设银行 · 6789'),
        ('', '建设银行 · 2'),
      ]) {
        await openAction(t, '添加账户');
        await setField(t, 'bank-name', '建设银行');
        if (tail.isNotEmpty) await setField(t, 'bank-tail', tail);
        expect(
          find.descendant(
            of: find.byKey(const Key('pass-preview')),
            matching: find.text(name),
          ),
          findsOneWidget,
        );
        await showAndTap(t, const Key('card-save'));
        expect(b.accounts.last.name, name);
        expect(b.accounts.last.tail, tail);
      }
      final cards = b.accounts.where((a) => a.name.startsWith('建设银行')).toList();
      expect(cards.map((a) => a.id).toSet(), hasLength(3));
      b.transfer(cards[0].id, cards[1].id, 950, day: 0, time: '13:32');
      final reloaded = Library.preview(Library.export(b));
      expect(reloaded.balance(cards[0].id), -950);
      expect(reloaded.balance(cards[1].id), 950);
      expect(reloaded.balance(cards[2].id), 0);
      expect(reloaded.card(cards[0].id)!.name, '建设银行');
      expect(reloaded.card(cards[1].id)!.name, '建设银行 · 6789');
      expect(t.takeException(), isNull);
    },
  );
  test('collisions keep other cards stable including archived, credit and equal endings', () {
    final b = LedgerBook.blank();
    final old = Account(
      'a',
      '建行',
      0,
      type: AccountType.bank,
      tail: '1234',
      archived: true,
    );
    final next = Account(
      'b',
      '建行 · 1234',
      0,
      type: AccountType.bank,
      tail: '1234',
    );
    b.accounts.addAll([old, next]);
    expect(b.accountLabel('建行', AccountType.credit, '1234'), '建行 · 2');
    expect(b.accountLabel(' 建行 ', AccountType.bank, '9876'), '建行 · 9876');
    expect(
      b.accountLabel(next.name, AccountType.bank, '9876', editing: next),
      '建行 · 9876',
    );
    expect(b.accountLabel('建行', AccountType.bank, '1234', editing: old), '建行');
    expect(b.accountLabel('建行', AccountType.pocket, ''), isNull);
    final long = '${'银' * 40}🌐123456';
    b.accounts.add(Account('c', long, 0));
    final short = b.accountLabel(long, AccountType.debit, '9876')!;
    expect(short.length, lessThanOrEqualTo(48));
    expect(short, endsWith(' · 9876'));
    expect(short.contains('�'), isFalse);
  });
  test('old, cleared and chosen bank states survive export independently', () {
    final b = LedgerBook.blank();
    b.accounts.addAll([
      Account(
        'legacy',
        '旧卡',
        10,
        type: AccountType.debit,
        icon: 3,
        tail: '0018',
      ),
      Account(
        'cleared',
        '工行出差',
        20,
        type: AccountType.credit,
        bank: '',
        network: CardNetwork.mastercard,
      ),
      Account(
        'selected',
        '生活费',
        30,
        type: AccountType.bank,
        bank: '工商银行',
        network: CardNetwork.unionPay,
      ),
    ]);
    final first = encodeBook(b);
    expect(
      (first['accounts'] as List)
          .firstWhere((a) => a['id'] == 'legacy')
          .containsKey('bank'),
      isFalse,
    );
    final next = Library.preview(Library.export(b));
    expect(next.card('legacy')!.bank, isNull);
    expect(next.card('legacy')!.icon, 3);
    expect(next.card('cleared')!.bank, '');
    expect(next.card('selected')!.bank, '工商银行');
    expect(next.card('selected')!.network, CardNetwork.unionPay);
    expect(encodeBook(next), first);
    (first['accounts'] as List).last['bank'] = '银' * 49;
    expect(() => decodeBook(first), throwsFormatException);
  });
}
