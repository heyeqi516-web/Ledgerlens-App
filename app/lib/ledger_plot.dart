// Shared, on-device ledger series. No service credentials, Flutter widgets
// or remote image/chart specifications belong to the accounting calculation.
import 'dart:math' as math;

import 'book.dart';
import 'period.dart';

enum ChartKind { pie, bar, line, histogram }

class ChartQuery {
  const ChartQuery(this.kind, this.span, this.income);
  final ChartKind kind;
  final DaySpan span;
  final bool income;
  static ChartQuery? local(LedgerBook b, String q) {
    final kind = switch (q) {
      _
          when RegExp(
            '饼图|饼状|环形图|圆环图|占比图|pie chart',
            caseSensitive: false,
          ).hasMatch(q) =>
        ChartKind.pie,
      _
          when RegExp(
            '直方图|单笔分布|金额分布|histogram',
            caseSensitive: false,
          ).hasMatch(q) =>
        ChartKind.histogram,
      _
          when RegExp(
            '柱状图|条形图|柱形图|bar chart',
            caseSensitive: false,
          ).hasMatch(q) =>
        ChartKind.bar,
      _
          when RegExp(
            '折线图|趋势图|走势图|line chart',
            caseSensitive: false,
          ).hasMatch(q) =>
        ChartKind.line,
      _ => null,
    };
    if (kind == null) return null;
    final span = b.questionPeriodIfValid(q);
    if (span == null || span.length > 3660) return null;
    return ChartQuery(kind, span, q.contains('收入') && !q.contains('支出'));
  }
}

// The provider selects a chart type, never its labels or series. Freeze a
// compact snapshot for local history. No chart is part of conversationTurns.
typedef PlotPoint = ({String label, int value});

class LedgerPlot {
  const LedgerPlot(this.kind, this.unit, this.points);
  final ChartKind kind;
  final String unit;
  final List<PlotPoint> points;
  String value(int n) => kind == ChartKind.histogram ? '$n 笔' : cash(n, unit);
  Json encode() => {
    'kind': kind.name,
    'unit': unit,
    'points': [
      for (final p in points) [p.label, p.value],
    ],
  };
  static LedgerPlot? restore(Object? data) {
    if (data is! Json) return null;
    final kind = ChartKind.values
        .where((k) => k.name == data['kind'])
        .firstOrNull;
    final items = data['points'], unit = data['unit'];
    if (kind == null ||
        unit is! String ||
        !currencies.containsKey(unit) ||
        items is! List ||
        items.isEmpty ||
        items.length > 64) {
      return null;
    }
    final points = <PlotPoint>[];
    for (final pair in items) {
      if (pair case [final String label, final int value]
          when label.length <= 140) {
        if ((kind == ChartKind.pie || kind == ChartKind.histogram) &&
            value < 0) {
          return null;
        }
        points.add((label: label, value: value));
      } else {
        return null;
      }
    }
    if (kind == ChartKind.pie &&
        (points.length > 6 || points.every((e) => e.value == 0))) {
      return null;
    }
    return LedgerPlot(kind, unit, points);
  }
}

