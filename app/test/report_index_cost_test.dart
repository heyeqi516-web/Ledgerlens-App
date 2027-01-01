import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show ClassicStatement;
import 'package:ledger/period.dart';

class _Reads extends ListBase<Entry> {
  _Reads(this.rows);
  final Entries rows;
  int visits = 0;
  @override
  int get length => rows.length;
  @override
  set length(int value) => throw UnsupportedError('read only');
  @override
  Entry operator [](int i) {
    visits++;
    return rows[i];
  }

  @override
  void operator []=(int i, Entry value) => throw UnsupportedError('read only');
}

class _History extends LedgerBook {
  _History() : super.blank() {
    accounts.addAll([Account('a', '甲', 100000), Account('b', '乙', 0)]);
    budget = 120000;
    weekBudget = 45000;
    weekStart = 5;
    statementDay = 26;
  }

  int visited = 0;
  @override
  Iterable<Entry> budgetRows(
    DaySpan span, {
    String? categoryId,
    Iterable<Entry>? candidates,
  }) => super.budgetRows(
    span,
    categoryId: categoryId,
    candidates: (candidates ?? records.values).map((e) {
      visited++;
      return e;
    }),
  );
}

Entry _move(int day) => Entry(
  day,
  '11:00',
  '转账',
  1,
  Kind.home,
  account: 'a',
  to: 'b',
  flow: Flow.transfer,
);

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));

  test('scrubbing and changing periods do not revisit unrelated history', () {
    final book = _History();
    for (int i = 0; i < 4096; i++) {
      book.add(_move(-100 - i));
    }
    book.add(const Entry(-25, '08:00', '午餐', 1000, Kind.food, account: 'a'));
    final source = _Reads(book.all);
    final index = SpendingIndex(source);
    index.budgetOnly.forBook(book);
    source.visits = 0;
    book.visited = 0;
    for (int i = -20; i <= 0; i++) {
      final hovered = ClassicStatement(book, index, DaySpan(-28, i));
      expect(hovered.covered, i + 26);
      expect(hovered.daily, (1000 / (i + 26)).round());
      final report = ClassicStatement(
        book,
        index,
        book.rangeFor(Period.week, anchor: i),
      );
      expect(report.budget.limit, book.weekBudget);
    }
    expect((source.visits, book.visited), (0, 0));
  });

  test('a refund or an excluded expense counts even when older rows are plans and transfers', () {
    final book = _History();
    for (final oldest in const [
      Entry(
        -12,
        '08:00',
        '退款',
        -50,
        Kind.food,
        account: 'a',
        link: 'refund:old',
      ),
      Entry(
        -12,
        '08:00',
        '自费',
        50,
        Kind.food,
        account: 'a',
        excludeBudget: true,
      ),
    ]) {
      final index = SpendingIndex([
        const Entry(
          -4,
          '10:00',
          '工资',
          2600,
          Kind.pay,
          account: 'b',
          flow: Flow.income,
        ),
        oldest,
        _move(-30),
        const Entry(
          -60,
          '08:00',
          '待扣',
          50,
          Kind.food,
          account: 'a',
          flow: Flow.planned,
        ),
      ]);
      expect(
        index.firstPostingDay,
        index.source.reversed.firstWhere((e) => e.counts).day,
      );
      expect(ClassicStatement(book, index, const DaySpan(-70, 0)).covered, 13);
    }
  });

  test('indexed reports match posted budgets and original coverage through ledger changes', () {
    final book = _History();
    void check() {
      final source = SpendingIndex(book.all);
      final first = source.source.reversed.where((e) => e.counts).firstOrNull;
      final display = source.forBook(book);
      for (final day in [-80, -60, -32, -19, -2, -1, 0]) {
        final entries = book.on(day);
        final span = DaySpan(day, day);
        expect(
          display.sum(span, 0),
          book.postedTotal(entries.where((e) => e.flow == Flow.expense)),
        );
        expect(
          display.sum(span, 1),
          book.postedTotal(entries.where((e) => e.income)),
        );
      }
      for (final range in [
        book.rangeFor(Period.week),
        book.rangeFor(Period.month),
        Period.month.at(0),
        book.rangeFor(Period.week, shift: -1),
        const DaySpan(-86, -31),
        const DaySpan(1, 8),
      ]) {
        final report = ClassicStatement(book, source, range);
        final old = book.postedBudget(
          weekly: report.period == Period.week,
          anchor: range.contains(0) ? 0 : range.start,
        );
        final start = math.max(range.start, first?.day ?? range.start);
        expect(report.covered, math.max(1, math.min(0, range.end) - start + 1));
        expect(
          (report.budget.limit, report.budget.spent, report.budget.span),
          (old.limit, old.spent, old.span),
        );
      }
    }

    check();
    book.add(_move(-80));
    book.add(
      const Entry(
        -60,
        '08:00',
        '待扣',
        50,
        Kind.food,
        account: 'a',
        flow: Flow.planned,
      ),
    );
    check();
    book.add(
      const Entry(
        -19,
        '08:00',
        '收入',
        200,
        Kind.pay,
        account: 'b',
        flow: Flow.income,
      ),
    );
    check();
    final old = book.add(
      const Entry(-32, '08:00', '退货', 555, Kind.market, account: 'a'),
    );
    book.refund(old, 350, day: -2, time: '09:00', account: 'b');
    final excluded = book.add(
      const Entry(
        -1,
        '12:00',
        '不计预算',
        125,
        Kind.food,
        account: 'a',
        excludeBudget: true,
      ),
    );
    book.refund(excluded, 100, day: 0, time: '12:00', account: 'a');
    check();
    book.rates['USD'] = const Quote(6675000, '2026-12-29', '示例');
    book.base = 'USD';
    book.touch();
    check();
    book.add(const Entry(0, '08:00', '小额', 7, Kind.food, account: 'a'));
    check();
  });
}
