part of 'main.dart';

/// Actual postings only. Each sample keeps its own previous interval so
/// tapping the comparison always opens the same two sets of transactions.
typedef StatementSample = ({
  DaySpan bucket,
  DaySpan current,
  DaySpan? prior,
  int total,
  int previous,
  int delta,
});
typedef StatementShift = ({String name, int now, int before, int delta});

class StatementTrace {
  StatementTrace(this.statement, SpendingIndex allowance)
    : budgetIndex = allowance.forBook(statement.book);
  final ClassicStatement statement;
  final SpendingIndex budgetIndex;
  late final int last =
      statement.span.contains(0) && !statement.rows.any((e) => e.day > 0)
      ? 0
      : statement.span.end;
  late final List<StatementSample> points = _points();

  List<StatementSample> _points() {
    final r = statement, old = r.previous;
    final start = r.span.start;
    final length = last - start + 1;
    // One point per date for short periods. Bound work for long custom
    // selections, retaining every posting in a contiguous bucket.
    final step = (length / 92).ceil();
    final list = <StatementSample>[];
    for (int first = start; first <= last; first += step) {
      final end = math.min(first + step - 1, last);
      final current = DaySpan(start, end);
      final prior = old == null
          ? null
          : DaySpan(
              old.start,
              end == last
                  ? old.end
                  : math.min(old.end, old.start + end - start),
            );
      list.add((
        bucket: DaySpan(first, end),
        current: current,
        prior: prior,
        total: r.stats.sum(current, r.incoming ? 1 : 0),
        previous: prior == null ? 0 : r.stats.sum(prior, r.incoming ? 1 : 0),
        delta: r.stats.change(current, prior, flow: r.flow).value,
      ));
    }
    return list;
  }

  late final bool canCompare =
      statement.previous != null &&
      statement.before.isNotEmpty &&
      statement.stats
              .coverage(statement.previous!, flow: statement.flow)
              .missing ==
          0 &&
      statement.stats.coverage(statement.span, flow: statement.flow).missing ==
          0;
  late final int? crossed = _firstOver();
  int? _firstOver() {
    final b = statement.budget;
    if (!b.enabled ||
        !b.over ||
        !budgetIndex.coverage(b.span, flow: Flow.expense).exact) {
      return null;
    }
    // Refunds make this non-monotonic. The budget cycle is at most 31 days.
    for (int day = b.span.start; day <= b.span.end; day++) {
      if (budgetIndex.total(b.span.start, day, 0) > b.limit) return day;
    }
    return null;
  }

  // Group once per statement revision. Advance chronologically through the
  // two sorted streams; dragging never scans the entire book per frame.
  late final List<StatementShift?> leaders = _leaders();
  List<StatementShift?> _leaders() {
    final r = statement;
    final groups = r.book.changes(
      r.rows,
      r.before,
      posted: true,
      includePreviousOnly: true,
    );
    final result = List<StatementShift?>.filled(points.length, null);
    if (!canCompare) return result;
    for (final group in groups) {
      final a = FenTotal(), b = FenTotal();
      int ai = group.rows.length, bi = group.before.length;
      for (int i = 0; i < points.length; i++) {
        final point = points[i];
        while (ai > 0 && group.rows[ai - 1].day <= point.current.end) {
          a.add(group.rows[--ai], reporting: r.book);
        }
        while (bi > 0 && group.before[bi - 1].day <= point.prior!.end) {
          b.add(group.before[--bi], reporting: r.book);
        }
        final delta = a.minus(b).value;
        if (delta.abs() > (result[i]?.delta.abs() ?? 0)) {
          result[i] = (
            name: group.label,
            now: a.value,
            before: b.value,
            delta: delta,
          );
        }
      }
    }
    return result;
  }
}

class _ReportFocus extends StatefulWidget {
  const _ReportFocus(this.page, this.statement, this.hidden, this.custom);
  final _StatementPageState page;
  final ClassicStatement statement;
  final bool hidden, custom;
  @override
  State<_ReportFocus> createState() => _ReportFocusState();
}

