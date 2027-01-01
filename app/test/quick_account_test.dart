import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show Overview;
import 'package:material_ui/material_ui.dart' hide Flow;

import 'classic_templates_test.dart' show reveal, pop;
import 'overview_test.dart' show boot;
import 'posting_test.dart' show tap;

void main() {
  setUp(() => setBookDay(sampleDay));
  testWidgets(
    'ask each time survives restore, cancellation and one exact debit',
    (t) async {
      await boot(t, classic: true);
      final dynamic o = t.state(find.byType(Overview));
      final LedgerBook b = o.book;
      final coffee = b.templates.firstWhere((item) => item.entry.raw == 1590);
      final id = coffee.entry.id;
      final before = b.records.length;
      final balance = b.balance('微信');
      await tap(t, const Key('drawer-grip'));
      await tap(t, '随手记');
      await tap(t, Key('quick-edit-$id'));
      await reveal(t, 'quick-each-time');
      await reveal(t, 'quick-save');
      expect(coffee.askAccount, isTrue);
      expect(coffee.entry.account, isEmpty);
      final restored = decodeBook(encodeBook(b));
      expect(
        restored.templates.singleWhere((it) => it.entry.id == id).askAccount,
        isTrue,
      );
      await pop(t);
      await tap(t, Key('quick-$id'));
      expect(find.byKey(const Key('choose-account-微信')), findsOneWidget);
      expect(find.byKey(const Key('choose-account-美国区')), findsNothing);
      await pop(t);
      expect(b.records.length, before);
      expect(b.balance('微信'), balance);
      await tap(t, Key('quick-$id'));
      await reveal(t, 'choose-account-微信');
      expect(b.records.length, before + 1);
      expect(b.balance('微信'), balance - 1590);
      expect(coffee.entry.account, isEmpty);
      await t.pump(const Duration(seconds: 7));
    },
  );

  testWidgets(
    'existing direct and unbound templates never acquire a new prompt',
    (t) async {
      await boot(t, classic: true);
      final dynamic o = t.state(find.byType(Overview));
      final LedgerBook b = o.book;
      final before = b.records.length;
      final item = b.templates.first;
      await tap(t, const Key('drawer-grip'));
      await tap(t, Key('quick-${item.entry.id}'));
      expect(b.records.length, before + 1);
      final existing = b.computeChanges();
      o.mutate(() {
        item.entry = item.entry.copy(account: '');
      });
      await t.pumpAndSettle();
      final copy = decodeBook(encodeBook(b));
      expect(copy.templates.first.askAccount, isFalse);
      await t.pump(const Duration(seconds: 7));
      await tap(t, Key('quick-${item.entry.id}'));
      expect(b.records.length, before + 2);
      expect(b.computeChanges(), existing);
      await t.pump(const Duration(seconds: 7));
    },
  );
}
