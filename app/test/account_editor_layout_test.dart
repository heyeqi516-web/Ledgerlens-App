import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'classic_ui_test.dart' show openAction;
import 'overview_test.dart' show boot;
import 'pass_test.dart' show bookOf, showAndTap;
import 'posting_test.dart' show tap;

void main() {
  Finder key(String id) => find.byKey(Key(id));

  testWidgets(
    'locked currencies explain why without offering invalid choices',
    (t) async {
      await boot(t, classic: true, night: true, size: const Size(390, 844));
      final before = bookOf(t).card('支付宝')!.unit;
      await tap(t, 4);
      await t.tapAt(t.getTopLeft(key('bank-2')) + const Offset(56, 27));
      await t.pumpAndSettle();
      await showAndTap(t, '编辑');
      expect(key('card-more-currencies'), findsNothing);
      expect(key('bank-money-USD'), findsNothing);
      await showAndTap(t, const Key('card-locked-currency'));
      expect(find.text('已关联流水或账单，币种不可更改'), findsOneWidget);
      expect(key('bank-currency-search'), findsNothing);
      expect(bookOf(t).card('支付宝')!.unit, before);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'large type keeps account choices and repayment dates reachable',
    (t) async {
      await boot(
        t,
        classic: true,
        night: true,
        size: const Size(320, 640),
        scale: 1.8,
      );
      await openAction(t, '添加账户');
      final gap =
          t.getTopLeft(find.text('币种')).dy -
          t.getBottomLeft(key('card-network')).dy;
      expect(gap, greaterThanOrEqualTo(32));
      for (final id in [
        'account-kind-bank',
        'card-type-toggle',
        'card-bank',
        'card-network',
        'bank-money-CNY',
        'card-more-currencies',
        'card-balance',
      ]) {
        expect(
          t.getSize(key(id)).shortestSide,
          greaterThanOrEqualTo(48),
          reason: id,
        );
      }
      await showAndTap(t, const Key('card-type-toggle'));
      await showAndTap(t, const Key('account-kind-credit'));
      await showAndTap(t, '还款日');
      for (final day in [1, 10, 31]) {
        expect(
          t.getSize(key('card-due-$day')).shortestSide,
          greaterThanOrEqualTo(48),
        );
      }
      await showAndTap(t, const Key('card-due-31'));
      expect(find.text('每月 31 日'), findsOneWidget);
      expect(key('card-save').hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