class _ReportFocusState extends State<_ReportFocus> {
  _StatementPageState get page => widget.page;
  ClassicStatement get r => widget.statement;
  late StatementTrace trace = StatementTrace(r, page.host.budgetIndex);
  int? cursor;
  bool difference = false;
  @override
  void didUpdateWidget(_ReportFocus old) {
    super.didUpdateWidget(old);
    if (old.statement != r ||
        old.hidden != widget.hidden ||
        old.custom != widget.custom) {
      trace = StatementTrace(r, page.host.budgetIndex);
      cursor = null;
      difference = false;
    }
  }

  // The default point represents the whole period. Explicitly selecting
  // even that last point should still allow drilling into its date.
  void move(int? i) {
    if (i == cursor) return;
    page.host.tick();
    setState(() => cursor = i);
  }

  void openDate(DaySpan span, {bool budget = false}) {
    page.detailSheet(span.label, () {
      final stats = budget ? page.host.budgetIndex : page.report.stats;
      final rows = stats.rows(span, flow: budget ? Flow.expense : r.flow);
      return rows..sort(
        (a, b) => (page.book.postedValue(b) ?? 0).abs().compareTo(
          (page.book.postedValue(a) ?? 0).abs(),
        ),
      );
    });
  }

  void showDifference(StatementSample point, StatementShift leader) {
    final flow = r.flow;
    Entries read(DaySpan span) =>
        page.report.stats
            .rows(span, flow: flow)
            .where((e) => page.book.rootLabel(e) == leader.name)
            .toList()
          ..sort(
            (a, b) => (page.book.postedValue(b) ?? 0).abs().compareTo(
              (page.book.postedValue(a) ?? 0).abs(),
            ),
          );
    page.sheet<void>((ctx) {
      final now = read(point.current), prior = read(point.prior!);
      final rows = [...now, ...prior];
      // The tap target displays the exact change, not this period's total.
      // Recompute it after a voucher edit without rounding each period first.
      final delta = FenTotal();
      for (final entry in now) {
        delta.add(entry, reporting: page.book);
      }
      for (final entry in prior) {
        delta.add(entry, reporting: page.book, subtract: true);
      }
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          page.sheetHead(leader.name, delta.value, change: true),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              padding: const EdgeInsets.only(bottom: 24),
              itemCount: rows.length + 2,
              itemBuilder: (ctx, i) {
                if (i == 0 || i == now.length + 1) {
                  final start = i == 0;
                  final label = (start ? point.current : point.prior!).label;
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(22, 10, 22, 8),
                    child: page.text(
                      '$label · ${start ? now.length : prior.length} 笔  ${page.money(page.book.postedTotal(start ? now : prior))}',
                      14,
                      color: page.quiet,
                    ),
                  );
                }
                return page.host.voucher(
                  rows[i - (i <= now.length ? 1 : 2)],
                  page: 3,
                );
              },
            ),
          ),
        ],
      );
    }, subdued: true);
  }

  @override
  Widget build(BuildContext context) {
    final active =
        !widget.hidden &&
        r.rows.isNotEmpty &&
        r.stats.coverage(r.span, flow: r.flow).missing == 0;
    final full = trace.points.length - 1;
    final i = active ? cursor ?? full : full;
    final p = trace.points[i];
    final canDelta = active && trace.canCompare;
    final showDelta = canDelta && difference;
    final budget =
        !widget.custom &&
        !r.incoming &&
        (r.period == Period.month || r.period == Period.week);
    final leader = canDelta ? trace.leaders[i] : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        page.summary(
          active ? p : null,
          focused: i != full,
          delta: showDelta,
          selector: canDelta
              ? _StatementChoice(
                  context.english
                      ? const ['Total', 'Change']
                      : const ['累计', '差额'],
                  showDelta ? 1 : 0,
                  (n) {
                    page.host.tick();
                    setState(() => difference = n == 1);
                  },
                  width: 132,
                  reduce: page.still,
                  tag: 'measure',
                )
              : null,
          graph: active && full > 0 ? chart(i, showDelta) : null,
        ),
        if (budget || leader != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (budget) Expanded(child: budgetTile(p)),
                if (budget && leader != null) const SizedBox(width: 10),
                if (leader != null) Expanded(child: changeTile(p, leader)),
              ],
            ),
          ),
        if (active && full > 0)
          page._reportResize(
            200,
            cursor == null ? const SizedBox.shrink() : focusedRow(p),
          ),
      ],
    );
  }

  Widget chart(int i, bool delta) {
    final pts = trace.points;
    final limit = widget.custom ? null : r.traceBudget;
    final showLimit = limit != null && !delta;
    String describe(int j) {
      final p = pts[j];
      return '${p.bucket.label}，${delta ? '差额' : '累计'}${page.money(delta ? p.delta : p.total)}';
    }

    return LayoutBuilder(
      builder: (ctx, box) {
        final size = Size(box.maxWidth, 148);
        int nearest(Offset p) =>
            (((p.dx - 20) / (size.width - 40)) * (pts.length - 1))
                .round()
                .clamp(0, pts.length - 1);
        return Semantics(
          slider: true,
          excludeSemantics: true,
          label: showLimit
              ? '${r.direction}时间线，预算 ${page.money(limit)}'
              : '${r.direction}时间线',
          value: describe(i),
          onTap: () => openDate(pts[i].bucket),
          onIncrease: i + 1 < pts.length ? () => move(i + 1) : null,
          onDecrease: i > 0 ? () => move(i - 1) : null,
          increasedValue: i + 1 < pts.length ? describe(i + 1) : null,
          decreasedValue: i > 0 ? describe(i - 1) : null,
          child: GestureDetector(
            key: const Key('report-trace'),
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTapUp: (d) => move(nearest(d.localPosition)),
            onHorizontalDragStart: (d) => move(nearest(d.localPosition)),
            onHorizontalDragUpdate: (d) => move(nearest(d.localPosition)),
            onLongPressStart: (d) => move(nearest(d.localPosition)),
            onLongPressMoveUpdate: (d) => move(nearest(d.localPosition)),
            child: Stack(
              children: [
                RepaintBoundary(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: delta ? 1 : 0),
                    duration: Duration(milliseconds: page.still ? 0 : 320),
                    curve: Curves.easeInOutCubic,
                    builder: (ctx, v, _) => CustomPaint(
                      size: size,
                      painter: _TracePainter(
                        trace,
                        i,
                        v,
                        page.quiet,
                        ctx.link,
                        ctx.surface,
                        limit,
                        page.budgetInk,
                      ),
                    ),
                  ),
                ),
                if (showLimit)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 1,
                    height: 17,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: KeyedSubtree(
                          key: const Key('report-trace-budget'),
                          child: page.legend(
                            '预算 ${page.money(limit)}',
                            page.budgetInk,
                            rule: true,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget focusedRow(StatementSample p) {
    final rows = r.stats.rows(p.bucket, flow: r.flow);
    final value = r.stats.sum(p.bucket, r.incoming ? 1 : 0);
    final e = rows.isEmpty
        ? null
        : rows.reduce(
            (a, b) =>
                (r.book.postedValue(a) ?? 0).abs() >=
                    (r.book.postedValue(b) ?? 0).abs()
                ? a
                : b,
          );
    return page.paper(
      Row(
        children: [
          Expanded(
            child: page.action(
              SizedBox(
                height: 54,
                child: Row(
                  children: [
                    if (e != null)
                      _EntryIcon(r.book, e, size: 35)
                    else
                      page.iconFrame(Icons.calendar_today_outlined, page.quiet),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          page.text(
                            '${p.bucket.label} · ${rows.length} 笔',
                            14,
                            weight: semibold,
                          ),
                          if (e != null) ...[
                            const SizedBox(height: 3),
                            page.text(
                              rows.length > 1 ? '最大一笔 · ${e.title}' : e.title,
                              12.5,
                              color: page.quiet,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: page.text(
                          rows.length > 1
                              ? '合计 ${page.money(value)}'
                              : page.money(value),
                          15,
                          weight: strong,
                          end: true,
                        ),
                      ),
                    ),
                    page.next(),
                  ],
                ),
              ),
              () => openDate(p.bucket),
              key: 'report-date-detail',
            ),
          ),
          ActionIcon(
            Icons.close_rounded,
            '取消选择',
            () => move(null),
            key: const Key('report-trace-end'),
            size: 20,
          ),
        ],
      ),
      pad: const EdgeInsets.fromLTRB(14, 5, 8, 5),
      gap: 12,
    );
  }

  Widget tile({
    required String id,
    required IconData icon,
    required String label,
    required String amount,
    required Color tone,
    required Widget child,
    required VoidCallback tap,
  }) {
    return page.action(
      Container(
        height:
            130 +
            math.max(0.0, MediaQuery.textScalerOf(context).scale(33) - 36),
        padding: const EdgeInsets.fromLTRB(14, 11, 12, 8),
        decoration: BoxDecoration(
          color: context.surface,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon, size: 17, color: tone),
                const SizedBox(width: 6),
                Expanded(child: page.text(label, 13.5, weight: semibold)),
                page.next(),
              ],
            ),
            const SizedBox(height: 7),
            SizedBox(height: 27, child: page.text(amount, 19, weight: strong)),
            const SizedBox(height: 5),
            Expanded(child: child),
          ],
        ),
      ),
      tap,
      key: id,
    );
  }

  Widget budgetTile(StatementSample p) {
    final weekly = r.period == Period.week;
    final b = r.budget;
    final follows = b.span == r.span;
    final span = follows ? p.current : b.span;
    final spent = trace.budgetIndex.sum(span, 0);
    final prices = trace.budgetIndex.coverage(span, flow: Flow.expense);
    final over = spent > b.limit;
    final crossing = widget.hidden || !b.enabled || !over || !prices.exact
        ? null
        : trace.crossed;
    final tone = over && b.enabled && !widget.hidden
        ? page.orange
        : context.link;
    final title = weekly
        ? '每周预算'
        : !follows
        ? '${dateAt(span.start).month}月预算'
        : '月预算';
    final amount = widget.hidden
        ? '••••'
        : !b.enabled
        ? '设置预算'
        : prices.missing > 0
        ? '待折合'
        : '${over ? '超出' : '剩余'} ${prices.describe(page.money((spent - b.limit).abs()))}';
    void edit() => page.setBudget(weekly: weekly);
    return tile(
      id: 'classic-budget',
      icon: Icons.account_balance_wallet_outlined,
      label:
          b.enabled &&
              !weekly &&
              !widget.hidden &&
              (r.traceBudget == null ||
                  difference ||
                  trace.points.length == 1 ||
                  r.rows.isEmpty)
          ? '$title  ${page.money(b.limit)}'
          : title,
      amount: amount,
      tone: tone,
      tap: !b.enabled
          ? edit
          : () => page.sheet<void>(
              (ctx) => SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (crossing != null && !page.hidden)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                        child: page.more(
                          '${shortDate(dateAt(crossing))} 首次超支',
                          () => openDate(
                            DaySpan(crossing, crossing),
                            budget: true,
                          ),
                          key: 'report-crossing',
                        ),
                      ),
                    if (weekly)
                      Padding(
                        padding: const EdgeInsets.all(20),
                        child: page.budgetProgress(weekly: true),
                      )
                    else
                      page.monthlyBudget(),
                  ],
                ),
              ),
            ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (b.enabled && prices.missing == 0)
            page.track(math.max(0, spent) / b.limit, tone, 7),
          if (!weekly)
            SizedBox(
              height: 40,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: page.action(
                      Row(
                        children: [
                          Expanded(
                            child: page.text(
                              '分类预算',
                              12.5,
                              color: context.link,
                              weight: semibold,
                            ),
                          ),
                          if (crossing == null)
                            Icon(
                              Icons.chevron_right_rounded,
                              color: context.link,
                              size: 15,
                            ),
                        ],
                      ),
                      page.host.classicCategoryBudgets,
                      key: 'classic-cap-list',
                    ),
                  ),
                  if (crossing != null)
                    Expanded(
                      child: page.action(
                        page.text(
                          '${dateAt(crossing).day}日超支',
                          11.5,
                          color: tone,
                          end: true,
                        ),
                        () =>
                            openDate(DaySpan(crossing, crossing), budget: true),
                        key: 'report-crossing-date',
                      ),
                    ),
                ],
              ),
            )
          else if (b.enabled)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: page.text(
                !widget.hidden &&
                        b.perDay != null &&
                        !b.over &&
                        prices.exact &&
                        p == trace.points.last
                    ? '每天可用 ${page.money(b.perDay!)}'
                    : page.money(b.limit),
                12.5,
                color: page.quiet,
              ),
            ),
        ],
      ),
    );
  }

  Widget changeTile(StatementSample point, StatementShift leader) {
    final up = leader.delta > 0;
    final max = math.max(1, math.max(leader.now.abs(), leader.before.abs()));
    Widget line(int value, bool current) => SizedBox(
      height: 20,
      child: Row(
        children: [
          page.text(current ? '本期' : '上期', 11.5, color: page.quiet),
          const SizedBox(width: 8),
          Expanded(
            child: page.track(
              value.abs() / max,
              current ? context.link : page.quiet.withValues(alpha: .65),
              6,
            ),
          ),
        ],
      ),
    );
    return tile(
      id: 'report-largest-change',
      icon: up ? Icons.trending_up_rounded : Icons.trending_down_rounded,
      label: '变化最大 · ${leader.name}',
      amount: '${up ? '+' : '−'}${page.money(leader.delta.abs())}',
      tone: context.link,
      tap: () => showDifference(point, leader),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [line(leader.now, true), line(leader.before, false)],
      ),
    );
  }
}

