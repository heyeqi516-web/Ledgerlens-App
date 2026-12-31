import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';

void main() {
  test('30-day preview keeps unpaid expenses only, including today', () {
    final b = LedgerBook.blank();
    Entry bill(int day) => Entry(
      day, '10:00', '会员', 990, Kind.music,
      id: 'plan-$day', flow: Flow.planned,
    );
    for (final day in [-1, 0, 29, 30]) {
      final e = bill(day);
      b.plans[e.id] = e;
    }
    b.plans['plan-1'] = bill(1).copy(paused: true);
    b.plans['plan-2'] = bill(2).copy(plannedFlow: Flow.income);
    expect(b.recurringDebits.map((e) => e.day), [0, 29]);
    expect(b.records, isEmpty);
  });
}