extension DrawLedgerPlot on ChartQuery {
  ({String caption, LedgerPlot? plot}) calculate(
    LedgerBook book,
    SpendingIndex stats,
    String question,
  ) {
    final query = question.toLowerCase();
    final (account, cat) = book.questionTargets(query);
    final shop = book.questionMerchant(query, account, cat);
    final subject = [
      if (account != null) account.name,
      if (shop.isNotEmpty) shop else if (cat != null) cat.name,
      income ? '收入' : '支出',
    ].join(' · ');
    final until = math.min(span.end, 0);
    final rows = <Entry>[];
    var unpriced = false, estimate = false;
    final histogram = kind == ChartKind.histogram;
    final amounts = <int>[];
    for (final e in stats.rows(
      span,
      flow: income ? Flow.income : Flow.expense,
    )) {
      if (e.day > until ||
          !book.matchesSubject(e, account, cat, shop) ||
          histogram && (e.isRefund || e.raw < 0)) {
        continue;
      }
      final posted = book.postedValue(e);
      if (posted == null) {
        unpriced = true;
        continue;
      }
      if (histogram) amounts.add(posted);
      if (book.estimatesPosted(e)) estimate = true;
      rows.add(e);
    }
    if (unpriced) return (caption: '部分流水缺少报价，暂时无法绘图。', plot: null);
    if (rows.isEmpty) {
      return (caption: '${span.label}，暂无相关$subject。', plot: null);
    }
    final period = DaySpan(span.start, until);
    final pts = <PlotPoint>[];
    var type = kind;
    String suffix = '';
    if (kind == ChartKind.line) {
      final bins = <String, List<Entry>>{};
      final yearly = period.length > 1600;
      final monthly = period.length > 62;
      final sameYear = dateAt(period.start).year == dateAt(period.end).year;
      String key(DateTime d) => yearly
          ? '${d.year}年'
          : monthly
          ? (sameYear ? '${d.month}月' : '${d.year}/${d.month}')
          : '${d.month}/${d.day}';
      for (var day = period.start; day <= period.end;) {
        final d = dateAt(day);
        bins[key(d)] = [];
        day = yearly
            ? dayOffset(DateTime(d.year + 1))
            : monthly
            ? dayOffset(DateTime(d.year, d.month + 1))
            : day + 1;
      }
      for (final e in rows) {
        bins[key(dateAt(e.day))]!.add(e);
      }
      for (final item in bins.entries) {
        pts.add((label: item.key, value: book.postedTotal(item.value)));
      }
    } else if (histogram) {
      final values = amounts;
      // Size equal-width bins around everyday purchases. A single large
      // payment (often rent) goes in a labelled overflow bin, not on an
      // axis that squeezes the rest into one indistinguishable column.
      values.sort();
      final typical = values[((values.length - 1) * .90).round()];
      final goal = math.max(1, (typical + 4) ~/ 5);
      var scale = 1;
      while (scale * 10 < goal) {
        scale *= 10;
      }
      final width =
          const [1, 2, 5, 10].firstWhere((k) => k * scale >= goal) * scale;
      const overflow = 6;
      final freq = List.filled(math.min(values.last ~/ width, overflow) + 1, 0);
      for (final n in values) {
        freq[(n ~/ width).clamp(0, overflow)]++;
      }
      final symbol = symbolOf(book.base);
      String edge(int n) => rawUnits(n, places(book.base));
      for (int i = 0; i < freq.length; i++) {
        pts.add((
          label: i == overflow
              ? '≥ $symbol${edge(i * width)}'
              : '$symbol${edge(i * width)} – <${edge((i + 1) * width)}',
          value: freq[i],
        ));
      }
      suffix = ' · 不含退款';
    } else {
      final by = <String, List<Entry>>{};
      for (final e in rows) {
        by.putIfAbsent(book.rootLabel(e), () => []).add(e);
      }
      final ranked = [
        for (final pair in by.entries)
          (label: pair.key, value: book.postedTotal(pair.value)),
      ]..sort((a, b) => b.value.compareTo(a.value));
      if (ranked.any((p) => p.value < 0) || ranked.every((p) => p.value == 0)) {
        if (type == ChartKind.pie) suffix = ' · 净额改用柱图';
        type = ChartKind.bar;
      }
      final max = type == ChartKind.pie ? 6 : 10;
      if (ranked.length <= max) {
        pts.addAll(ranked);
      } else {
        pts.addAll(ranked.take(max - 1));
        pts.add((
          label: '其余${ranked.length - max + 1}类',
          value: book.postedTotal(
            ranked.skip(max - 1).expand((p) => by[p.label]!),
          ),
        ));
      }
      if (type == ChartKind.pie) pts.removeWhere((p) => p.value == 0);
    }
    final total = histogram
        ? '${rows.length} 笔'
        : book.displayUnits(book.postedTotal(rows));
    final caption =
        '${period.label} · $subject\n${estimate ? '≈ ' : ''}$total$suffix';
    return (caption: caption, plot: LedgerPlot(type, book.base, pts));
  }
}