/// Dashes distinguish a budget from the solid actuals and the short gray
/// comparison marks. A thin halo keeps the rule visible over filled bars.
class _BudgetRule extends CustomPainter {
  const _BudgetRule(this.ink, this.paper, {this.aboveBase, this.footer = 0});
  final Color ink, paper;
  final double? aboveBase;
  final double footer;

  void draw(Canvas c, double left, double right, double y) {
    final path = Path();
    for (var x = left; x < right; x += 10) {
      path
        ..moveTo(x, y)
        ..lineTo(math.min(x + 6, right), y);
    }
    final brush = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.2
      ..color = paper.withValues(alpha: .84);
    c.drawPath(path, brush);
    c.drawPath(
      path,
      brush
        ..strokeWidth = 1.65
        ..color = ink,
    );
  }

  @override
  void paint(Canvas c, Size s) {
    draw(
      c,
      1,
      s.width - 1,
      aboveBase == null ? s.height / 2 : s.height - footer - aboveBase!,
    );
  }

  @override
  bool shouldRepaint(_BudgetRule old) =>
      old.aboveBase != aboveBase ||
      old.footer != footer ||
      old.ink != ink ||
      old.paper != paper;
}

class _TracePainter extends CustomPainter {
  _TracePainter(
    this.trace,
    this.at,
    this.phase,
    this.quiet,
    this.tone,
    this.paper,
    this.limit,
    this.budgetInk,
  );
  final StatementTrace trace;
  final int at;
  final double phase;
  final Color quiet, tone, paper, budgetInk;
  final int? limit;
  @override
  void paint(Canvas c, Size s) {
    final pts = trace.points;
    const left = 20.0;
    final top = limit == null ? 23.0 : 30.0 - 7 * phase;
    final bottom = s.height - 31;
    final step = (s.width - 2 * left) / (pts.length - 1);
    double x(int i) => left + step * i;
    double high = (limit ?? 0) * (1 - phase), low = 0;
    final values = <double>[];
    for (final p in pts) {
      final v = p.total + (p.delta - p.total) * phase;
      final old = trace.canCompare ? p.previous * (1 - phase) : 0.0;
      high = math.max(high, math.max(v, old));
      low = math.min(low, math.min(v, old));
      values.add(v);
    }
    double y(num n) =>
        bottom - (n - low) / math.max(1, high - low) * (bottom - top);
    Path line(double Function(int) f) {
      final path = Path()..moveTo(left, f(0));
      for (int i = 1; i < pts.length; i++) {
        path.cubicTo(
          x(i - 1) + step * .37,
          f(i - 1),
          x(i) - step * .37,
          f(i),
          x(i),
          f(i),
        );
      }
      return path;
    }

    final axis = Paint()
      ..color = quiet.withValues(alpha: .33)
      ..strokeWidth = 1;
    for (double dx = left; dx < s.width - left; dx += 6) {
      c.drawLine(Offset(dx, y(0)), Offset(dx + 2, y(0)), axis);
    }
    if (trace.canCompare && phase < 1) {
      final guide = line((i) => y(pts[i].previous * (1 - phase)));
      final paint = Paint()
        ..color = quiet.withValues(alpha: .65 * (1 - phase))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.45;
      for (final metric in guide.computeMetrics()) {
        for (double n = 0; n < metric.length; n += 8) {
          c.drawPath(metric.extractPath(n, n + 4), paint);
        }
      }
    }
    final path = line((i) => y(values[i]));
    final area = Path.from(path)
      ..lineTo(s.width - left, y(0))
      ..lineTo(left, y(0))
      ..close();
    final pigment = Paint()
      ..shader = ui.Gradient.linear(Offset(0, top), Offset(0, bottom), [
        tone.withValues(alpha: .32),
        tone.withValues(alpha: .028),
      ]);
    final stroke = Paint()
      ..color = tone
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    void draw() {
      c.drawPath(area, pigment);
      c.drawPath(path, stroke);
    }

    if (at < pts.length - 1) {
      c.save();
      c.clipRect(Rect.fromLTRB(x(at), 0, s.width, s.height));
      pigment.shader = ui.Gradient.linear(Offset.zero, Offset(0, bottom), [
        tone.withValues(alpha: .09),
        tone.withValues(alpha: .01),
      ]);
      stroke.color = tone.withValues(alpha: .24);
      draw();
      c.restore();
      c.save();
      c.clipRect(Rect.fromLTRB(0, 0, x(at), s.height));
      pigment.shader = ui.Gradient.linear(Offset(0, top), Offset(0, bottom), [
        tone.withValues(alpha: .32),
        tone.withValues(alpha: .028),
      ]);
      stroke.color = tone;
      draw();
      c.restore();
    } else {
      draw();
    }
    void label(
      String value,
      double center,
      double yy,
      Color ink, {
      bool selected = false,
    }) {
      final text = TextPainter(
        text: TextSpan(
          text: value,
          style: type(
            11.5,
            color: ink,
            weight: selected ? strong : FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final w = text.width + 10;
      final mid = center.clamp(w / 2, s.width - w / 2);
      if (selected) {
        c.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(mid, yy), width: w, height: 22),
            const Radius.circular(10),
          ),
          Paint()..color = tone,
        );
      }
      text.paint(c, Offset(mid - text.width / 2, yy - text.height / 2));
      text.dispose();
    }

    if (limit != null && phase == 0) {
      _BudgetRule(budgetInk, paper).draw(c, left, s.width - left, y(limit!));
    }
    final focus = Offset(x(at), y(values[at]));
    c.drawLine(
      focus,
      Offset(x(at), bottom + 6),
      Paint()
        ..color = tone.withValues(alpha: .65)
        ..strokeWidth = 1.1,
    );
    c.drawCircle(focus, 10, Paint()..color = tone.withValues(alpha: .15));
    c.drawCircle(focus, 5.9, Paint()..color = paper);
    c.drawCircle(focus, 4, Paint()..color = tone);
    String stamp(int i) {
      final date = dateAt(pts[i].bucket.end);
      if (trace.statement.span.length > 31) return '${date.month}/${date.day}';
      return '${date.day}日';
    }

    final ticks = math.min(5, pts.length);
    for (int k = 0; k < ticks; k++) {
      final j = (k * (pts.length - 1) / (ticks - 1)).round();
      if ((x(j) - x(at)).abs() > 48) {
        label(stamp(j), x(j), s.height - 12, quiet);
      }
    }
    label(stamp(at), x(at), s.height - 12, paper, selected: true);
  }

  @override
  bool shouldRepaint(_TracePainter old) =>
      old.trace != trace ||
      old.at != at ||
      old.phase != phase ||
      old.quiet != quiet ||
      old.tone != tone ||
      old.paper != paper ||
      old.limit != limit ||
      old.budgetInk != budgetInk;
}
