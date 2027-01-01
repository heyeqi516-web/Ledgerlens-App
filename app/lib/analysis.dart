part of 'book.dart';

typedef SpendingGroup = ({String label, Entries rows, int sum});
typedef CurrencyTotal = ({
  String code,
  Entries rows,
  int original,
  int converted,
  int notQuoted,
});
typedef Comparison = ({
  String label,
  int current,
  int previous,
  Entries rows,
  Entries before,
});
typedef TrendBin = ({
  String label,
  DaySpan range,
  int paid,
  int received,
  int due,
});

/// Shared by overview and desktop. A month budget follows the calendar,
/// independently of the optional payday anchor in reports.
enum BudgetCycle {
  week,
  month;

  static const preference = 'budget.focus';
  static BudgetCycle read(Json preferences) =>
      preferences[preference] == week.name ? week : month;
  int limit(LedgerBook book) => this == week ? book.weekBudget : book.budget;
  DaySpan span(LedgerBook book, int day) => this == week
      ? book.rangeFor(Period.week, anchor: day)
      : Period.month.at(day);
}

class BudgetStatus {
  const BudgetStatus(this.limit, this.spent, this.span);
  final int limit, spent;
  final DaySpan span;
  bool get enabled => limit > 0;
  bool get over => enabled && spent > limit;
  int get left => limit - spent;
  int? get perDay => !enabled || span.end < 0
      ? null
      : (math.max(0, left) / (span.end - math.max(0, span.start) + 1)).round();
  double get ratio => enabled ? math.max(0, spent) / limit : 0;
}

extension Analysis on LedgerBook {
  DaySpan rangeFor(Period period, {int anchor = 0, int shift = 0}) =>
      period == Period.month
      ? statement(anchor, shift: shift)
      : period.at(anchor, shift: shift, weekStart: weekStart);

  DaySpan summaryMonth(DateTime d) =>
      _statementMonth(d.year, d.month).within(firstDay, lastDay);
  DateTime get currentSummary => monthOf(0);
  String rootLabel(Entry e) {
    final cat = category(categoryKey(e));
    return cat != null && cat.parent.isNotEmpty
        ? category(cat.parent)?.name ?? cat.name
        : cat?.name ?? e.category;
  }

  Map<String, int> allocations(DaySpan span, {bool posted = false}) {
    final sums = <String, FenTotal>{};
    final parents = {
      for (final c in categories)
        if (c.parent.isNotEmpty) c.id: c.parent,
    };
    for (final e in records.values) {
      if (!e.budgetExpense || !span.contains(e.day)) continue;
      final key = categoryKey(e);
      final root = parents[key] ?? key;
      (sums[root] ??= FenTotal()).add(e, reporting: posted ? this : null);
    }
    return sums.map((key, total) => MapEntry(key, total.value));
  }

  BudgetStatus budgetStatus({
    bool weekly = false,
    int anchor = 0,
    String? categoryId,
  }) {
    final period = weekly
        ? rangeFor(Period.week, anchor: anchor)
        : Period.month.at(anchor);
    return BudgetStatus(
      categoryId != null
          ? caps[categoryId] ?? 0
          : weekly
          ? weekBudget
          : budget,
      spent(period, categoryId: categoryId),
      period,
    );
  }

  List<SpendingGroup> groupSpending(
    Entries rows,
    String Function(Entry) key, {
    bool posted = false,
  }) {
    final groups = <String, Entries>{};
    for (final row in rows) {
      (groups[key(row)] ??= []).add(row);
    }
    final list = [
      for (final g in groups.entries)
        (
          label: g.key,
          rows: g.value,
          sum: posted ? postedTotal(g.value) : preciseSum(g.value),
        ),
    ];
    list.sort((a, b) => b.sum.compareTo(a.sum));
    return list;
  }

  List<CurrencyTotal> byUnit(
    Entries rows, {
    bool net = false,
    bool posted = false,
  }) {
    final sorted = groupSpending(rows, (e) => e.unit, posted: posted);
    return [
      for (final g in sorted)
        (
          code: g.label,
          rows: g.rows,
          original: g.rows.fold<int>(
            0,
            (sum, e) => sum + (net && !e.income ? -e.raw : e.raw),
          ),
          converted: !net
              ? g.sum
              : posted
              ? postedTotal(g.rows, net: true)
              : preciseSum(g.rows, net: true),
          notQuoted: g.rows
              .where((e) => !e.hasQuote && (!posted || e.unit != base))
              .length,
        ),
    ];
  }

