part of 'book.dart';

/// Immutable rates available at posting. The primary amounts remain the
/// original units and the frozen CNY value on Entry. Ignore provider labels
/// and fetch dates when sharing identical prices across a ledger.
final class BookedRates {
  BookedRates(Map<String, Quote> prices) : _prices = Map.unmodifiable(prices) {
    if (_prices.isEmpty) throw const FormatException('历史报价为空');
    for (final item in _prices.entries) {
      final q = item.value;
      if (item.key == 'CNY' ||
          !currencies.containsKey(item.key) ||
          q.micros < 1 ||
          q.micros > maxUnits ||
          q.exactMicros != null && q.exactMicros!.rounded != q.micros) {
        throw const FormatException('历史报价无效');
      }
    }
  }
  final Map<String, Quote> _prices;
  Quote? operator [](String code) => _prices[code];
  bool _matches(Map<String, Quote> other) {
    if (other.length != _prices.length) return false;
    for (final key in _prices.keys) {
      final price = _prices[key]!, candidate = other[key];
      if (identical(price, candidate)) continue;
      if (price.micros != candidate?.micros ||
          price.exactMicros?._encoded != candidate?.exactMicros?._encoded) {
        return false;
      }
    }
    return true;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is BookedRates && _matches(other._prices);
  @override
  late final int hashCode = Object.hashAllUnordered(
    _prices.entries.map(
      (e) => Object.hash(e.key, e.value.micros, e.value.exactMicros?._encoded),
    ),
  );
}

extension HistoricalValuation on LedgerBook {
  BookedRates? _captureRates() {
    if (rates.isEmpty) return null;
    final prior = _latestPostingRates;
    if (prior != null && prior._matches(rates)) return prior;
    return _latestPostingRates = BookedRates(rates);
  }

  // A saved original in the reporting currency needs no quote. A missing
  // historic source amount must never silently become a zero-valued day.
  bool missingPosted(Entry entry) =>
      entry.unit != base &&
      (!entry.hasQuote ||
          base != 'CNY' &&
              entry.bookedRates?[base] == null &&
              rates[base] == null);

  bool estimatesPosted(Entry entry) =>
      !entry.planned &&
      base != 'CNY' &&
      entry.unit != base &&
      entry.hasQuote &&
      entry.bookedRates?[base] == null &&
      rates[base] != null;

  int? postedValue(Entry entry) => base == 'CNY'
      ? (entry.hasQuote ? entry.fen : null)
      : _postedAmount(entry)?.rounded;

  /// A common currency is already known exactly. For other pairs use the
  /// exact CNY posting, and only use today's target price as an explicitly
  /// identified estimate when the historical price is absent.
  ExactMinor? _postedAmount(Entry e, {String? target, Quote? fallback}) {
    final to = target ?? base;
    if (e.unit == to) return ExactMinor._whole(e.raw);
    if (!e.hasQuote) return null;
    final amount = e.exactCny ?? ExactMinor._whole(e.fen);
    if (to == 'CNY') return amount;
    final rate = e.bookedRates?[to] ?? fallback ?? rates[to];
    if (rate == null) return null;
    final price = rate.exactMicros ?? ExactMinor._whole(rate.micros);
    return ExactMinor._reduced(
      amount._n *
          price._d *
          BigInt.from(10000) *
          BigInt.from(10).pow(places(to)),
      amount._d * price._n,
    );
  }

  int postedTotal(Iterable<Entry> rows, {bool net = false}) {
    if (base == 'CNY') return preciseSum(rows, net: net);
    final total = FenTotal();
    for (final e in rows) {
      total.add(e, subtract: net && !e.income, reporting: this);
    }
    return total.value;
  }

  /// Prices for budget limits are current. Amounts consumed against the
  /// limit are the same posted amounts that appear on the statement.
  BudgetStatus postedBudget({
    bool weekly = false,
    int anchor = 0,
    String? categoryId,
  }) {
    final span = weekly
        ? rangeFor(Period.week, anchor: anchor)
        : Period.month.at(anchor);
    final limit = categoryId != null
        ? caps[categoryId] ?? 0
        : weekly
        ? weekBudget
        : budget;
    return BudgetStatus(
      inBase(limit),
      postedTotal(budgetRows(span, categoryId: categoryId)),
      span,
    );
  }
}
