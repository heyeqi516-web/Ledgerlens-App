part of 'main.dart';

extension _Evidence on _OverviewState {
  String shortMoney(int amount) {
    amount = (book.inBase(amount) / math.pow(10, places(book.base)) * 100)
        .round();
    if (amount >= 100000000) {
      return '${(amount / 100000000).toStringAsFixed(1)}百万';
    }
    if (amount >= 1000000) return '${(amount / 1000000).toStringAsFixed(1)}万';
    return amount == 0
        ? ''
        : amount < 100
        ? decimal(amount)
        : '${(amount / 100).round()}';
  }

  List<Widget> reportDetails(DaySpan span, Entries rows) {
    final w = window, transfers = stats.rows(span, flow: Flow.transfer);
    final units = book.byUnit(rows, net: w.net);
    final transferSum = transfers.sum(Flow.transfer);
    final active = book.plans.values
        .where(
          (p) =>
              p.intent == Flow.expense &&
              p.repeat != Repeat.once &&
              book.nextDue(p) != null,
        )
        .toList();
    final start = math.max(span.start, dayOffset(monthOf(0, 1)));
    final end =
        dayOffset(
          DateTime(
            dateAt(start).year + 1,
            dateAt(start).month,
            dateAt(start).day,
          ),
        ) -
        1;
    final recurring = [
      for (final p in active)
        ...book.occurrences(p, start, math.min(lastDay, end)),
    ];
    final annual = recurring.fold<int>(
      0,
      (n, e) => n + (book.convert(e.raw, e.unit) ?? e.fen),
    );
    final total = units.fold<int>(0, (n, u) => n + u.converted.abs());
    final covered = span.contains(0) ? 1 - span.start : span.length;
    String money(int n) => hidden ? '••••' : book.showTotal(n);
    final title = w.net
        ? '结余'
        : w.flow == Flow.income
        ? '收入'
        : '支出';
    final statsTotal = stats.sum(span, w.view);
    final prior = stats.rows(span.previous, flow: w.net ? null : w.flow);
    final diffs = w.net ? <Comparison>[] : book.changes(rows, prior);
    final frequent =
        book
            .groupSpending(rows, (e) => e.title)
            .where((g) => g.rows.length >= 3)
            .toList()
          ..sort((a, b) => b.rows.length.compareTo(a.rows.length));
    final up = diffs.where((d) => d.current > d.previous).firstOrNull;
    final coffee = rows.where((e) => e.kind == Kind.coffee).toList();
    final activeByUnit = {for (final group in units) group.code: group};
    return [
      if (!w.net && w.flow == Flow.expense) reportBudget(span),
      const SizedBox(height: 14),
      panelPaper(
        Column(
          children: [
            _Option(
              '日均$title',
              () => browse(span.label, rows),
              value: money((statsTotal / covered).round()),
              icon: Icons.calendar_today_outlined,
            ),
            if (!w.net && rows.isNotEmpty) ...[
              _rule(context, indent: 14),
              _Option(
                '平均每笔',
                () => browse('$title流水', rows),
                value: money((statsTotal / rows.length).round()),
                icon: Icons.receipt_outlined,
              ),
            ],
          ],
        ),
        pad: 3,
      ),
      const SizedBox(height: 15),
      _TrendView(bins: book.trend(span, stats), owner: this),
      if (units.isNotEmpty) ...[
        const SizedBox(height: 19),
        group('币种', '${units.length} 种', () => currencyBreakdown(activeByUnit)),
        panelPaper(
          Column(
            children: [
              if (total > 0)
                ClipRRect(
                  borderRadius: BorderRadius.circular(9),
                  child: SizedBox(
                    height: 13,
                    child: Row(
                      children: [
                        for (int i = 0; i < units.length; i++)
                          if (units[i].converted != 0)
                            Expanded(
                              flex: units[i].converted.abs(),
                              child: ColoredBox(
                                color: _hues[i % _hues.length],
                                child: const SizedBox.expand(),
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 7),
              for (int i = 0; i < units.length; i++)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () =>
                      browse(currencies[units[i].code]!, units[i].rows),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    child: Row(
                      children: [
                        Icon(
                          Icons.circle,
                          size: 10,
                          color: _hues[i % _hues.length],
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              fitText(
                                currencies[units[i].code]!,
                                type(15, weight: semibold),
                                alignment: Alignment.centerLeft,
                              ),
                              if (units[i].code != 'CNY')
                                fitText(
                                  visibleCash(units[i].original, units[i].code),
                                  type(13, color: context.secondary),
                                  alignment: Alignment.centerLeft,
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: fitText(
                            money(units[i].converted),
                            type(16, weight: strong),
                            alignment: Alignment.centerRight,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (units.any((u) => u.code != 'CNY')) ...[
                _rule(context),
                const SizedBox(height: 11),
                fitText(
                  '按入账时的人民币金额汇总 · ${book.base}',
                  type(12.5, color: context.secondary),
                  alignment: Alignment.centerLeft,
                ),
              ],
            ],
          ),
        ),
      ],
      if (transfers.isNotEmpty) ...[
        const SizedBox(height: 17),
        group(
          '转账与还款',
          '${transfers.length} 笔',
          () => browse('转账与还款', transfers),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(21, 0, 21, 9),
          child: fitText(
            '合计 ${money(transferSum)}  ·  不计收支',
            type(13, color: context.secondary),
            alignment: Alignment.centerLeft,
          ),
        ),
        for (final e in transfers.take(3)) voucher(e),
      ],
      if (active.isNotEmpty) ...[
        const SizedBox(height: 18),
        group('固定支出', '管理', plansPage),
        panelPaper(
          Column(
            children: [
              _Option(
                '月均预计',
                () =>
                    browse('固定支出', [for (final p in active) book.nextDue(p)!]),
                value: money((annual / 12).round()),
                icon: Icons.repeat_rounded,
              ),
              _rule(context, indent: 14),
              _Option(
                '未来一年',
                () => browse(
                  '未来一年',
                  recurring..sort((a, b) => a.day.compareTo(b.day)),
                ),
                value: money(annual),
                icon: Icons.calendar_month_rounded,
              ),
            ],
          ),
          pad: 4,
        ),
      ],
      if (rows.isNotEmpty && !w.net) ...[
        const SizedBox(height: 18),
        group('建议', '${rows.length} 笔', () => browse(span.label, rows)),
        panelPaper(
          Column(
            children: [
              if (up != null)
                insight(
                  '${up.label}比上期多 ${money(up.current - up.previous)}',
                  '本期 ${money(up.current)}   上期 ${money(up.previous)}',
                  Icons.trending_up_rounded,
                  () => panel(
                    up.label,
                    (ctx) => _Section([
                      _Option(
                        span.label,
                        () => browse(span.label, up.rows),
                        value: money(up.current),
                      ),
                      _Option(
                        span.previous.label,
                        () => browse(span.previous.label, up.before),
                        value: money(up.previous),
                      ),
                    ]),
                  ),
                ),
              if (coffee.length >= 2 && w.flow == Flow.expense)
                insight(
                  '咖啡 ${coffee.length} 次',
                  '合计 ${money(coffee.sum(w.flow))}   每次 ${money((coffee.sum(w.flow) / coffee.length).round())}',
                  Icons.local_cafe_outlined,
                  () => browse('咖啡', coffee),
                ),
              for (final g
                  in frequent
                      .where((g) => g.rows.first.kind != Kind.coffee)
                      .take(2))
                insight(
                  '${g.label}  ·  ${g.rows.length} 次',
                  '共 ${money(g.sum)}   每次 ${money((g.sum / g.rows.length).round())}',
                  Icons.storefront_outlined,
                  () => browse(g.label, g.rows),
                ),
              if (w.flow == Flow.expense &&
                  book.budget > 0 &&
                  span == Period.month.at(0) &&
                  statsTotal > book.budget)
                insight(
                  '超出预算 ${money(statsTotal - book.budget)}',
                  '预算 ${money(book.budget)}',
                  Icons.sell_outlined,
                  budgetPage,
                ),
              if (active.length > 1 && w.flow == Flow.expense)
                insight(
                  '${active.length} 项周期支出',
                  '从下月起一年约 ${money(annual)}',
                  Icons.autorenew_rounded,
                  plansPage,
                ),
              insight(
                '${rows.map((r) => r.day).toSet().length} 天有$title',
                '${span.length} 天内合计 ${money(statsTotal)}',
                Icons.event_available_outlined,
                () => browse(span.label, rows),
              ),
            ],
          ),
          pad: 4,
        ),
      ],
    ];
  }

  Widget insight(
    String title,
    String caption,
    IconData icon,
    VoidCallback open,
  ) => GestureDetector(
    onTap: open,
    behavior: HitTestBehavior.opaque,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 14),
      child: Row(
        children: [
          Container(
            width: 39,
            height: 39,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: context.positive.withValues(alpha: .09),
            ),
            child: Icon(icon, size: 21, color: context.positive),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: type(15.5, weight: strong),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  caption,
                  style: type(13, color: context.secondary, height: 1.4),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, size: 19, color: context.secondary),
        ],
      ),
    ),
  );

  Future<void> currencyBreakdown(Map<String, CurrencyTotal> totals) => panel(
    '原币与折合',
    (ctx) => Column(
      children: [
        for (final u in totals.values)
          _Section([
            _Option(
              '原币',
              () => browse(u.code, u.rows),
              value: visibleCash(u.original, u.code),
            ),
            _Option('入账折合', null, value: visibleCash(u.converted, 'CNY')),
            _Option('未计入', null, value: '${u.notQuoted} 笔'),
            if (u.code != 'CNY')
              _Option('现用报价', null, value: book.rates[u.code]?.from ?? '待补报价'),
          ], title: currencies[u.code]),
      ],
    ),
  );
}

class _TrendView extends StatelessWidget {
  const _TrendView({required this.bins, required this.owner});
  final List<TrendBin> bins;
  final _OverviewState owner;
  @override
  Widget build(BuildContext context) {
    final peak = bins.fold<int>(
      1,
      (high, b) => math.max(high, math.max(b.paid + b.due, b.received)),
    );
    final month = bins.length == 6 && bins.first.label.endsWith('月');
    Widget legend(String title, Color color) => Padding(
      padding: const EdgeInsets.only(left: 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 4),
          Text(title, style: type(12, color: context.secondary)),
        ],
      ),
    );
    final paid = context.dark
        ? const Color(0xffff9681)
        : const Color(0xffcc5646);
    Widget column(TrendBin b) {
      final height = 94.0 / peak;
      Widget bar(int amount, Color color) => AnimatedContainer(
        duration: Duration(milliseconds: owner.reduce ? 0 : 275),
        curve: Curves.easeOutCubic,
        height: amount == 0 ? 0 : math.max(1.0, amount * height),
        color: color,
      );
      return Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          key: Key('trend-${b.range.start}'),
          onTap: () => owner.panel(
            b.range.label,
            (ctx) => Column(
              children: [
                _Section([
                  for (final (name, amount, flow) in [
                    ('支出', b.paid, Flow.expense),
                    ('收入', b.received, Flow.income),
                  ])
                    _Option(
                      name,
                      () => owner.browse(
                        name,
                        owner.stats.rows(b.range, flow: flow),
                      ),
                      value: owner.book.showTotal(amount),
                    ),
                  if (b.due > 0)
                    _Option(
                      '预计支出',
                      () => owner.browse(
                        '预计支出',
                        owner.book
                            .upcoming(math.max(0, b.range.start), b.range.end)
                            .where((e) => e.intent == Flow.expense)
                            .toList(),
                      ),
                      value: owner.book.showTotal(b.due),
                    ),
                ]),
                _Button(
                  '查看这段时间',
                  () {
                    Navigator.pop(ctx);
                    owner.change(() => owner.window.select(b.range));
                    owner.toTop(3);
                  },
                  fill: true,
                  primary: true,
                ),
              ],
            ),
          ),
          child: Column(
            children: [
              SizedBox(
                height: 117,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (bins.length <= 7)
                      SizedBox(
                        height: 17,
                        child: fitText(
                          owner.shortMoney(b.paid),
                          type(11, weight: semibold),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            flex: 2,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(4.5),
                              child: Column(
                                children: [
                                  bar(b.due, paid.withValues(alpha: .28)),
                                  bar(b.paid, paid),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 2),
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(4.5),
                              child: bar(b.received, context.positive),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              fitText(
                b.label,
                type(
                  11.5,
                  weight: semibold,
                  color: b.range.contains(0) ? context.text : context.secondary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return owner.panelPaper(
      Column(
        children: [
          Row(
            children: [
              Expanded(
                child: fitText(
                  month
                      ? '近六个月'
                      : bins.length == 12
                      ? '逐月收支'
                      : '收支趋势',
                  type(16, weight: strong),
                  alignment: Alignment.centerLeft,
                ),
              ),
              legend('支出', paid),
              if (bins.any((b) => b.due > 0))
                legend('预计', paid.withValues(alpha: .35)),
              legend('收入', context.positive),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [for (final b in bins) column(b)],
          ),
        ],
      ),
    );
  }
}
