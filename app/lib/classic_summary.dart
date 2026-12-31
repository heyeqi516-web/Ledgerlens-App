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

  bool get weeklyFocus => prefs['budget.focus'] == 'week';
  DaySpan get budgetSpan =>
      weeklyFocus ? book.rangeFor(Period.week) : Period.month.at(0);
  int get focusLimit => weeklyFocus ? book.weekBudget : book.budget;
  SpendingIndex get budgetIndex => stats.budgetOnly.forBook(book);
  Future<void> editFocusBudget() => _classicBudget(weekly: weeklyFocus);

  Widget budgetFocusSwitch() => Padding(
    padding: const EdgeInsets.fromLTRB(22, 8, 18, 9),
    child: Row(
      children: [
        Expanded(
          child: Text('预算', style: type(18, weight: strong)),
        ),
        SizedBox(
          width: 110,
          child: _Segments(
            const ['周', '月'],
            weeklyFocus ? 0 : 1,
            (i) {
              if ((i == 0) == weeklyFocus) return;
              tick();
              setPreference('budget.focus', i == 0 ? 'week' : 'month');
            },
            height: 32,
            reduce: reduce,
            key: const Key('budget-focus'),
          ),
        ),
      ],
    ),
  );
  DaySpan get summarySpan =>
      studio ? book.summaryMonth(month) : Period.month.at(dayOffset(month));

  List<Widget> classicSummary(Entries rows) {
    final range = summarySpan;
    final values = stats.forBook(book);
    final paid = values.sum(range, 0);
    final prices = values.coverage(range);
    final teaser = insightTeaser;
    final todayBills = book.nextBills.reversed
        .where((e) => e.intent == Flow.expense)
        .toList();
    return [
      if (book.demo)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 1, 16, 8),
          child: GestureDetector(
            onTap: switchBook,
            key: const Key('use-personal'),
            child: Container(
              height: 38,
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
                      '示例账本 · 虚构数据',
                      type(12.2, color: context.secondary),
                      alignment: Alignment.centerLeft,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    flex: 4,
                    child: fitText(
                      '使用个人账本',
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
                  '品牌图标未下载',
                  type(14, color: context.secondary),
                  alignment: Alignment.centerLeft,
                ),
              ),
              TextButton(
                key: const Key('brand-wifi-start'),
                onPressed: () => offerBrands(startWifiOnly: true),
                child: Text(
                  'Wi-Fi 下载',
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
        budgetFocusSwitch(),
        _monthBand(),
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
      if (book.draft != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: _Button(
            '继续填写草稿',
            () => edit(resume: true),
            icon: Icons.edit_note_rounded,
            fill: true,
          ),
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
                  '随手记',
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
      if (gapCards.isNotEmpty) ...[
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
      _miniMetrics(),
      const SizedBox(height: 24),
      group('最近记账', '全部', () => navigate(1, follow: studio)),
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
        for (final item in book.all.where((e) => e.counts).take(5))
          voucher(item, page: 0),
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
      if (todayBills.isNotEmpty) ...[
        const SizedBox(height: 22),
        group('待扣账单', '${todayBills.length} 个', plansPage),
        for (final item in todayBills.take(4)) voucher(item, page: 0),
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
                        teaser.count > 1
                            ? '另有 ${teaser.count - 1} 条洞察与建议'
                            : '查看洞察与建议',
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
      if (book.demo && !studio)
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 0),
          child: Text(
            '示例账本 · 数据均为虚构',
            textAlign: TextAlign.center,
            style: type(12.6, color: context.secondary).copyWith(height: 1.55),
          ),
        ),
    ];
  }

  Widget _classicTotals(Entries rows, int paid, int income) {
    final label = month.year == today.year
        ? '${month.month}月'
        : '${month.year}年${month.month}月';
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 3, 22, 11),
      child: Column(
        children: [
          SizedBox(
            height: 27,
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
                              '$label支出',
                              type(14, color: context.secondary),
                              alignment: Alignment.centerLeft,
                            ),
                          ),
                          SizedBox(
                            width: 30,
                            height: 27,
                            child: Icon(
                              hidden
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              size: 15,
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
                                  '收入  ',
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
                '${rows.length} 笔',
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
          height: 39,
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

  Widget _monthBand() {
    final span = weeklyFocus ? budgetSpan : Period.month.at(dayOffset(month));
    final actual = budgetIndex.sum(span, 0);
    final limit = book.inBase(focusLimit);
    final left = limit - actual;
    final noCap = focusLimit <= 0;
    final prices = budgetIndex.coverage(span, flow: Flow.expense);
    final incomplete = prices.missing > 0;
    final excess = left < 0 && !noCap && !incomplete;
    final right = hidden
        ? '••••'
        : !noCap && incomplete
        ? '待折合'
        : book.displayUnits(
            noCap
                ? book.scheduledExpense(span.start, span.end, target: book.base)
                : left.abs(),
          );
    final title = !hidden && incomplete
        ? '已折合支出'
        : hidden || noCap || limit <= 0
        ? '已花'
        : '已花 ${(actual * 100 / limit).round()}%';
    final ratio = hidden || noCap || limit <= 0 || incomplete
        ? .5
        : excess
        ? .69
        : unit(actual / limit);
    final blue = context.dark
        ? const Color(0xffb9bcff)
        : const Color(0xff30336c);
    final red = context.dark
        ? const Color(0xffffa381)
        : const Color(0xffb23e0b);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 1, 16, 9),
      child: GestureDetector(
        onTap: () => budgetPage(weekly: weeklyFocus),
        onLongPress: editFocusBudget,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: ratio),
          duration: Duration(milliseconds: reduce || hidden ? 0 : 395),
          curve: Curves.easeOutCubic,
          builder: (_, r, child) => CustomPaint(
            painter: _CouponBand(r, excess && !hidden, context.dark),
            child: child,
          ),
          child: SizedBox(
            height: 64,
            child: Row(
              children: [
                Expanded(
                  flex: excess && !hidden ? 63 : 54,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(22, 6, 5, 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(
                          height: 18,
                          child: fitText(
                            title,
                            type(13, color: blue.withValues(alpha: .78)),
                          ),
                        ),
                        const SizedBox(height: 2),
                        SizedBox(
                          height: 21,
                          child: fitText(
                            hidden ? '••••' : book.displayUnits(actual),
                            type(17, weight: strong, color: blue),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  flex: excess && !hidden ? 37 : 46,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(9, 6, 21, 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(
                          height: 17,
                          child: fitText(
                            noCap
                                ? '待扣账单'
                                : excess && !hidden
                                ? '已超预算'
                                : '剩余预算',
                            type(
                              12.5,
                              color: excess && !hidden
                                  ? red
                                  : context.secondary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 3),
                        SizedBox(
                          height: 19,
                          child: fitText(
                            right,
                            type(
                              15,
                              weight: strong,
                              color: excess && !hidden ? red : context.text,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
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
      height: 59,
      child: ListView.separated(
        key: const PageStorageKey('quick-templates-rail'),
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (ctx, i) => quickTile(items[i].entry),
      ),
    );
  }

  Widget quickTile(Entry item, {bool full = false}) {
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
        width: full ? null : 150,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: full && context.dark
              ? const Color(0xff2c2c31)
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
                  SizedBox(
                    height: 19,
                    child: fitText(
                      item.title,
                      type(full ? 15 : 13.5, weight: semibold),
                    ),
                  ),
                  const SizedBox(height: 2),
                  SizedBox(
                    height: 17,
                    child: fitText(
                      '${hidden ? '••••' : cash(item.raw, item.unit)}${full ? '' : '  ·  ${book.nameOf(item.account)}'}',
                      type(
                        full ? 14 : 12.5,
                        color: full ? context.text : context.secondary,
                        weight: full ? strong : semibold,
                      ),
                    ),
                  ),
                  if (full)
                    SizedBox(
                      height: 17,
                      child: fitText(
                        book.nameOf(item.account),
                        type(12, color: context.secondary),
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

  Future<void> handPage() => _classicHandPanel();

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
  Widget _miniMetrics() {
    final span = budgetSpan;
    final status = BudgetStatus(
      book.inBase(focusLimit),
      budgetIndex.sum(span, 0),
      span,
    );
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

class _CouponBand extends CustomPainter {
  _CouponBand(this.t, this.alert, this.dark);
  final double t;
  final bool alert, dark;
  @override
  void paint(Canvas c, Size size) {
    final rect = Offset.zero & size;
    final capsule = RRect.fromRectAndRadius(rect, const Radius.circular(17));
    final cut = Path()
      ..fillType = PathFillType.evenOdd
      ..addRRect(capsule)
      ..addOval(Rect.fromCircle(center: rect.centerLeft, radius: 8.5))
      ..addOval(Rect.fromCircle(center: rect.centerRight, radius: 8.5));
    c.save();
    c.clipRRect(capsule);
    c.clipPath(cut);
    c.drawColor(
      dark
          ? const Color(0xff28282f)
          : alert
          ? const Color(0xfffdf0e8)
          : const Color(0xffeaeaf1),
      BlendMode.srcOver,
    );
    final fill = Rect.fromLTWH(0, 0, size.width * t, size.height);
    if (fill.width > 0) {
      c.drawRect(
        fill,
        Paint()
          ..shader = LinearGradient(
            colors: dark
                ? const [Color(0xff373862), Color(0xff343663)]
                : const [Color(0xffe8e8fc), Color(0xffdbdef8)],
          ).createShader(rect),
      );
    }
    c.clipRect(
      Rect.fromLTWH(size.width * t, 0, size.width * (1 - t), size.height),
    );
    final stripe = Paint()
      ..strokeWidth = 1.12
      ..color = (alert ? const Color(0xfff17f47) : const Color(0xff8b8b98))
          .withValues(alpha: alert ? .46 : .22);
    for (double i = fill.width - size.height; i < size.width; i += 6.7) {
      c.drawLine(Offset(i, size.height), Offset(i + size.height, 0), stripe);
    }
    c.restore();
  }

  @override
  bool shouldRepaint(_CouponBand old) =>
      old.t != t || old.alert != alert || old.dark != dark;
}
