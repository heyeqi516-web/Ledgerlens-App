part of 'main.dart';

enum _Indicator {
  week('本周支出', Icons.view_week_outlined),
  net('净资产', Icons.account_balance_wallet_outlined),
  gaps('账单缺口', Icons.credit_card_outlined),
  day('每天可用', Icons.wb_sunny_outlined),
  due('七天待付', Icons.access_time_rounded),
  balance('本月结余', Icons.swap_vert_rounded),
  income('本月收入', Icons.south_west_rounded),
  yearly('今年支出', Icons.calendar_today_outlined),
  debts('还要还', Icons.receipt_long_outlined);

  const _Indicator(this.title, this.icon);
  final String title;
  final IconData icon;
}

// Both the picker and the live tile describe the same accounts, period and
// exchange-rate coverage. Counts are only meaningful for grouped measures.
typedef _IndicatorReading = ({String label, int count, bool incomplete});

extension _Indicators on _OverviewState {
  _Indicator indicatorType(int side) => _Indicator.values.firstWhere(
    (v) => prefs['indicator.$side'] == v.name,
    orElse: () => _Indicator.values[side],
  );

  Future<void> pickIndicator(int side) async {
    final current = indicatorType(side);
    final other = indicatorType(1 - side);
    final selection = classic
        ? await classicPickMini(side, current, other)
        : await panel<_Indicator>(
            side == 0 ? '左边小卡' : '右边小卡',
            (ctx) => _Section([
              for (final opt in _Indicator.values)
                _Option(
                  opt.title,
                  () => Navigator.pop(ctx, opt),
                  icon: opt.icon,
                  value: opt == current
                      ? '已选'
                      : opt == other
                      ? '对调'
                      : '',
                ),
            ]),
          );
    if (selection == null || !mounted || selection == current) return;
    if (other == selection) prefs['indicator.${1 - side}'] = current.name;
    setPreference('indicator.$side', selection.name);
  }

  DaySpan _indicatorSpan(_Indicator id) => switch (id) {
    _Indicator.week => book.rangeFor(Period.week),
    _Indicator.yearly => Period.year.at(0),
    _Indicator.due => DaySpan(0, classic ? 29 : 6),
    _ => Period.month.at(0),
  };

  _IndicatorReading _indicatorReading(_Indicator id, {BudgetStatus? budget}) {
    _IndicatorReading show(
      String label, {
      int count = 0,
      bool incomplete = false,
    }) => (
      label: hidden ? '••••' : label,
      count: count,
      incomplete: !hidden && incomplete,
    );
    _IndicatorReading unpriced() =>
        show(context.english ? 'Rate needed' : '待补报价', incomplete: true);
    final period = _indicatorSpan(id);
    switch (id) {
      case _Indicator.debts:
        final debts = _openDebts;
        return show(_debtTotal(debts), count: debts.length);
      case _Indicator.gaps:
        if (gapCards.keys.any((a) => book.rate(a.unit) == null)) {
          return unpriced();
        }
        return show(book.showTotal(gapTotal()));
      case _Indicator.net:
        final accounts = book.position();
        if (accounts.missing.isNotEmpty) return unpriced();
        return show(cash(accounts.net, book.base));
      case _Indicator.day:
        final daily = budget?.perDay;
        if (daily == null) return show(context.english ? 'Set budget' : '设置预算');
        final prices = budgetIndex.coverage(budget!.span, flow: Flow.expense);
        return show(
          prices.describe(
            book.displayUnits(classic ? daily : book.inBase(daily)),
          ),
          incomplete: prices.missing > 0,
        );
      case _Indicator.due:
        if (hidden) return show('');
        final due = book
            .upcoming(period.start, period.end)
            .where((e) => e.intent == Flow.expense)
            .toList();
        final missing = due.where((e) => book.rate(e.unit) == null);
        if (missing.any((e) => !e.hasQuote)) return unpriced();
        final amount = book.displayUnits(book.costOf(due, target: book.base));
        return show(missing.isEmpty ? amount : '≈$amount', count: due.length);
      default:
        final amounts = stats.forBook(book);
        final flow = switch (id) {
          _Indicator.balance => null,
          _Indicator.income => Flow.income,
          _ => Flow.expense,
        };
        final quote = amounts.coverage(period, flow: flow);
        final total = flow == null
            ? amounts.net(period)
            : amounts.sum(period, flow == Flow.income ? 1 : 0);
        return show(
          quote.describe(book.displayUnits(total)),
          incomplete: quote.missing > 0,
        );
    }
  }

