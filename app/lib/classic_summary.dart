part of 'main.dart';

extension _ClassicSummary on _OverviewState {
  Map<Account, Forecast> get gapCards => book.fundingGaps();
  int gapTotal() => gapCards.entries.fold(
    0,
    (n, e) => n + (book.convert(e.value.gap, e.key.unit) ?? 0),
  );
  void showAccount(Account a) {
    account = a.id;
    navigate(4, follow: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) toTop(4);
    });
  }

  BudgetCycle get budgetCycle => BudgetCycle.read(prefs);
  bool get weeklyFocus => budgetCycle == BudgetCycle.week;
  DaySpan get budgetSpan => budgetCycle.span(book, 0);
  int get focusLimit => budgetCycle.limit(book);
  SpendingIndex get budgetIndex => stats.budgetOnly.forBook(book);
  DaySpan get summarySpan =>
      studio ? book.summaryMonth(month) : Period.month.at(dayOffset(month));

  List<Widget> classicSummary(Entries rows) {
    final compact = !studio && !_referenceSurface;
    final range = summarySpan;
    final values = stats.forBook(book);
    final budget = stats.indexedBudget(book, budgetCycle);
    final paid = values.sum(range, 0);
    final prices = values.coverage(range);
    final teaser = insightTeaser;
    final bills = book.nextBills.reversed
        .where((e) => e.intent == Flow.expense)
        .toList();
    final recent = book.all.where((e) => compact ? !e.planned : e.counts);
    final gapsOnTile = [
      indicatorType(0),
      indicatorType(1),
    ].any((i) => i == _Indicator.net || i == _Indicator.gaps);
    return [
      if (book.demo)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
          child: GestureDetector(
            onTap: switchBook,
            key: const Key('use-personal'),
            child: Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: context.surface.withValues(alpha: .75),
                border: Border.all(color: context.link.withValues(alpha: .21)),
                borderRadius: BorderRadius.circular(15),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.auto_awesome_outlined,
                    color: context.link,
                    size: 14,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    flex: 7,
                    child: fitText(
                      context.uiLabel('示例账本 · 虚构数据'),
                      type(12.2, color: context.secondary),
                      alignment: Alignment.centerLeft,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    flex: 4,
                    child: fitText(
                      context.uiLabel('使用个人账本'),
                      type(12.4, weight: strong, color: context.link),
                      alignment: Alignment.centerRight,
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: context.link,
                  ),
                ],
              ),
            ),
          ),
        ),
      if (!book.demo) setupHint(),
      if (book.demo &&
          _pauseLabel == null &&
          prefs[_Setup.brands.skip] != true &&
          brandStore != null &&
          !brandStore!.enabled &&
          !prefs.containsKey('autoBrand') &&
          prefs['brandAsked'] != true)
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 12, 6),
          child: Row(
            children: [
              Icon(Icons.wifi_rounded, size: 18, color: context.secondary),
              const SizedBox(width: 7),
              Expanded(
                child: fitText(
                  context.uiLabel('品牌图标未下载'),
                  type(14, color: context.secondary),
                  alignment: Alignment.centerLeft,
                ),
              ),
              TextButton(
                key: const Key('brand-wifi-start'),
                onPressed: () => offerBrands(startWifiOnly: true),
                child: Text(
                  context.uiLabel('Wi-Fi 下载'),
                  style: type(14, weight: strong, color: context.link),
                ),
              ),
              IconButton(
                tooltip: '暂不开启',
                icon: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: context.secondary,
                ),
                onPressed: () => setPreference('brandAsked', true),
              ),
            ],
          ),
        ),
      if (studio) ...[
        studioTotals(range, paid, values.sum(range, 1), values.net(range)),
        if (!hidden && !prices.exact) _priceNote(prices, range),
        studioBudgetBand(),
      ] else ...[
        _classicTotals(rows, paid, values.sum(range, 1)),
        if (!hidden && !prices.exact) _priceNote(prices, range),
        _budgetPreview(budget),
      ],
      if (!book.demo)
        ListenableBuilder(
          listenable: payments,
          builder: (ctx, _) {
            if (payments.rows.isEmpty || hidden) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: Material(
                color: ctx.surface,
                borderRadius: BorderRadius.circular(19),
                child: ListTile(
                  onTap: paymentPage,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(19),
                  ),
                  leading: Icon(Icons.receipt_long_outlined, color: ctx.link),
                  title: Text(
                    '待确认支付',
                    style: type(16, weight: strong, color: ctx.text),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${payments.rows.length} 笔',
                        style: type(14, color: ctx.link),
                      ),
                      Icon(Icons.chevron_right_rounded, color: ctx.secondary),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      GestureDetector(
        onTap: templatesPage,
        behavior: HitTestBehavior.opaque,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.fromLTRB(22, 8, 17, 8),
          child: Row(
            children: [
              Expanded(
                child: fitText(
                  context.uiLabel('随手记'),
                  type(19, weight: strong, color: context.text),
                  alignment: Alignment.centerLeft,
                ),
              ),
              const SizedBox(width: 9),
              Text('管理', style: type(13, color: context.secondary)),
              Icon(
                Icons.chevron_right_rounded,
                color: context.secondary,
                size: 16,
              ),
            ],
          ),
        ),
      ),
      _classicQuickRail(),
      const SizedBox(height: 13),
      if (compact && gapCards.isNotEmpty && !gapsOnTile && !hidden) ...[
        group('账单缺口', '${gapCards.length} 个账户', gapList),
      ],
      if (!compact && gapCards.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SizedBox(
            height: 118,
            child: Row(
              children: [
                for (final a in gapCards.keys.take(2)) ...[
                  if (a != gapCards.keys.first) const SizedBox(width: 12),
                  Expanded(
                    child: _AccountPass(
                      this,
                      a,
                      small: true,
                      pressed: () => showAccount(a),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
      ],
      _miniMetrics(budget),
      if (compact && bills.isNotEmpty) ...[
        const SizedBox(height: 14),
        group('周期账单', '${bills.length} 个', plansPage),
        KeyedSubtree(
          key: const Key('overview-next-bill'),
          child: voucher(bills.first, page: 0),
        ),
      ],
      const SizedBox(height: 24),
      group('最近记账', '全部', () {
        if (compact) {
          browse(context.english ? 'All entries' : '全部记录', recent.toList());
        } else {
          navigate(1, follow: studio);
        }
      }),
      if (book.records.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _Button(
            '记一笔',
            () => edit(date: 0),
            fill: true,
            icon: Icons.add_rounded,
          ),
        )
      else
        for (final item in recent.take(compact ? 3 : 5)) voucher(item, page: 0),
      if (bills.isEmpty) ...[
      const SizedBox(height: 20),
      group('周期账单', '管理', plansPage),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: _Button(
          '添加订阅或周期收入',
          servicePicker,
          fill: true,
          icon: Icons.event_repeat_rounded,
        ),
      ),
      ],
      if (!compact && bills.isNotEmpty) ...[
        const SizedBox(height: 22),
        group('周期账单', '${bills.length} 个', plansPage),
        for (final item in bills.take(4)) voucher(item, page: 0),
      ],
      if (teaser != null) ...[
        const SizedBox(height: 14),
        GestureDetector(
          key: const Key('home-insights'),
          behavior: HitTestBehavior.opaque,
          onTap: openInsights,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            margin: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: context.surface,
              borderRadius: BorderRadius.circular(23),
              boxShadow: classicShadow,
            ),
            child: Row(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: context.dark
                        ? const Color(0xff423421)
                        : const Color(0xffffefd5),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SizedBox.square(
                    dimension: 40,
                    child: Icon(
                      Icons.lightbulb_outline_rounded,
                      color: context.dark
                          ? const Color(0xfff6b759)
                          : const Color(0xffc1730c),
                      size: 23,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      fitText(
                        teaser.title,
                        type(15.3, weight: strong),
                        alignment: Alignment.centerLeft,
                      ),
                      const SizedBox(height: 3),
                      fitText(
                        context.uiLabel('查看建议'),
                        type(12.7, color: context.secondary),
                        alignment: Alignment.centerLeft,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: context.secondary,
                ),
              ],
            ),
          ),
        ),
      ],
    ];
  }

  Widget _classicTotals(Entries rows, int paid, int income) {
    final label = month.year == today.year
        ? '${month.month}月'
        : '${month.year}年${month.month}月';
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 2),
      child: Column(
        children: [
          SizedBox(
            height: 48,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Semantics(
                    button: true,
                    label: hidden ? '显示全部金额' : '隐藏全部金额',
                    child: GestureDetector(
                      key: const Key('toggle-amounts'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        change(() => hidden = !hidden);
                      },
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: fitText(
                              context.english
                                  ? '${context.shortMonth(month.month)} spending'
                                  : '$label支出',
                              type(14, color: context.secondary),
                              alignment: Alignment.centerLeft,
                            ),
                          ),
                          SizedBox(
                            width: 34,
                            height: 48,
                            child: Icon(
                              hidden
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              size: 17,
                              color: context.secondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: income <= 0
                        ? const SizedBox.shrink()
                        : FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              children: [
                                Text(
                                  context.english ? 'Income  ' : '收入  ',
                                  style: type(13, color: context.secondary),
                                ),
                                Text(
                                  hidden
                                      ? '••••'
                                      : '+${book.displayUnits(income)}',
                                  style: type(
                                    14,
                                    color: context.positive,
                                    weight: strong,
                                  ),
                                ),
                              ],
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 42,
                  child: Transform.translate(
                    offset: const Offset(0, -3),
                    child: Amount(
                      paid,
                      unit: book.base,
                      size: 38,
                      hidden: hidden,
                      align: Alignment.centerLeft,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                context.english ? '${rows.length} entries' : '${rows.length} 笔',
                style: type(14, color: context.secondary),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _priceNote(PriceCoverage prices, DaySpan range) => Padding(
    padding: const EdgeInsets.fromLTRB(21, 0, 21, 3),
    child: Semantics(
      button: true,
      child: GestureDetector(
        key: const Key('summary-prices'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (hidden) return;
          final issues = stats
              .rows(range)
              .where((e) => book.missingPosted(e) || book.estimatesPosted(e))
              .toList();
          browse(prices.note, issues);
        },
        child: SizedBox(
          height: 48,
          child: Row(
            children: [
              Icon(
                Icons.currency_exchange_rounded,
                size: 16,
                color: context.secondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: fitText(
                  prices.note,
                  type(13, color: context.secondary),
                  alignment: Alignment.centerLeft,
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 17,
                color: context.secondary,
              ),
            ],
          ),
        ),
      ),
    ),
  );

  // Use the same posted spending as the detail. Never encode hidden or
  // unpriced spending in the colour split, even for one animation frame.
  Widget _budgetPreview(BudgetStatus status) {
    final prices = budgetIndex.coverage(status.span, flow: Flow.expense);
    final shown = status.enabled && !hidden && prices.missing == 0;
    final over = shown && status.over;
    final en = context.english;
    final paid = weeklyFocus
        ? (en ? 'This week' : '本周已花')
        : (en ? 'This month' : '本月已花');
    final percentage = (status.ratio * 100).round();
    final percent = over && percentage == 100
        ? '>100%'
        : (status.left > 0 && percentage == 100 ? '<100%' : '$percentage%');
    final title = switch ((status.enabled, over)) {
      (false, _) => en ? 'Set budget' : '设置预算',
      (_, true) => en ? 'Over budget' : '超出预算',
      _ => en ? 'Budget left' : '剩余预算',
    };
    final ink = context.dark
        ? const Color(0xffc1c7ff)
        : const Color(0xff323775);
    final subtitle = over ? Colors.white : context.secondary;
    final right = hidden
        ? '••••'
        : prices.describe(book.displayUnits(status.left.abs()));
    Widget side(String caption, String amount, Color color, bool start) {
      final align = start ? Alignment.centerLeft : Alignment.centerRight;
      return Expanded(
        flex: start ? _BudgetPaper.paidPart : 100 - _BudgetPaper.paidPart,
        child: Padding(
          key: Key(start ? 'summary-budget-main' : 'summary-budget-stub'),
          padding: EdgeInsets.fromLTRB(start ? 21 : 8, 9, start ? 12 : 16, 9),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (amount.isEmpty)
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Icon(
                      Icons.add_circle_outline_rounded,
                      color: ink,
                      size: 17,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: fitText(
                        caption,
                        type(15, color: ink, weight: semibold),
                        alignment: align,
                      ),
                    ),
                  ],
                )
              else
                fitText(
                  caption,
                  type(
                    13,
                    color: start ? ink : subtitle,
                    weight: FontWeight.w500,
                  ),
                  alignment: align,
                ),
              if (amount.isNotEmpty) ...[
                const SizedBox(height: 2),
                fitText(
                  amount,
                  type(start ? 17 : 16, weight: strong, color: color),
                  alignment: align,
                ),
              ],
            ],
          ),
        ),
      );
    }

    final labels = Container(
      constraints: const BoxConstraints(minHeight: 66),
      child: Row(
        children: [
          side(
            shown ? '$paid  $percent' : paid,
            hidden
                ? '••••'
                : (prices.missing > 0 && status.enabled
                      ? '—'
                      : prices.describe(book.displayUnits(status.spent))),
            ink,
            true,
          ),
          side(
            title,
            status.enabled ? right : '',
            over ? Colors.white : context.text,
            false,
          ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 9),
      child: Semantics(
        button: true,
        child: GestureDetector(
          key: const Key('summary-budget'),
          behavior: HitTestBehavior.opaque,
          onTap: inspectBudget,
          child: !shown
              ? CustomPaint(
                  painter: _BudgetPaper(context.dark, false, coupon: true),
                  child: labels,
                )
              : TweenAnimationBuilder<double>(
                  key: const Key('overview-budget-line'),
                  tween: Tween(end: status.ratio),
                  duration: Duration(milliseconds: reduce ? 0 : 310),
                  curve: Curves.easeOutCubic,
                  builder: (_, progress, child) => CustomPaint(
                    key: const Key('budget-stub'),
                    painter: _BudgetPaper(
                      context.dark,
                      over,
                      progress: progress,
                      coupon: true,
                    ),
                    child: child,
                  ),
                  child: labels,
                ),
        ),
      ),
    );
  }

  Widget _classicQuickRail() {
    final items = book.templates.where((t) => t.active).toList();
    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: _Button(
          '添加随手记',
          book.templates.isEmpty
              ? () => classicTemplateForm(null)
              : templatesPage,
          icon: Icons.bolt_rounded,
          fill: true,
        ),
      );
    }
    return SizedBox(
      height: _quickTileHeight(context),
      child: ListView.separated(
        key: const PageStorageKey('quick-templates-rail'),
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (ctx, i) => quickTile(items[i]),
      ),
    );
  }

  Widget quickTile(QuickItem template, {bool full = false}) {
    final item = template.entry;
    final payment = quickAccountLabel(template);
    final width = MediaQuery.sizeOf(context).width;
    final amount = hidden
        ? '••••'
        : '${item.income ? '+' : ''}${cash(item.raw, item.unit)}';
    final scaled = MediaQuery.textScalerOf(context).scale(14) > 18;
    final tileWidth = scaled
        ? math.min(233.0, width - 36)
        : ((width - 42) / 2).clamp(151.0, 185.0);
    return _TemplateTap(
      key: Key('quick-${item.id}'),
      onTap: () {
        if (full) Navigator.pop(context);
        quick(item);
      },
      onLongPress: () {
        if (full) Navigator.pop(context);
        edit(
          template: item,
          date: studio
              ? postingDay
              : classic
              ? 0
              : day,
        );
      },
      child: Container(
        width: full ? null : tileWidth,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: full && context.dark
              ? const Color(0xff34343a)
              : context.surface,
          borderRadius: BorderRadius.circular(18),
          boxShadow: full ? null : classicShadow,
        ),
        child: Row(
          children: [
            _quickIcon(item, full ? 39 : 33, frame: full),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Flexible(
                    child: Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type(14, weight: semibold, color: context.text),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Flexible(
                    child: fitText(
                      amount,
                      type(
                        14,
                        color: item.income && !hidden
                            ? context.positive
                            : context.text,
                        weight: strong,
                      ),
                      alignment: Alignment.centerLeft,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Flexible(
                    child: Text(
                      payment,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type(12, color: context.secondary),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<BoxShadow> get classicShadow => [
    BoxShadow(
      color: Colors.black.withValues(alpha: context.dark ? .16 : .065),
      offset: const Offset(0, 5),
      blurRadius: 16,
    ),
    const BoxShadow(
      color: Color(0x08000000),
      blurRadius: 3,
      offset: Offset(0, 1),
    ),
  ];
  Widget _miniMetrics(BudgetStatus status) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Expanded(child: indicator(0, status)),
          const SizedBox(width: 12),
          Expanded(child: indicator(1, status)),
        ],
      ),
    );
  }
}
