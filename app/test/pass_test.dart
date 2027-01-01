import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Flow;
import 'package:ledger/main.dart' show Overview, device;
import 'package:ledger/book.dart';

import 'overview_test.dart' show boot;
import 'classic_ui_test.dart' show back, openAction;
import 'posting_test.dart' show tap;

LedgerBook bookOf(WidgetTester t) {
  final dynamic state = t.state(find.byType(Overview, skipOffstage: false));
  return state.book as LedgerBook;
}

Future<void> showAndTap(WidgetTester t, Object id) async {
  final f = id is Key ? find.byKey(id) : find.text(id as String).last;
  await Scrollable.ensureVisible(t.element(f), alignment: .5);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> setField(WidgetTester t, String key, String input) async {
  await t.enterText(find.byKey(Key(key)), input);
  await t.pumpAndSettle();
}

const png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
void main() {
  test('card faces, ledger and quotes share the same currency marks', () {
    expect(cash(12000, 'TWD'), r'NT$120.00');
    expect(cash(-10800, 'MYR'), '−RM108.00');
    expect(cash(1863, 'CAD'), r'CA$18.63');
    expect(cash(123, 'JPY'), 'JP¥123');
    expect(cash(705, 'HKD'), r'HK$7.05');
  });
  testWidgets(
    'resume a bank draft within six seconds, select credit, find a bank by its abbreviation and post a liability',
    (t) async {
      await boot(t, classic: true, size: const Size(360, 720));
      final book = bookOf(t);
      await openAction(t, '添加账户');
      await setField(t, 'bank-name', '我的信用账户');
      await setField(t, 'bank-tail', '1002');
      await showAndTap(t, const Key('account-kind-credit'));
      await back(t);
      await t.pump(const Duration(milliseconds: 5050));
      await tap(t, '接着填');
      expect(find.text('我的信用账户'), findsWidgets);
      await showAndTap(t, const Key('card-balance'));
      for (final c in '120.4'.split('')) {
        await tap(t, Key('amount-$c'));
      }
      await tap(t, '完成');
      await showAndTap(t, '内置图标');
      await setField(t, 'issuer-search', 'ICBC');
      expect(find.text('工商银行'), findsOneWidget);
      expect(find.text('交通银行'), findsNothing);
      await tap(t, const Key('issuer-16'));
      await showAndTap(t, const Key('card-styles-toggle'));
      await showAndTap(t, const Key('card-style-3'));
      await showAndTap(t, const Key('card-save'));
      final a = book.accounts.singleWhere((a) => a.name == '我的信用账户');
      expect(
        (a.type, a.tail, a.icon, a.style, a.opening),
        (AccountType.credit, '1002', 16, 3, -12040),
      );
      expect(book.balance(a.id), -12040);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'a local gallery emblem and MYR survive compact night-mode account creation',
    (t) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        device,
        (call) async => call.method == 'pickEmblem' ? png : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(device, null));
      await boot(
        t,
        classic: true,
        size: const Size(320, 667),
        night: true,
        scale: 1.45,
      );
      final book = bookOf(t);
      await openAction(t, '添加账户');
      await setField(t, 'bank-name', '旅行卡');
      await showAndTap(t, '更多币种');
      await setField(t, 'bank-currency-search', 'myr');
      await t.tap(find.textContaining('MYR').last);
      await t.pumpAndSettle();
      await showAndTap(t, '选择图标');
      await showAndTap(t, const Key('mark-photo'));
      await showAndTap(t, const Key('card-save'));
      final a = book.accounts.singleWhere((a) => a.name == '旅行卡');
      expect((a.unit, a.emblem), ('MYR', png));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'cancel, confirm unchanged, and hide a negative bank balance without a spurious correction',
    (t) async {
      await boot(t, classic: true, size: const Size(360, 760));
      final book = bookOf(t);
      await tap(t, 4);
      await t.tapAt(
        t.getTopLeft(find.byKey(const Key('bank-2'))) + const Offset(56, 27),
      );
      await t.pumpAndSettle();
      final a = book.card('支付宝')!;
      await showAndTap(t, '调余额');
      await tap(t, const Key('amount-5'));
      await tap(t, const Key('amount-sign'));
      await tap(t, '完成');
      expect(book.balance(a.id), -500);
      final count = book.records.length;
      await tap(t, '调余额');
      await tap(t, '完成');
      expect(book.balance(a.id), -500);
      await tap(t, '调余额');
      await tap(t, const Key('amount-2'));
      await back(t);
      expect(book.balance(a.id), -500);
      final dynamic host = t.state(find.byType(Overview));
      host.change(() {
        host.hidden = true;
      });
      await t.pumpAndSettle();
      await tap(t, '调余额');
      expect(find.textContaining('5.00', findRichText: true), findsNothing);
      await tap(t, '完成');
      expect((book.balance(a.id), book.records.length), (-500, count));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'a linked edit leaves opening and history intact, creates one adjustment and never replays it',
    (t) async {
      await boot(t, classic: true, size: const Size(360, 736));
      final book = bookOf(t);
      await tap(t, 4);
      await t.tapAt(
        t.getTopLeft(find.byKey(const Key('bank-2'))) + const Offset(56, 27),
      );
      await t.pumpAndSettle();
      final start = book.card('支付宝')!.opening;
      final count = book.records.length;
      await showAndTap(t, '编辑');
      await showAndTap(t, const Key('card-balance'));
      await tap(t, const Key('amount-7'));
      await tap(t, '完成');
      await showAndTap(t, const Key('card-save'));
      expect(
        (book.balance('支付宝'), book.card('支付宝')!.opening, book.records.length),
        (700, start, count + 1),
      );
      await showAndTap(t, '编辑');
      await showAndTap(t, const Key('card-save'));
      expect(book.records.length, count + 1);
      expect(book.balance('支付宝'), 700);
      expect(t.takeException(), isNull);
    },
  );
}
