import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show ClassicInsights;
import 'package:ledger/period.dart';

import 'book_test.dart' show basic;

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));

  Entry coffee(int day, int amount) =>
      Entry(day, '09:15', '双杯咖啡', amount, Kind.coffee, account: 'a');

  test('tips label the statement period and average by receipt', () {
    final b = basic()..statementDay = 25;
    ClassicInsights inspect() => ClassicInsights(b, SpendingIndex(b.all));
    b.add(coffee(dayOffset(DateTime(2026, 11, 27)), 800));
    b.add(coffee(-1, 1100));
    b.add(coffee(0, 1300));
    final advice = inspect();
    expect(advice.find('change')!.title, contains('上期同期'));
    expect(advice.find('drinks')!.title, '本期咖啡奶茶 · 2 笔');
    expect(advice.find('drinks')!.note, '共 ¥24.00 · 平均每笔 ¥12.00');
    b.statementDay = 1;
    expect(inspect().find('drinks')!.title, '本月咖啡奶茶 · 2 笔');
  });

  test('a refund reduces spending but never counts as another order', () {
    final b = basic();
    ClassicInsights inspect() => ClassicInsights(b, SpendingIndex(b.all));
    final purchase = b.add(coffee(-1, 1900));
    b.refund(purchase, 500, day: 0, time: '09:45', account: 'a');
    expect(inspect().find('drinks'), isNull);
    b.add(coffee(0, 500));
    final tip = inspect().find('drinks')!;
    expect(tip.title, '本月咖啡奶茶 · 2 笔');
    expect(tip.note, '净支出 ¥19.00 · 退款 1 笔');
    expect(tip.rows, hasLength(3));
  });
}
