import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show Amount, Overview;
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;

void main() {
  setUp(() => setBookDay(sampleDay));
  Finder key(String id) => find.byKey(Key(id));
  Future<void> tap(WidgetTester t, String id) async {
    await t.tap(key(id));
    await t.pumpAndSettle();
  }

  Future<LedgerBook> start(
    WidgetTester t, {
    int offset = -40,
    int extra = 0,
  }) async {
    await boot(t, classic: true, night: true, size: const Size(360, 780));
    final dynamic owner = t.state(find.byType(Overview));
    final book = LedgerBook.blank(demo: true);
    book.budget = 10000;
    final purchase = book.postEntry(
      Entry(
        offset,
        '08:00',
        '原消费',
        3500,
        Kind.market,
        account: '',
        categoryId: 'market',
      ),
    );
    book.refund(purchase, 2600, day: 0, time: '08:30', account: '');
    if (extra > 0) {
      book.add(
        Entry(
          0,
          '08:40',
          '早餐',
          extra,
          Kind.food,
          account: '',
          categoryId: 'food',
        ),
      );
    }
    owner.change(() {
      owner.book = book;
    });
    await t.pumpAndSettle();
    return book;
  }

  for (final (day, extra, expected) in [
    (0, 0, 900),
    (-40, 0, -2600),
    (-40, 3000, 400),
    (-40, 2600, 0),
  ]) {
    testWidgets(
      'a $day purchase and $extra other spend keep refunds signed on the ticket and in budget',
      (t) async {
        final book = await start(t, offset: day, extra: extra);
        final b = book.postedBudget(weekly: false);
        expect(b.spent, expected);
        expect(b.left, 10000 - expected);
        expect(t.widget<Amount>(key('ticket-value-0')).fen, expected);
        if (expected < 0) {
          final value = find.descendant(
            of: key('ticket-value-0'),
            matching: find.byType(RichText),
          );
          expect(
            t.widget<RichText>(value).text.toPlainText(),
            startsWith('−¥'),
          );
        }
      },
    );
  }

  testWidgets(
    'a refund day on the calendar survives zoom and respects privacy',
    (t) async {
      final b = await start(t);
      b.add(
        const Entry(
          -1,
          '09:40',
          '饮料',
          200,
          Kind.food,
          account: '',
          categoryId: 'food',
        ),
      );
      await tap(t, 'tab-1');
      final finder = find.semantics.byLabel(RegExp('12月29日.*净支出 −¥26.00'));
      expect(finder.evaluate(), isNotEmpty);
      Future<void> level(String label) async {
        await t.tap(
          find.descendant(
            of: key('calendar-levels'),
            matching: find.text(label),
          ),
        );
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      }

      await level('年');
      await level('月');
      await tap(t, 'tab-0');
      await tap(t, 'drawer-grip');
      await tap(t, 'toggle-amounts');
      await tap(t, 'tab-1');
      expect(finder.evaluate(), isEmpty);
      expect(
        find.semantics.byLabel(RegExp('12月29日.*26.00')).evaluate(),
        isEmpty,
      );
    },
  );

  testWidgets('a net credit cannot turn into a positive report headline', (
    t,
  ) async {
    await start(t);
    await tap(t, 'tab-3');
    final headline = find.byWidgetPredicate((w) => w is Amount && w.size == 39);
    expect(t.widget<Amount>(headline).fen, -2600);
    final figure = find.descendant(
      of: headline,
      matching: find.byType(RichText),
    );
    expect(t.widget<RichText>(figure).text.toPlainText(), startsWith('−¥'));
    expect(t.takeException(), isNull);
  });
}
