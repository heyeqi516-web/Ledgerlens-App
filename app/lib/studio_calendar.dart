part of 'main.dart';

extension _StudioCalendar on _CalendarLedgerState {
  // Month and day share the same rows. Switching scale need not recreate
  // the scroll view, the page header or the sliver delegates.
  Widget _onZoom(Widget Function() child) =>
      ListenableBuilder(listenable: dayChange, builder: (_, _) => child());

  void focusLevel(int d, int level) {
    if (!mounted || !owner.mounted) return;
    if (d == selected.day && level == selected.level && !selected.selecting) {
      return;
    }
    owner.tick();
    if (!selected.selecting &&
        d == selected.day &&
        level > 0 &&
        selected.level > 0) {
      selected.level = level;
      _preferredDay = null;
      dayChange.value++;
      return;
    }
    editSelection(() {
      selected.focus(d.clamp(firstDay, lastDay));
      selected.level = level;
    });
    prepareAdjacent();
  }

  void singleDay(int d) {
    if (d == selected.day && !selected.selecting) {
      focusLevel(d, 2);
      return;
    }
    owner.tick();
    editSelection(() => selected.tap(d));
  }

  void moveLens(int dir) {
    if (dir == 0) return;
    final d = _moveDate(selected.day, selected.level, dir, pageFocus);
    if (d == selected.day) return;
    owner.tick();
    prepareHandoff();
    editSelection(() => selected.day = d, paging: true);
    prepareAdjacent();
  }

  void chooseInterval() {
    owner.press();
    editSelection(() {
      if (selected.selecting) {
        selected.cancel();
      } else {
        selected.start();
      }
    });
  }