  Widget indicator(int side, BudgetStatus budget) {
    final pref = indicatorType(side);
    final typeId = classic && pref == _Indicator.net && gapCards.isNotEmpty
        ? _Indicator.gaps
        : pref;
    final reading = _indicatorReading(typeId, budget: budget);
    void open() {
      switch (typeId) {
        case _Indicator.day:
          if (classic) {
            inspectBudget();
          } else {
            budgetPage();
          }
          return;
        case _Indicator.gaps:
          if (classic && gapCards.isNotEmpty) {
            gapList();
            return;
          }
          navigate(4, follow: true);
          return;
        case _Indicator.net:
          navigate(4, follow: true);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && tab == 4) toTop(4);
          });
          return;
        case _Indicator.debts:
          debtPage();
          return;
        case _Indicator.due:
          plansPage();
          return;
        default:
          final period = _indicatorSpan(typeId);
          window.reset(
            period.start,
            period.end,
            typeId == _Indicator.income ? Flow.income : Flow.expense,
            preset: typeId == _Indicator.week ? Period.week : null,
          );
          navigate(3, follow: true);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && tab == 3) toTop(3);
          });
      }
    }

    if (classic) {
      return classicMini(side, typeId, reading, open);
    }
    return GestureDetector(
      key: Key('indicator-$side'),
      onLongPress: () {
        tick();
        pickIndicator(side);
      },
      onTap: open,
      child: Container(
        padding: const EdgeInsets.fromLTRB(13, 12, 12, 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          color: context.surface,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(typeId.icon, size: 16, color: context.secondary),
                const SizedBox(width: 6),
                Expanded(
                  child: fitText(
                    typeId.title,
                    type(13, color: context.secondary),
                    alignment: Alignment.centerLeft,
                  ),
                ),
                if (reading.incomplete)
                  Icon(
                    Icons.info_outline_rounded,
                    size: 14,
                    color: context.accent,
                  )
                else
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 14,
                    color: context.secondary.withValues(alpha: .63),
                  ),
              ],
            ),
            const SizedBox(height: 7),
            SizedBox(
              height: 25,
              child: fitText(
                reading.label,
                type(20, spacing: -.4, weight: strong),
                alignment: Alignment.centerLeft,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget indicators() {
    final span = Period.month.at(0);
    final b = BudgetStatus(book.budget, stats.sum(span, 0), span);
    final tint = b.over ? context.accent : context.positive;
    return Padding(
      padding: const EdgeInsets.fromLTRB(17, 13, 17, 15),
      child: Column(
        children: [
          if (b.enabled) ...[
            GestureDetector(
              onTap: budgetPage,
              onLongPress: budget,
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: hidden ? 0.0 : unit(b.ratio)),
                duration: Duration(milliseconds: reduce || hidden ? 0 : 455),
                curve: Curves.easeOutQuart,
                builder: (ctx, t, child) => CustomPaint(
                  painter: _AllowancePaint(
                    value: hidden ? 0 : t,
                    excess: !hidden && b.over,
                    base: context.surface,
                    tint: hidden ? context.secondary : tint,
                  ),
                  child: child,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 13,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: fitText(
                          hidden ? '本月预算' : '本月已用 ${(b.ratio * 100).round()}%',
                          type(13.5, weight: semibold),
                          alignment: Alignment.centerLeft,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: fitText(
                          hidden
                              ? '••••'
                              : '${b.over ? '超出' : '剩余'} ${book.showTotal(b.left.abs())}',
                          type(
                            14.5,
                            weight: strong,
                            color: hidden ? context.text : tint,
                          ),
                          alignment: Alignment.centerRight,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          Row(
            children: [
              Expanded(child: indicator(0, b)),
              const SizedBox(width: 10),
              Expanded(child: indicator(1, b)),
            ],
          ),
        ],
      ),
    );
  }
}

class _AllowancePaint extends CustomPainter {
  _AllowancePaint({
    required this.value,
    required this.excess,
    required this.base,
    required this.tint,
  });
  final double value;
  final bool excess;
  final Color base, tint;
  @override
  void paint(Canvas c, Size size) {
    final rect = Offset.zero & size;
    final edge = Path()
      ..fillType = PathFillType.evenOdd
      ..addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(12)))
      ..addOval(Rect.fromCircle(center: rect.centerLeft, radius: 5))
      ..addOval(Rect.fromCircle(center: rect.centerRight, radius: 5));
    c.save();
    c.clipRRect(RRect.fromRectAndRadius(rect, const Radius.circular(12)));
    c.clipPath(edge);
    c.drawColor(base, BlendMode.srcOver);
    final filled = Rect.fromLTWH(0, 0, value * size.width, size.height);
    c.drawRect(
      filled,
      Paint()
        ..shader = LinearGradient(
          colors: [tint.withValues(alpha: .09), tint.withValues(alpha: .19)],
        ).createShader(rect),
    );
    if (excess) {
      final line = Paint()
        ..color = tint.withValues(alpha: .19)
        ..strokeWidth = 1.6;
      c.clipRect(
        Rect.fromLTWH(size.width * .7, 0, size.width * .3, size.height),
      );
      for (double x = size.width * .7 - size.height; x < size.width; x += 6) {
        c.drawLine(Offset(x, size.height), Offset(x + size.height, 0), line);
      }
    }
    c.restore();
  }

  @override
  bool shouldRepaint(_AllowancePaint old) =>
      old.value != value ||
      old.excess != excess ||
      old.base != base ||
      old.tint != tint;
}
