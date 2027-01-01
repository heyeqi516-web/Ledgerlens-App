import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart';
import 'package:ledger/period.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;
import 'posting_test.dart' show tap;

Finder k(String name) => find.byKey(Key(name));

void main() {
  setUp(() => setBookDay(sampleDay));
  test('credit dates respect shorter months, leap years and today', () {
    addTearDown(() => setBookDay(sampleDay));
    setBookDay(DateTime(2027, 2, 1));
    expect(nextCardDue(31), DateTime(2027, 2, 28));
    setBookDay(DateTime(2028, 2, 29));
    expect(nextCardDue(31), DateTime(2028, 2, 29));
    expect(nextCardDue(29), DateTime(2028, 2, 29));
    expect(nextCardDue(28), DateTime(2028, 3, 28));
    setBookDay(DateTime(2027, 12, 31));
    expect(nextCardDue(1), DateTime(2028, 1, 1));
    expect(() => nextCardDue(0), throwsRangeError);
  });

  testWidgets('credit limit and utilization appear only after peeling', (
    t,
  ) async {
    await boot(t, classic: true, size: const Size(360, 856));
    (t.state(find.byType(Overview)) as dynamic).prefs['film'] = true;
    await tap(t, 4);
    await t.tapAt(t.getTopLeft(k('bank-1')) + const Offset(34, 22));
    await t.pumpAndSettle();
    final peel = k('peel-工行信用卡');
    expect(peel, findsOneWidget);
    expect(k('credit-usage'), findsNothing);
    expect(find.textContaining('已用 10%'), findsNothing);
    await t.timedDrag(
      peel,
      const Offset(-224, 0),
      const Duration(milliseconds: 380),
    );
    await t.pumpAndSettle();
    await t.ensureVisible(k('credit-usage'));
    await t.pumpAndSettle();
    expect(find.text('额度 ¥20,000 · 已用 10%'), findsOneWidget);
    expect(find.text('¥18,074.00'), findsOneWidget);
    expect(
      t.widget<FractionallySizedBox>(k('credit-usage')).widthFactor,
      closeTo(.0963, .0001),
    );
    final dynamic state = t.state(find.byType(Overview));
    state.change(() => state.hidden = true);
    await t.pumpAndSettle();
    expect(k('credit-usage'), findsNothing);
    expect(find.textContaining('已用 10%'), findsNothing);
    expect(t.takeException(), isNull);
  });

  test('F31 card previews use both endpoints once, in journal order, and invalidate on edit', () {
    final b = LedgerBook.showcase();
    void verify() {
      final until = dayOffset(DateTime(today.year, today.month + 2, 0));
      for (final a in b.accounts) {
        final view = b.cardActivity(a);
        final rows = b.all.where((e) => e.involves(a.id)).toList();
        final history = rows.where((e) => !e.planned);
        final bills = rows.reversed.where(
          (e) => e.planned && e.intent == Flow.expense && e.day <= until,
        );
        expect(view.history, history.take(5));
        expect(view.bills, bills.take(3));
        expect(view.postedCount, history.length);
        expect(view.pendingCount, bills.length);
      }
    }

    verify();
    final added = b.add(
      const Entry(
        0,
        '23:58',
        '晚餐',
        1150,
        Kind.food,
        account: '支付宝',
        categoryId: 'food',
      ),
    );
    expect(b.cardActivity(b.card('支付宝')!).history.first, same(added));
    verify();
    b.remove(added);
    verify();
  });

  test(
    'native card totals exclude transfers and remain independent of repricing',
    () {
      final book = LedgerBook.showcase();
      final store = book.card('美国区')!;
      expect(store.track, isFalse);
      final first = book.cardActivity(store);
      expect(first.spent, 7095);
      expect(first.earned, 0);
      expect(first.next?.title, 'YouTube Premium');
      expect(book.cardActivity(store), same(first));
      final addition = book.add(
        const Entry(
          0,
          '11:00',
          '软件',
          1869,
          Kind.cloud,
          account: '美国区',
          unit: 'USD',
          nativeAmount: 280,
        ),
      );
      expect(book.cardActivity(store).spent, 7375);
      book.remove(addition);
      book.rates.remove('USD');
      book.touch();
      expect(book.cardActivity(store).spent, 7095);
      expect(book.balance(store.id), 0);
      final credit = book.card('工行信用卡')!;
      expect(book.cardActivity(credit).earned, 0);
      expect(book.all.any((e) => e.transfer && e.involves(credit.id)), isTrue);
    },
  );

  testWidgets(
    'a pass without a balance has a peelable native total and one accessible next card',
    (t) async {
      await boot(t, classic: true, size: const Size(360, 745));
      (t.state(find.byType(Overview)) as dynamic).prefs['film'] = true;
      await tap(t, 4);
      await t.tapAt(t.getTopLeft(k('bank-5')) + const Offset(74, 24));
      await t.pumpAndSettle();
      expect(k('peel-美国区'), findsOneWidget);
      expect(find.text('本月经此支出'), findsOneWidget);
      expect(find.text(r'$70.95'), findsOneWidget);
      expect(find.text('调余额'), findsNothing);
      expect(find.bySemanticsLabel(RegExp('下一张，土耳其区')), findsOneWidget);
      await t.timedDrag(
        k('peel-美国区'),
        const Offset(-214, 0),
        const Duration(milliseconds: 415),
      );
      await t.pumpAndSettle();
      expect(k('peel-美国区'), findsNothing);
      expect(find.text('贴回膜'), findsOneWidget);
      expect(find.textContaining('≈'), findsWidgets);
      final amount = find.descendant(
        of: k('bank-5'),
        matching: find.byType(Amount),
      );
      expect(t.widget<Amount>(amount).unit, 'USD');
      expect(t.widget<Amount>(amount).fen, 7095);
      await t.tap(find.text('贴回膜'));
      await t.pumpAndSettle();
      expect(k('peel-美国区'), findsOneWidget);
      await t.tap(k('bank-6'));
      await t.pumpAndSettle();
      expect(k('peel-土耳其区'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('下一张，招商银行')), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'a hidden overview masks the label and every native amount on a pass',
    (t) async {
      await boot(t, classic: true, size: const Size(360, 745));
      await t.tap(find.text('12月支出'));
      await t.pumpAndSettle();
      final dynamic state = t.state(find.byType(Overview));
      expect(state.hidden, isTrue);
      await tap(t, 4);
      await t.tapAt(t.getTopLeft(k('bank-5')) + const Offset(34, 29));
      await t.pumpAndSettle();
      expect(find.textContaining('70.95'), findsNothing);
      expect(k('peel-美国区'), findsNothing);
      expect(find.bySemanticsLabel(RegExp(r'70\.95')), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
}
