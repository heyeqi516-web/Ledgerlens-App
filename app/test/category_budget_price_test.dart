
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';

import 'overview_test.dart' show boot;
import 'studio_harness.dart' show hit, id, ownerOf;

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));

  Finder under(String key, String part) =>
      find.descendant(of: id(key), matching: find.textContaining(part));

  testWidgets(
    'a missing quote affects only its budgeted parent in both views',
    (t) async {
      await boot(t, classic: true);
      final owner = ownerOf(t);
      final b = LedgerBook.blank(demo: true)..budget = 50000;
      b.caps.addAll({'food': 10000, 'train': 6000});
      b.categories.add(Category('meal', '工作餐', Kind.food, parent: 'food'));
      const old = Entry(
        0,
        '12:05',
        '海外消费',
        0,
        Kind.food,
        categoryId: 'meal',
        account: '',
        unit: 'USD',
        nativeAmount: 1299,
        quoted: false,
      );
      b.add(old, captureQuote: false);
      b.add(
        old.copy(categoryId: 'train', excludeBudget: true),
        captureQuote: false,
      );
      b.add(const Entry(0, '13:18', '地铁', 300, Kind.train, account: ''));
      b.add(const Entry(0, '13:19', '购物', 900, Kind.market, account: ''));
      owner.change(() => owner.book = b);
      await t.pumpAndSettle();
      await hit(t, 'tab-3');
      await t.tapAt(t.getTopLeft(id('classic-budget')) + const Offset(24, 18));
      await t.pumpAndSettle();
      expect(id('classic-month-budget'), findsOneWidget);
      expect(under('classic-month-budget', '剩余 ¥100.00'), findsNothing);
      expect(under('classic-month-budget', '剩余 ¥57.00'), findsOneWidget);
      await hit(t, 'classic-sheet-close');
      await hit(t, 'classic-cap-list');
      expect(under('classic-cap-food', '待折合'), findsOneWidget);
      expect(under('classic-cap-food', '¥0.00'), findsNothing);
      expect(under('classic-cap-food', '剩余'), findsNothing);
      expect(under('classic-cap-train', '剩余 ¥57.00'), findsOneWidget);
      expect(under('classic-cap-market', '本月 ¥9.00'), findsOneWidget);
      expect(under('classic-cap-market', '待折合'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('estimated expenses never turn a known cap into an estimate', (
    t,
  ) async {
    await boot(t, classic: true);
    final owner = ownerOf(t);
    final b = LedgerBook.blank(demo: true)..budget = 72500;
    b.caps['food'] = 14500;
    b.add(
      const Entry(0, '12:01', '午餐', 7250, Kind.food, account: ''),
      captureQuote: false,
    );
    b.rates['USD'] = const Quote(7250000, '', '手动');
    b.base = 'USD';
    owner.change(() => owner.book = b);
    await t.pumpAndSettle();
    await hit(t, 'tab-3');
    await hit(t, 'classic-cap-list');
    expect(under('classic-cap-food', r'花了 ≈$10.00'), findsOneWidget);
    expect(under('classic-cap-food', r'剩余 ≈$10.00'), findsOneWidget);
    expect(under('classic-cap-food', r'≈$20'), findsNothing);
    expect(t.takeException(), isNull);
  });
}