  void sendToReport(DaySpan span) {
    owner.window.reset(span.start, span.end, Flow.expense);
    owner.window.custom = true;
    owner.navigate(3, follow: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && owner.mounted && owner.tab == 3) owner.toTop(3);
    });
  }

  Future<void> goToMonth() async {
    final pick = await owner.studioMonthPicker(selected.date);
    if (pick == null || !mounted || !owner.mounted) return;
    final d = dayOffset(
      DateTime(
        pick.year,
        pick.month,
        math.min(selected.date.day, DateTime(pick.year, pick.month + 1, 0).day),
      ),
    );
    if (selected.selecting) {
      editSelection(() => selected.day = d);
    } else {
      focusLevel(d, 1);
    }
  }

  Widget dateHeading(BuildContext ctx) {
    final d = selected.date;
    final title = selected.level == 0
        ? ctx.english
              ? '${d.year}'
              : '${d.year} 年'
        : ctx.monthTitle(d, includeYear: d.year != today.year);
    final range = selected.selecting;
    final small = MediaQuery.sizeOf(ctx).width < 353;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 11, small ? 12 : 16, 5),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              child: GestureDetector(
                key: const Key('calendar-jump'),
                behavior: HitTestBehavior.opaque,
                onTap: goToMonth,
                child: SizedBox(
                  height: 52,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: ClipRect(
                          child: AnimatedSwitcher(
                            duration: Duration(milliseconds: still ? 0 : 228),
                            layoutBuilder: (current, old) => Stack(
                              alignment: Alignment.centerLeft,
                              children: [
                                if (old.isNotEmpty)
                                  ExcludeSemantics(child: old.last),
                                ?current,
                              ],
                            ),
                            transitionBuilder: (child, a) => AnimatedBuilder(
                              animation: a,
                              child: child,
                              builder: (context, content) {
                                final outgoing =
                                    a.status == AnimationStatus.reverse;
                                final value = outgoing
                                    ? a.value * a.value
                                    : Curves.easeOutCubic.transform(a.value);
                                return Opacity(
                                  opacity: value,
                                  child: FractionalTranslation(
                                    translation: Offset(
                                      0,
                                      (outgoing ? -1 : 1) * (1 - value) * 1.03,
                                    ),
                                    child: content,
                                  ),
                                );
                              },
                            ),
                            child: KeyedSubtree(
                              key: ValueKey(title),
                              child: fitText(
                                title,
                                type(
                                  small ? 29 : 32,
                                  weight: strong,
                                  spacing: -.65,
                                  color: ctx.text,
                                ),
                                alignment: Alignment.centerLeft,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.expand_more_rounded,
                        size: 19,
                        color: ctx.secondary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 7),
          if (range) ...[
            ActionIcon(
              Icons.chevron_left_rounded,
              '上个月',
              () => moveLens(-1),
              key: const Key('calendar-earlier'),
            ),
            ActionIcon(
              Icons.chevron_right_rounded,
              '下个月',
              () => moveLens(1),
              key: const Key('calendar-later'),
            ),
          ] else
            SizedBox(
              width: small ? 132 : 144,
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.35,
                child: RepaintBoundary(
                  child: _onZoom(
                    () => _Segments(
                      const ['年', '月', '日'],
                      selected.level,
                      (level) => focusLevel(selected.day, level),
                      key: const Key('calendar-levels'),
                      itemKey: (level) => Key('calendar-level-$level'),
                      touchHeight: 48,
                      reduce: still,
                      height: 39,
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(width: 7),
          if (range)
            _SoftAction(
              ctx.uiLabel('取消'),
              chooseInterval,
              key: const Key('calendar-cancel'),
            )
          else
            _SoftAction(ctx.uiLabel('今天'), () {
              focusLevel(0, selected.level == 0 ? 1 : selected.level);
              owner.toTop(1);
            }, key: const Key('calendar-today')),
        ],
      ),
    );
  }

  Widget dateFigures(BuildContext ctx, DaySpan period, int view) {
    final b = owner.book, stats = owner.stats.forBook(b);
    final value = stats.sum(period, view);
    final prices = stats.coverage(
      period,
      flow: view == 0 ? Flow.expense : Flow.income,
    );
    final label = view == 0 ? '支出' : '收入';
    final color = view == 0 ? ctx.text : ctx.positive;
    return Semantics(
      button: true,
      child: GestureDetector(
        key: Key('calendar-value-$view'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          sendToReport(period);
          if (view == 1) owner.window.flow = Flow.income;
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            fitText(
              owner.hidden || prices.exact
                  ? label
                  : '$label · ${prices.shortNote}',
              type(12.5, color: ctx.secondary),
              alignment: Alignment.centerLeft,
            ),
            const SizedBox(height: 4),
            SizedBox(
              height: 26,
              child: !owner.hidden && prices.missing > 0 && value == 0
                  ? fitText(
                      '待折合',
                      type(17, color: color, weight: semibold),
                      alignment: Alignment.centerLeft,
                    )
                  : Amount(
                      value,
                      unit: b.base,
                      size: 20,
                      hidden: owner.hidden,
                      color: color,
                      align: Alignment.centerLeft,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget dateStrip(BuildContext ctx) {
    final tight =
        MediaQuery.sizeOf(ctx).width < 360 ||
        MediaQuery.textScalerOf(ctx).scale(14) > 17;
    final legend = ctx.english ? 'Calendar key' : '日历图例';
    final period = switch (selected.level) {
      0 => Period.year.at(selected.day),
      2 => DaySpan(selected.day, selected.day),
      _ => Period.month.at(selected.day),
    };
    final chosen = selected.span;
    final hasPoint = chosen != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(21, 0, 16, 10),
      child: SizedBox(
        height: math.max(
          57.0,
          MediaQuery.textScalerOf(ctx).scale(14) * 2.55 + 8,
        ),
        child: Row(
          children: [
            if (selected.selecting) ...[
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    fitText(
                      chosen?.label ?? '选择日期',
                      type(16, weight: strong, color: ctx.text),
                      alignment: Alignment.centerLeft,
                    ),
                    const SizedBox(height: 5),
                    fitText(
                      !hasPoint
                          ? '点起止日期，或长按后拖选'
                          : '${chosen.length} 天${owner.hidden ? '' : '  ·  支出 ${_calendarBalance(chosen)}'}',
                      type(13, color: ctx.secondary),
                      alignment: Alignment.centerLeft,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 7),
              if (chosen != null)
                _SoftAction(
                  '查看报告',
                  () => sendToReport(chosen),
                  key: const Key('calendar-send'),
                  primary: true,
                ),
            ] else ...[
              Expanded(child: dateFigures(ctx, period, 0)),
              const SizedBox(width: 12),
              Expanded(child: dateFigures(ctx, period, 1)),
              ActionIcon(
                Icons.info_outline_rounded,
                legend,
                () => owner.panel<void>(
                  legend,
                  (_) => _CalendarLegend(
                    pool: owner.calendarPool,
                    level: selected.level,
                    hidden: owner.hidden,
                    unit: owner.book.base,
                  ),
                ),
                key: const Key('calendar-legend'),
                fg: ctx.secondary,
                size: 20,
              ),
              _SoftAction(
                ctx.uiLabel('选区'),
                chooseInterval,
                icon: tight ? null : Icons.date_range_outlined,
                key: const Key('calendar-range'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget studioDates(BuildContext ctx) {
    return LayoutBuilder(
      builder: (ctx, box) {
        final width = box.maxWidth.clamp(200.0, 620.0);
        final plate = _DatePlate(
          width - 14,
          owner.book.weekStart,
          MediaQuery.textScalerOf(ctx).scale(14) / 14,
          compact: false,
        );
        final lens = Padding(
          padding: owner.calendarPool
              ? _waterInset
              : const EdgeInsets.fromLTRB(7, 4, 7, 3),
          child: _StudioLens(
            key: const Key('calendar-atlas'),
            day: selected.day,
            preferredDay: pageFocus,
            level: selected.level,
            frame: monthOf(selected.day),
            selection: selected.selecting,
            span: selected.span,
            host: owner,
            grid: plate,
            reduce: still,
            month: month,
            choose: singleDay,
            move: moveLens,
            show: focusLevel,
            beginRange: (d) {
              owner.press();
              editSelection(() {
                selected.drag(d, d);
                selected.day = d;
              });
            },
            previewRange: (d) {
              if (selected.day == d) return;
              owner.tick();
              editSelection(() {
                selected.extent = d;
                selected.day = d;
              });
            },
            endRange: (undo) =>
                editSelection(() => selected.release(undo: undo)),
          ),
        );
        return Center(
          child: SizedBox(
            width: width,
            child: owner.calendarPool
                ? _CalendarPool(
                    key: const Key('calendar-pool'),
                    still: still,
                    child: lens,
                  )
                : DecoratedBox(
                    decoration: BoxDecoration(
                      color: ctx.surface,
                      borderRadius: BorderRadius.circular(23),
                      border: Border.all(
                        color: ctx.text.withValues(
                          alpha: ctx.dark ? .08 : .045,
                        ),
                        width: .9,
                      ),
                    ),
                    child: lens,
                  ),
          ),
        );
      },
    );
  }

  Widget _dayTrail(BuildContext ctx, Entries items) {
    if (selected.level == 1) return heading(items);
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 14, 18, 5),
      child: Row(
        children: [
          Expanded(
            child: fitText(
              items.isEmpty ? '当日流水' : '当日流水  ·  ${items.length} 笔',
              type(17.5, color: ctx.text, weight: strong),
              alignment: Alignment.centerLeft,
            ),
          ),
          ActionIcon(
            Icons.add_rounded,
            '记一笔',
            () => owner.edit(date: selected.day),
            fg: ctx.link,
          ),
        ],
      ),
    );
  }

  String _calendarBalance(DaySpan span, {bool net = false}) {
    final book = owner.book, ix = owner.stats.forBook(book);
    final quote = ix.coverage(span, flow: net ? null : Flow.expense);
    final value = net ? ix.net(span) : ix.sum(span, 0);
    return quote.describe(book.displayUnits(value));
  }

  Widget _paymentDay(BuildContext ctx, Account card) {
    final amount = owner.book.outstanding(card);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 2, 18, 7),
      child: Semantics(
        button: true,
        child: GestureDetector(
          key: Key('calendar-payment-${card.id}'),
          behavior: HitTestBehavior.opaque,
          onTap: () => owner._loanDetail(card),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
            decoration: BoxDecoration(
              color: ctx.surface,
              borderRadius: BorderRadius.circular(17),
            ),
            child: Row(
              children: [
                _AccountEmblem(card, 31),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      fitText(
                        card.name,
                        type(15, color: ctx.text, weight: strong),
                        alignment: Alignment.centerLeft,
                      ),
                      const SizedBox(height: 3),
                      fitText(
                        '还款日  ·  当前欠款',
                        type(12, color: ctx.secondary),
                        alignment: Alignment.centerLeft,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 9),
                Flexible(
                  child: SizedBox(
                    height: 25,
                    child: Amount(
                      amount,
                      unit: card.unit,
                      size: 17.5,
                      hidden: owner.hidden,
                      align: Alignment.centerRight,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 19,
                  color: ctx.secondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // The grid header owns period totals. The area under the grid is for
  // dated actions only. Reuse the month index so grouping a busy schedule
  // never expands the same recurring bills again on each tap.
  Widget _otherDates(BuildContext ctx, int day) {
    final snapshot = month(_monthNumber(dateAt(day)));
    final days = snapshot.days;
    final pending = [
      for (int i = 0; i < days.length; i++)
        if (snapshot.base + i != day &&
            (days[i].pending.isNotEmpty ||
                (!owner.hidden && days[i].terms.isNotEmpty)))
          i,
    ];
    if (pending.isEmpty) return const SliverToBoxAdapter();
    return SliverList.builder(
      key: const Key('calendar-other-dates'),
      itemCount: pending.length + 1,
      itemBuilder: (ctx, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(22, 23, 22, 9),
            child: Text(
              ctx.english
                  ? 'Other scheduled days'
                  : '${snapshot.date.month}月其他待办',
              style: type(17.5, weight: strong, color: ctx.text),
            ),
          );
        }
        final index = pending[i - 1], target = snapshot.base + index;
        final bucket = days[index];
        final count =
            bucket.pending.values.fold(0, (a, b) => a + b) +
            (owner.hidden ? 0 : bucket.terms.length);
        final first = bucket.first;
        final date = dateAt(target);
        final caption = first == null
            ? bucket.terms.first.name
            : first.title.trim().isEmpty
            ? owner.book.labelOf(first)
            : first.title;
        final action = first == null
            ? ctx.english
                  ? 'Payment due'
                  : '还款'
            : switch (first.intent) {
                Flow.income => ctx.english ? 'Expected' : '待收',
                Flow.transfer => ctx.english ? 'Transfer' : '待转',
                _ => ctx.english ? 'Due' : '待扣',
              };
        return Semantics(
          button: true,
          child: GestureDetector(
            key: Key('calendar-upcoming-$target'),
            behavior: HitTestBehavior.opaque,
            onTap: () {
              focusLevel(target, 2);
              owner.toTop(1);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 11),
              child: Row(
                children: [
                  SizedBox(
                    width: 65,
                    child: fitText(
                      ctx.english
                          ? '${date.day}'
                          : '${date.day}日  ${week(date)}',
                      type(13.5, weight: semibold, color: ctx.secondary),
                      alignment: Alignment.centerLeft,
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (first != null)
                    _PlanStamp(owner.book, [first, ?bucket.second], 29)
                  else
                    _AccountEmblem(bucket.terms.first, 29),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(
                      caption,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type(15, weight: semibold, color: ctx.text),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: ctx.english ? 72 : 50,
                    child: fitText(
                      count == 1
                          ? action
                          : ctx.english
                          ? '$count items'
                          : '共 $count 笔',
                      type(13, color: ctx.secondary),
                      alignment: Alignment.centerRight,
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 17,
                    color: ctx.secondary,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget studioCalendar(double top) {
    final ctx = context;
    final year = selected.level == 0;
    final entries = year || selected.selecting
        ? const <Entry>[]
        : owner.book.on(selected.day);
    final terms = year || owner.hidden || selected.selecting
        ? const <Account>[]
        : month(_monthNumber(selected.date)).days[selected.date.day - 1].terms;
    return NotificationListener<ScrollNotification>(
      onNotification: onScroll,
      child: CustomScrollView(
        controller: owner.pages[1],
        key: const PageStorageKey('studio-calendar'),
        scrollCacheExtent: const ScrollCacheExtent.pixels(45),
        slivers: [
          SliverToBoxAdapter(
            child: watchCover(
              Stack(
                key: scene,
                children: [
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            ctx.dark
                                ? const Color(0xff162238)
                                : const Color(0xffedf4fc),
                            ctx.sheet,
                          ],
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.only(top: top),
                    child: Column(
                      children: [
                        RepaintBoundary(
                          child: Column(
                            children: [
                              dateHeading(ctx),
                              _onZoom(() => dateStrip(ctx)),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: _onZoom(() => studioDates(ctx)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (year) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 16, 14, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: fitText(
                        owner.hidden
                            ? '全年结余  ••••'
                            : '全年结余  ${_calendarBalance(Period.year.at(selected.day), net: true)}',
                        type(16, color: ctx.text, weight: strong),
                        alignment: Alignment.centerLeft,
                      ),
                    ),
                    _SoftAction(
                      '年度报告',
                      () => sendToReport(Period.year.at(selected.day)),
                      key: const Key('calendar-year-report'),
                    ),
                  ],
                ),
              ),
            ),
          ] else if (selected.selecting) ...[
            if (selected.span case final DaySpan range)
              SliverToBoxAdapter(
                child: _LensReceipt(
                  host: owner,
                  range: range,
                  go: () => sendToReport(range),
                ),
              ),
          ] else ...[
            _DateActivity(
              day: selected.day,
              still: still,
              buildSlivers: (day, incoming) => [
                SliverToBoxAdapter(
                  child: incoming(_onZoom(() => _dayTrail(ctx, entries))),
                ),
                if (terms.isNotEmpty)
                  SliverList.builder(
                    itemCount: terms.length,
                    itemBuilder: (ctx, i) =>
                        incoming(_paymentDay(ctx, terms[i])),
                  ),
                if (entries.isEmpty && terms.isEmpty)
                  SliverToBoxAdapter(child: incoming(emptyDay(day))),
                SliverList.builder(
                  itemCount: entries.length,
                  itemBuilder: (ctx, i) {
                    final item = entries[i];
                    return KeyedSubtree(
                      key: ValueKey((day, item.id, i)),
                      child: incoming(
                        _onZoom(() => _dayLine(item, i + 1 == entries.length)),
                      ),
                    );
                  },
                ),
              ],
            ),
            _onZoom(
              () => selected.level == 1
                  ? _otherDates(ctx, selected.day)
                  : const SliverToBoxAdapter(),
            ),
          ],
          SliverToBoxAdapter(
            child: SizedBox(height: 114 + MediaQuery.paddingOf(ctx).bottom),
          ),
        ],
      ),
    );
  }

  Widget _dayLine(Entry item, bool last) {
    final detailed = selected.level == 2;
    final bill = item.planned;
    final paper = bill
        ? scheduled(item, monthly: false)
        : owner.voucher(
            item,
            page: 1,
            subtitle: !detailed
                ? null
                : item.transfer
                ? '${owner.book.nameOf(item.account)} → ${owner.book.nameOf(item.to)}'
                : item.note.trim().isNotEmpty
                ? item.note.trim()
                : owner.book.nameOf(item.account),
          );
    return _StudioDayLine(
      time: bill ? '预计' : item.time,
      detailed: detailed,
      last: last,
      sliver: paper,
      planned: bill,
    );
  }
}

// A single animation for all visible rows. Don't hold onto old vouchers:
// they can contain revealed amounts or controls for a different day.
class _DateActivity extends StatefulWidget {
  const _DateActivity({
    required this.day,
    required this.still,
    required this.buildSlivers,
  });
  final int day;
  final bool still;
  final List<Widget> Function(int, Widget Function(Widget)) buildSlivers;
  @override
  State<_DateActivity> createState() => _DateActivityState();
}

class _DateActivityState extends State<_DateActivity>
    with SingleTickerProviderStateMixin {
  late final motion = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 195),
  );
  late final ease = motion.drive(CurveTween(curve: Curves.easeOutCubic));
  late final opacity = ease.drive(Tween(begin: .70, end: 1.0));
  late final displacement = Tween<Offset>(begin: Offset.zero, end: Offset.zero);
  late final offset = ease.drive(displacement);

  @override
  void didUpdateWidget(_DateActivity old) {
    super.didUpdateWidget(old);
    if (widget.still) {
      if (!motion.isCompleted) motion.value = 1;
    } else if (old.day != widget.day && !motion.isAnimating) {
      // Zoom already moves the list with the grid. Only a new day needs
      // an entrance. Closely spaced taps share it instead of flashing.
      final direction = (widget.day - old.day).sign;
      displacement.begin = Offset(direction * .027, 0);
      motion.forward(from: 0);
    }
  }

  @override
  void dispose() {
    motion.dispose();
    super.dispose();
  }

  Widget incoming(Widget child) =>
      SlideTransition(position: offset, child: child);

  @override
  Widget build(BuildContext context) => SliverFadeTransition(
    key: const Key('calendar-day-activity'),
    opacity: opacity,
    sliver: SliverMainAxisGroup(
      slivers: widget.buildSlivers(widget.day, incoming),
    ),
  );
}

class _CalendarLegend extends StatelessWidget {
  const _CalendarLegend({
    required this.pool,
    required this.level,
    required this.hidden,
    required this.unit,
  });
  final int level;
  final bool hidden, pool;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final ink = _DateInk(context, _DatePrint(), hidden, unit);
    String l(String zh, String en) => context.english ? en : zh;
    Widget row(Widget example, String label, {String? symbol}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(
            width: 54,
            height: 34,
            child: Center(child: ExcludeSemantics(child: example)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              semanticsLabel: symbol == null ? null : '$symbol，$label',
              style: type(15, height: 1.32, color: ink.text),
            ),
          ),
        ],
      ),
    );
    Widget mark(
      _DateMark shape,
      Color color,
      String label, {
      double scale = 2.3,
    }) => row(
      CustomPaint(
        size: const Size(32, 30),
        painter: _LegendMark(shape, color, scale),
      ),
      label,
      symbol: context.english
          ? null
          : switch (shape) {
              _DateMark.dot => scale > 3 ? '大圆点' : '实点',
              _DateMark.dash => '短线',
              _DateMark.ring => '空圈',
              _DateMark.card => '卡片',
            },
    );
    Widget number(String text, Color color, [Color? fill]) => Container(
      alignment: Alignment.center,
      width: 38,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(11),
      ),
      child: fitText(text, type(15, color: color, weight: semibold)),
    );
    final year = level == 0, day = level == 2;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hidden || !day)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              hidden
                  ? l('金额已隐藏', 'Amounts hidden')
                  : l(
                      '小字为约值 · $unit · k=千',
                      'Rounded amounts in $unit · k means thousand',
                    ),
              style: type(13, color: ink.muted, height: 1.3),
            ),
          ),
        if (year) ...[
          mark(
            _DateMark.dot,
            ink.coral,
            l('选中日期', 'Large dot · selected day'),
            scale: 3.4,
          ),
          if (!hidden) ...[
            row(
              number('1.2k', ink.blue),
              l('每月净支出', 'Monthly spending after refunds'),
            ),
            mark(
              _DateMark.dot,
              ink.blue,
              l('支出越多点越大', 'Dot · larger means more spent'),
            ),
            mark(
              _DateMark.dash,
              ink.green,
              l('其他流水', 'Dash · other transactions'),
            ),
            mark(
              _DateMark.ring,
              ink.coral,
              l('仅有待办或还款', 'Ring · only bills or payments due'),
            ),
          ],
        ] else if (day) ...[
          row(
            number('8', ink.blue, ink.dark ? ink.quiet : ink.wash),
            l('点周历切换日期', 'Selected day · tap the week to change'),
          ),
          row(number(l('今', 'Today'), ink.coral), l('今天', 'Today')),
        ] else ...[
          if (!hidden) ...[
            row(
              number('26', ink.muted),
              l('当日净支出', 'Daily spending after refunds'),
              symbol: l('无加号，已扣除退款', 'After refunds'),
            ),
            row(
              number('+8', ink.green),
              l('当日收入', 'Income'),
              symbol: l('加号', 'Plus sign'),
            ),
            mark(
              _DateMark.dot,
              ink.green,
              l('同日另有收入', 'Dot · income alongside spending'),
            ),
            mark(
              _DateMark.dash,
              ink.blue,
              l('转账等其他流水', 'Dash · transfer or other entry'),
            ),
            mark(_DateMark.ring, ink.coral, l('待办账单', 'Ring · scheduled bill')),
            mark(_DateMark.card, ink.coral, l('还款日', 'Card · repayment due')),
            Divider(height: 18, color: ink.muted.withValues(alpha: .16)),
          ],
          row(
            pool
                ? Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '8',
                        style: type(16, color: ink.blue, weight: strong),
                      ),
                      Container(
                        width: 18,
                        height: 3,
                        decoration: BoxDecoration(
                          color: ink.blue,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ],
                  )
                : number('8', Colors.white, ink.end),
            l('选中日期', 'Selected day'),
          ),
          row(number('${today.day}', ink.coral, ink.quiet), l('今天', 'Today')),
        ],
      ],
    );
  }
}

class _LegendMark extends CustomPainter {
  const _LegendMark(this.mark, this.color, this.scale);
  final _DateMark mark;
  final Color color;
  final double scale;
  @override
  void paint(Canvas canvas, Size size) =>
      mark.draw(canvas, size.center(Offset.zero), color, scale: scale);
  @override
  bool shouldRepaint(_LegendMark old) =>
      mark != old.mark || color != old.color || scale != old.scale;
}

class _SoftAction extends StatelessWidget {
  const _SoftAction(
    this.text,
    this.onTap, {
    this.icon,
    this.primary = false,
    super.key,
  });
  final String text;
  final VoidCallback onTap;
  final IconData? icon;
  final bool primary;
  @override
  Widget build(BuildContext context) {
    final fill = primary
        ? const Color(0xff2166be)
        : context.link.withValues(alpha: context.dark ? .14 : .085);
    final fore = primary ? Colors.white : context.link;
    return Semantics(
      button: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          height: 48,
          child: Center(
            widthFactor: 1,
            child: Container(
              constraints: const BoxConstraints(
                maxHeight: 42,
                maxWidth: 123,
                minWidth: 48,
              ),
              padding: EdgeInsets.symmetric(
                horizontal: primary ? 14 : 11,
                vertical: 10,
              ),
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(28),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: 16.5, color: fore),
                      const SizedBox(width: 5),
                    ],
                    Text(
                      text,
                      style: type(13.5, color: fore, weight: semibold),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LensReceipt extends StatelessWidget {
  const _LensReceipt({
    required this.host,
    required this.range,
    required this.go,
  });
  final _OverviewState host;
  final DaySpan range;
  final VoidCallback go;
  @override
  Widget build(BuildContext context) {
    final stats = host.stats.forBook(host.book);
    final net = stats.net(range);
    final prices = stats.coverage(range);
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 19, 22, 0),
      child: Semantics(
        button: true,
        child: GestureDetector(
          onTap: go,
          behavior: HitTestBehavior.opaque,
          key: const Key('calendar-range-summary'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: fitText(
                      range.label,
                      type(16.5, color: context.text, weight: strong),
                      alignment: Alignment.centerLeft,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '${range.length} 天',
                    style: type(13, color: context.secondary),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  for (final (name, value) in [
                    ('支出', stats.sum(range, 0)),
                    ('收入', stats.sum(range, 1)),
                    ('结余', net),
                  ])
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: type(12.5, color: context.secondary),
                          ),
                          const SizedBox(height: 4),
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: SizedBox(
                              height: 25,
                              child: Amount(
                                value.abs(),
                                sign: value < 0 ? '−' : '',
                                unit: host.book.base,
                                size: 18,
                                align: Alignment.centerLeft,
                                hidden: host.hidden,
                                color: name == '收入'
                                    ? context.positive
                                    : context.text,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              if (!host.hidden && !prices.exact)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    prices.note,
                    style: type(12.5, color: context.secondary),
                  ),
                ),
              const SizedBox(height: 15),
              Row(
                children: [
                  Text(
                    '查看区间报告',
                    style: type(15, weight: semibold, color: context.link),
                  ),
                  const SizedBox(width: 5),
                  Icon(
                    Icons.arrow_forward_rounded,
                    color: context.link,
                    size: 18,
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
}

class _StudioDayLine extends StatelessWidget {
  const _StudioDayLine({
    required this.time,
    required this.sliver,
    required this.last,
    required this.planned,
    required this.detailed,
  });
  final String time;
  final Widget sliver;
  final bool last, planned, detailed;
  @override
  Widget build(BuildContext context) {
    final color = planned ? context.accent : context.link;
    return Stack(
      children: [
        if (detailed && !last)
          Positioned(
            top: 18,
            left: 22,
            bottom: 0,
            child: Container(
              width: 1.25,
              color: context.text.withValues(alpha: .14),
            ),
          ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (detailed)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 5, 18, 3),
                child: Row(
                  children: [
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: color, width: 1.8),
                        color: planned ? context.sheet : color,
                      ),
                    ),
                    const SizedBox(width: 9),
                    ExcludeSemantics(
                      child: Text(
                        time,
                        style: type(
                          13,
                          weight: semibold,
                          color: context.secondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            // Keep the same ticket, including its recognizers and icon
            // state, when inserting or removing the timeline above it.
            Padding(
              key: const Key('calendar-line-paper'),
              padding: EdgeInsets.only(left: detailed ? 18 : 0),
              child: sliver,
            ),
          ],
        ),
      ],
    );
  }
}

extension _StudioMonthChooser on _OverviewState {
  Future<DateTime?> studioMonthPicker(DateTime reference) {
    int year = reference.year;
    return panel<DateTime>(
      '选择月份',
      (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          void step(int n) {
            if (year + n < 1900 || year + n > 2199) return;
            tick();
            set(() => year += n);
          }

          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  ActionIcon(
                    Icons.keyboard_double_arrow_left,
                    '前十年',
                    () => step(-10),
                  ),
                  ActionIcon(Icons.chevron_left_rounded, '上一年', () => step(-1)),
                  Expanded(
                    child: fitText(
                      '$year 年',
                      type(18, weight: strong, color: ctx.text),
                    ),
                  ),
                  ActionIcon(Icons.chevron_right_rounded, '下一年', () => step(1)),
                  ActionIcon(
                    Icons.keyboard_double_arrow_right,
                    '后十年',
                    () => step(10),
                  ),
                ],
              ),
              _YearChoices(
                year: year,
                selected: reference,
                pick: (month) => Navigator.pop(ctx, month),
              ),
              const SizedBox(height: 12),
              _Button('本月', () => Navigator.pop(ctx, monthOf(0)), fill: true),
            ],
          );
        },
      ),
    );
  }
}
