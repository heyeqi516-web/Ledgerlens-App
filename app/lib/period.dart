import 'dart:math' as math;

import 'book.dart';

String stamp(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';
DateTime monthOf(int day, [int advance = 0]) {
  final d = dateAt(day);
  return DateTime(d.year, d.month + advance);
}

/// Next payment on the chosen monthly day, including today. Accepting the
/// final day of a shorter month avoids moving a February payment into March.
DateTime nextCardDue(int day) {
  if (day < 1 || day > 31) throw RangeError.range(day, 1, 31, 'day');
  final month = today.month + (day < today.day ? 1 : 0);
  final end = DateTime(today.year, month + 1, 0).day;
  return DateTime(today.year, month, math.min(end, day));
}

int get firstDay => dayOffset(DateTime(1900));
int get lastDay => dayOffset(DateTime(2199, 12, 31));
int? parseDate(String input) {
  final m = RegExp(r'^(\d{4})[-./]?(\d{2})[-./]?(\d{2})$')
      .firstMatch(input.trim());
  if (m == null) return null;
  final y = int.parse(m[1]!), month = int.parse(m[2]!), day = int.parse(m[3]!);
  final d = DateTime(y, month, day);
  if (y < 1900 || y > 2199 || d.year != y || d.month != month || d.day != day) {
    return null;
  }
  return dayOffset(d);
}

enum Period {
  week('本周'),
  month('本月'),
  quarter('本季'),
  year('今年'),
  seven('7 天'),
  thirty('30 天'),
  ninety('90 天');

  const Period(this.label);
  final String label;
  DaySpan at(int day, {int shift = 0, int weekStart = 1}) {
    final d = dateAt(day);
    switch (this) {
      case week:
        final a = day - (d.weekday - weekStart) % 7 + 7 * shift;
        return DaySpan(a, a + 6);
      case month:
      case quarter:
      case year:
        final size = this == month
            ? 1
            : this == quarter
            ? 3
            : 12;
        final start = 1 + (d.month - 1) ~/ size * size + size * shift;
        return DaySpan(
          dayOffset(DateTime(d.year, start)),
          dayOffset(DateTime(d.year, start + size, 0)),
        );
      case seven:
      case thirty:
      case ninety:
        final n = this == seven
            ? 7
            : this == thirty
            ? 30
            : 90;
        return DaySpan(day + shift * n - n + 1, day + shift * n);
    }
  }
}

class DaySpan {
  const DaySpan(this.start, this.end) : assert(start <= end);
  factory DaySpan.between(int a, int b) =>
      DaySpan(math.min(a, b), math.max(a, b));
  final int start, end;
  int get length => end - start + 1;
  bool contains(int d) => d >= start && d <= end;
  bool overlaps(DaySpan days) => start <= days.end && end >= days.start;
  DaySpan get previous => DaySpan(start - length, start - 1);
  DaySpan within(int min, int max) =>
      DaySpan(start.clamp(min, max), end.clamp(min, max));
  DaySpan adjust(int part, int delta, int min, int max) {
    final shift = delta.clamp(min - start, max - end);
    if (part < 0) return DaySpan((start + delta).clamp(min, end), end);
    if (part > 0) return DaySpan(start, (end + delta).clamp(start, max));
    return DaySpan(start + shift, end + shift);
  }

  String get label {
    final a = dateAt(start), b = dateAt(end);
    if (a.year != b.year) {
      return '${stamp(a).replaceAll("-", ".")} – ${stamp(b).replaceAll("-", ".")}';
    }
    final year = a.year == today.year ? '' : '${a.year} 年 ';
    if (start == end) return '$year${shortDate(a)}';
    if (a.month == b.month) return '$year${shortDate(a)} – ${b.day}日';
    return '$year${shortDate(a)} – ${shortDate(b)}';
  }

  @override
  bool operator ==(Object other) =>
      other is DaySpan && other.start == start && other.end == end;
  @override
  int get hashCode => Object.hash(start, end);
}

typedef PriceCoverage = ({int missing, int estimated});

extension PriceCoverageLabel on PriceCoverage {
  bool get exact => missing == 0 && estimated == 0;
  String get note => [
    if (missing > 0) '$missing 笔未折合',
    if (estimated > 0) '$estimated 笔按现价估算',
  ].join(' · ');
  String get shortNote => missing > 0
      ? '$missing 笔未折合'
      : estimated > 0
      ? '含估算'
      : '';
  String describe(String value) => missing > 0
      ? '待折合'
      : estimated > 0
      ? '≈$value'
      : value;
}

/// Sorted once per book revision. No matter how far the user zooms out,
/// totals take two binary searches. The chart only requests visible bins.
class SpendingIndex {
  SpendingIndex(Entries source) : this._(source, null, null);

  SpendingIndex._(this.source, this._root, LedgerBook? reporting) {
    for (final e in source.reversed) {
      if (e.flow != Flow.income && e.flow != Flow.expense) continue;
      if (_days.isEmpty || _days.last != e.day) {
        _days.add(e.day);
        _paid.add(_paid.last.copy());
        _received.add(_received.last.copy());
      }
      if (reporting == null ? !e.hasQuote : reporting.missingPosted(e)) {
        (e.income ? _unknownIncome : _unknownExpenses).add(e.day);
      } else if (reporting != null && reporting.estimatesPosted(e)) {
        (e.income ? _estimatedIncome : _estimatedExpenses).add(e.day);
      }
      if (e.income) {
        _received.last.add(e, reporting: reporting);
      } else {
        _paid.last.add(e, reporting: reporting);
      }
    }
  }
  final Entries source;
  final SpendingIndex? _root;
  // Retain the normal index when no expense was excluded.
  late final SpendingIndex budgetOnly = source.any((e) => e.excludeBudget)
      ? SpendingIndex(source.where((e) => !e.excludeBudget).toList())
      : this;
  // Only posted income and expenses enter _days. This includes refunds and
  // expenses excluded from the budget, even when no quote is available.
  int? get firstPostingDay => _days.firstOrNull;

  BudgetStatus indexedBudget(
    LedgerBook book,
    BudgetCycle cycle, {
    int anchor = 0,
  }) {
    final span = cycle.span(book, anchor);
    final spending = (_root ?? this).budgetOnly.forBook(book);
    return BudgetStatus(
      book.inBase(cycle.limit(book)),
      spending.sum(span, 0),
      span,
    );
  }

  SpendingIndex? _display;
  (LedgerBook, int, String, Quote?)? _displayKey;

  /// Keep CNY callers and live valuations independent of the user's current
  /// report unit. Build at most one other prefix index per source list.
  SpendingIndex forBook(LedgerBook book) {
    final original = _root ?? this;
    if (book.base == 'CNY') return original;
    final key = (book, book.revision, book.base, book.rates[book.base]);
    if (original._displayKey != key) {
      original._display = SpendingIndex._(source, original, book);
      original._displayKey = key;
    }
    return original._display!;
  }

  final _days = <int>[], _paid = [FenTotal()], _received = [FenTotal()];
  // Keep only exceptions, sorted in the same pass as the amount index.
  // Counting them costs nothing per ledger row while moving a date range.
  final _unknownExpenses = <int>[], _unknownIncome = <int>[];
  final _estimatedExpenses = <int>[], _estimatedIncome = <int>[];
  PriceCoverage coverage(DaySpan span, {Flow? flow}) {
    int count(List<int> days) => days.isEmpty
        ? 0
        : _lower(days, span.end + 1) - _lower(days, span.start);
    int pair(List<int> spent, List<int> earned) => switch (flow) {
      Flow.expense => count(spent),
      Flow.income => count(earned),
      null => count(spent) + count(earned),
      _ => 0,
    };
    return (
      missing: pair(_unknownExpenses, _unknownIncome),
      estimated: pair(_estimatedExpenses, _estimatedIncome),
    );
  }

  int _bound(int day) => _lower(_days, day);
  static int _lower(List<int> days, int day) {
    int lo = 0, hi = days.length;
    while (lo < hi) {
      final mid = (lo + hi) >>> 1;
      if (days[mid] < day) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  int total(int start, int end, int view) {
    final a = _bound(start), b = _bound(end + 1);
    if (view == 0) return _paid[b].since(_paid[a]);
    final received = _received[b].since(_received[a]);
    return view == 1 ? received : received - _paid[b].since(_paid[a]);
  }

  int sum(DaySpan span, int view) => total(span.start, span.end, view);

  int net(DaySpan span) {
    final lo = _bound(span.start), hi = _bound(span.end + 1);
    return _received[hi]
        .minus(_received[lo])
        .minus(_paid[hi].minus(_paid[lo]))
        .value;
  }

  /// Difference of two unrounded ranges, in the same direction as [flow].
  /// An absent comparison range represents a zero opening amount.
  FenTotal change(DaySpan current, DaySpan? previous, {required Flow flow}) {
    final series = switch (flow) {
      Flow.income => _received,
      Flow.expense => _paid,
      _ => throw ArgumentError.value(flow, 'flow'),
    };
    FenTotal range(DaySpan span) =>
        series[_bound(span.end + 1)].minus(series[_bound(span.start)]);
    final amount = range(current);
    return previous == null ? amount : amount.minus(range(previous));
  }

  Entries rows(DaySpan span, {Flow? flow}) {
    // Source includes plans, transfers and account corrections.
    int lower(int day) {
      int a = 0, b = source.length;
      while (a < b) {
        final i = (a + b) >>> 1;
        if (source[i].day > day) {
          a = i + 1;
        } else {
          b = i;
        }
      }
      return a;
    }

    return [
      for (
        int i = lower(span.end);
        i < source.length && source[i].day >= span.start;
        i++
      )
        if (flow == null
            ? (source[i].income || source[i].flow == Flow.expense)
            : source[i].flow == flow)
          source[i],
    ];
  }
}