  /// An analysis of the change in total spending needs both periods.
  /// Current-period lists, by contrast, should never link to an empty group.
  List<Comparison> changes(
    Entries rows,
    Entries prior, {
    bool posted = false,
    bool includePreviousOnly = false,
  }) {
    final old = {
      for (final g in groupSpending(prior, rootLabel, posted: posted))
        g.label: g,
    };
    final current = groupSpending(rows, rootLabel, posted: posted);
    final present = includePreviousOnly
        ? {for (final g in current) g.label}
        : const <String>{};
    final result = <Comparison>[
      for (final g in current)
        (
          label: g.label,
          current: g.sum,
          previous: old[g.label]?.sum ?? 0,
          rows: g.rows,
          before: old[g.label]?.rows ?? [],
        ),
      if (includePreviousOnly)
        for (final g in old.values)
          if (!present.contains(g.label))
            (
              label: g.label,
              current: 0,
              previous: g.sum,
              rows: <Entry>[],
              before: g.rows,
            ),
    ];
    result.sort(
      (a, b) => (b.current - b.previous).compareTo(a.current - a.previous),
    );
    return result;
  }

  List<TrendBin> trend(
    DaySpan span,
    SpendingIndex stats, {
    String target = 'CNY',
  }) {
    final periods = <(DaySpan, String)>[];
    final d = dateAt(span.start);
    if (span == summaryMonth(d)) {
      for (int i = -5; i <= 0; i++) {
        final m = DateTime(d.year, d.month + i);
        if (m.year < 1900) continue;
        periods.add((summaryMonth(m), '${m.month}月'));
      }
    } else if (span == Period.year.at(span.start) ||
        span == Period.quarter.at(span.start)) {
      for (int i = 0; i < (span.length > 95 ? 12 : 3); i++) {
        final m = DateTime(d.year, d.month + i);
        periods.add((Period.month.at(dayOffset(m)), '${m.month}'));
      }
    } else {
      final step = (span.length / 7).ceil();
      for (int n = span.start; n <= span.end; n += step) {
        final m = dateAt(n);
        periods.add((
          DaySpan(n, math.min(span.end, n + step - 1)),
          step == 1
              ? week(m).substring(1)
              : step > 365
              ? '${m.year % 100}年'
              : '${m.month}/${m.day}',
        ));
      }
    }
    return [
      for (final (r, label) in periods)
        (
          label: label,
          range: r,
          paid: stats.sum(r, 0),
          received: stats.sum(r, 1),
          due: r.end < 0 || r.length > 370
              ? 0
              : scheduledExpense(math.max(0, r.start), r.end, target: target),
        ),
    ];
  }

  // Project future charges as a basket. A cent of rounding for each charge
  // can otherwise accumulate across currencies or frequent recurring plans.
  // Posted transactions never pass through this path.
  int costOf(Iterable<Entry> bills, {int divisor = 1, String target = 'CNY'}) {
    if (divisor <= 0) throw ArgumentError.value(divisor, 'divisor');
    final totals = <String, BigInt>{};
    for (final e in bills) {
      final known = rate(e.unit) != null;
      final unit = known ? e.unit : 'CNY';
      final amount = BigInt.from(known ? e.raw : e.fen);
      totals[unit] = (totals[unit] ?? BigInt.zero) + amount;
    }
    var total = ExactMinor._whole(0);
    for (final pair in totals.entries) {
      final native = ExactMinor._(pair.value, BigInt.one);
      total = total._combine(_valuation(native, pair.key, target)!);
    }
    return _roundedRatio(total._n, total._d * BigInt.from(divisor));
  }

  int scheduledExpense(int start, int end, {String target = 'CNY'}) => costOf(
    plans.values
        .where((p) => p.intent == Flow.expense && !p.paused)
        .expand((p) => occurrences(p, start, end)),
    target: target,
  );
}
