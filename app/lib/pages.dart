part of 'main.dart';

class _CalendarSelection {
  int day = 0, level = 1;
  int? anchor, extent;
  bool selecting = false;
  int? before;
  int previousLevel = 1;
  (int, int?, int?, bool)? saved;
  void start() {
    if (!selecting) {
      before = day;
      previousLevel = level;
      anchor = extent = null;
    }
    level = 1;
    selecting = true;
  }

  void cancel() {
    if (before != null) {
      day = before!;
      level = previousLevel;
    }
    clear();
  }

  void drag(int a, int b) {
    saved ??= (day, anchor, extent, selecting);
    start();
    anchor = a;
    extent = b;
  }

  void release({bool undo = false}) {
    final old = saved;
    saved = null;
    if (old != null && undo) {
      if (!old.$4) clear();
      day = old.$1;
      anchor = old.$2;
      extent = old.$3;
    }
  }

  DaySpan? get span => anchor == null ? null : DaySpan(low, high);

  int get low => math.min(anchor!, extent ?? anchor!);
  int get high => math.max(anchor!, extent ?? anchor!);
  DateTime get date => dateAt(day);
  void clear() {
    before = null;
    saved = null;
    anchor = extent = null;
    selecting = false;
  }

  void focus(int value) {
    day = value;
    level = 1;
    clear();
  }

  void tap(int value) {
    if (selecting) {
      if (anchor == null || extent != null) {
        anchor = value;
        extent = null;
      } else {
        extent = value;
      }
    } else if (value == day) {
      level = 2;
    }
    day = value;
  }

  void turn(int delta, int min, int max) {
    final d = date;
    final target = DateTime(
      d.year + (level == 0 ? delta : 0),
      d.month + (level == 1 ? delta : 0),
    );
    day =
        (level == 2
                ? day + delta
                : dayOffset(
                    DateTime(
                      target.year,
                      target.month,
                      math.min(
                        d.day,
                        DateTime(target.year, target.month + 1, 0).day,
                      ),
                    ),
                  ))
            .clamp(min, max);
  }
}

class _ReportSelection {
  DaySpan span = Period.month.at(0), initial = Period.month.at(0);
  int get start => span.start;
  int get end => span.end;
  Flow flow = Flow.expense;
  int get view => net
      ? 2
      : flow == Flow.expense
      ? 0
      : 1;
  bool net = false;
  String? selected, selectionLabel;
  int dimension = 0;
  bool pie = false, expanded = false, custom = false;
  int? pending;
  DaySpan? dragOrigin;
  DateTime month = monthOf(0);
  int edge = 0, revision = 0;
  Period? chosenPeriod, initialPeriod;
  int section = 0, graph = 0, comparison = 0;
  void reset(int a, int b, Flow direction, {Period? preset}) {
    custom = false;
    initial = DaySpan.between(a, b);
    chosenPeriod = initialPeriod = preset;
    edge = 0;
    flow = direction;
    net = false;
    selected = selectionLabel = null;
    expanded = false;
    select(initial);
  }

  void select(DaySpan d, {bool zoom = true}) {
    span = d.within(firstDay, lastDay);
    pending = null;
    if (zoom) {
      month = monthOf(span.start);
      revision++;
    }
  }
}

extension _Bookshelf on _OverviewState {
  Widget titleBar(String title, List<Widget> actions) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 6, 13, 8),
    child: SizedBox(
      height: 58,
      child: Row(
        children: [
          if (history.isNotEmpty)
            ActionIcon(
              Icons.arrow_back_ios_new_rounded,
              '返回',
              goBack,
              size: 19,
            ),
          Expanded(
            child: fitText(
              title,
              type(31, weight: FontWeight.w800, spacing: -.6),
              alignment: Alignment.centerLeft,
            ),
          ),
          ...actions,
        ],
      ),
    ),
  );
  Widget eye() => ActionIcon(
    hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined,
    hidden ? '显示金额' : '隐藏金额',
    () => change(() => hidden = !hidden),
    size: 22,
  );
  Widget panelPaper(Widget child, {double pad = 16}) => Container(
    width: double.infinity,
    margin: const EdgeInsets.symmetric(horizontal: 16),
    padding: EdgeInsets.all(pad),
    decoration: BoxDecoration(
      color: context.surface,
      borderRadius: BorderRadius.circular(24),
      border: Border.all(
        width: .6,
        color: context.text.withValues(alpha: .055),
      ),
    ),
    child: child,
  );
  Widget emptyMessage(String label) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 30),
    child: Center(
      child: Text(label, style: type(15, color: context.secondary)),
    ),
  );
  Widget page(String title, List<Widget> actions, List<Widget> content) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          titleBar(title, actions),
          Expanded(
            child: ListView(
              key: PageStorageKey('sheet-$title'),
              controller: pages[tab],
              padding: EdgeInsets.only(
                bottom: 108 + MediaQuery.paddingOf(context).bottom,
              ),
              children: content,
            ),
          ),
        ],
      );
  Widget sections(List<String> names, int active, ValueChanged<int> onTap) =>
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: _Segments(names, active, onTap, reduce: reduce),
      );

  Widget calendarPage() {
    final c = calendar, d = c.date, items = book.on(c.day);
    final range = c.anchor != null;
    final rows = range
        ? book.all
              .where((e) => !e.planned && e.day >= c.low && e.day <= c.high)
              .toList()
        : items;
    final caption = c.level == 0 ? '${d.year} 年' : '${d.year} 年 ${d.month} 月';
    void step(int dir) => change(() => c.turn(dir, first, last));
    return Stack(
      children: [
        page(
          '日历',
          [
            _Button('今天', () => change(() => c.focus(0)), small: true),
            const SizedBox(width: 7),
            _Button(
              c.selecting ? '取消' : '选区',
              () {
                tick();
                change(() => c.selecting ? c.cancel() : c.start());
              },
              small: true,
              primary: c.selecting,
              icon: c.selecting ? null : Icons.date_range_rounded,
            ),
          ],
          [
            sections(
              ['年', '月', '日'],
              c.level,
              (i) => change(() {
                c.level = i;
                if (i != 1) c.clear();
              }),
            ),
            const SizedBox(height: 12),
            calendarTotals(
              c.span ??
                  (c.level == 0
                      ? Period.year.at(c.day)
                      : Period.month.at(c.day)),
            ),
            Column(
              children: [
                Row(
                  children: [
                    ActionIcon(
                      Icons.chevron_left_rounded,
                      '上一页',
                      () => step(-1),
                    ),
                    Expanded(
                      child: GestureDetector(
                        onTap: () => change(() {
                          c.level = c.level == 1 ? 0 : 1;
                          c.clear();
                        }),
                        child: AnimatedSwitcher(
                          duration: Duration(milliseconds: reduce ? 0 : 210),
                          child: SizedBox(
                            key: ValueKey(caption),
                            height: 30,
                            child: fitText(caption, type(20, weight: strong)),
                          ),
                        ),
                      ),
                    ),
                    ActionIcon(
                      Icons.chevron_right_rounded,
                      '下一页',
                      () => step(1),
                    ),
                  ],
                ),
                _CalendarLens(
                  weekStart: book.weekStart,
                  day: c.day,
                  level: c.level,
                  range: c.selecting,
                  reduce: reduce,
                  turn: step,
                  focus: (i) => change(() => c.day = i.clamp(first, last)),
                  commit: (i) {
                    tick();
                    change(() {
                      c.level = i;
                      if (i != 1) c.clear();
                    });
                  },
                  layer: (level) => switch (level) {
                    0 => yearGrid(d.year),
                    1 => monthGrid(d),
                    _ => daySummary(d, items),
                  },
                ),
              ],
            ),
            const SizedBox(height: 15),
            if (c.selecting)
              Padding(
                padding: const EdgeInsets.fromLTRB(17, 0, 17, 12),
                child: Container(
                  decoration: BoxDecoration(
                    color: context.surface,
                    borderRadius: BorderRadius.circular(21),
                  ),
                  padding: const EdgeInsets.fromLTRB(16, 15, 12, 15),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            fitText(
                              !range ? '选择开始日期' : c.span!.label,
                              type(17, weight: strong),
                              alignment: Alignment.centerLeft,
                            ),
                            const SizedBox(height: 6),
                            fitText(
                              !range
                                  ? '点选两天，或长按拖动'
                                  : c.extent == null
                                  ? '再选一天作为结束日'
                                  : hidden
                                  ? '${c.span!.length} 天'
                                  : '${c.span!.length} 天   ·   支出 ${book.showTotal(rows.sum(Flow.expense))}',
                              type(13, color: context.secondary),
                              alignment: Alignment.centerLeft,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (range)
                        _Button(
                          '查看报告',
                          () {
                            window.reset(c.low, c.high, Flow.expense);
                            navigate(3, follow: true);
                          },
                          primary: true,
                          small: true,
                        ),
                    ],
                  ),
                ),
              )
            else
              group(
                c.level == 2 ? '当日流水' : '${shortDate(d)}  ${week(d)}',
                '在概览查看',
                () {
                  navigate(0, follow: true);
                  settle(c.day);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) reveal(0);
                  });
                },
              ),
            if (!c.selecting || range) ...[
              if (rows.isEmpty)
                Center(
                  child: _Button('记一笔', () => edit(), icon: Icons.add_rounded),
                ),
              if (rows.length > 24)
                group(
                  '共 ${rows.length} 笔',
                  '查看全部',
                  () => browse(c.span?.label ?? dayName(c.day), rows),
                ),
              for (final e in rows.take(24))
                if (range) row(e, () => detail(e)) else voucher(e),
            ],
          ],
        ),
      ],
    );
  }

  Widget daySummary(DateTime date, Entries items) {
    final tone = items.isEmpty ? context.accent : items.first.kind.tone;
    return Container(
      key: const Key('day-summary'),
      margin: const EdgeInsets.fromLTRB(4, 5, 4, 7),
      padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 11),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(19),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            mix(context.surface, tone, context.dark ? .32 : .17),
            mix(context.surface, tone, .046),
          ],
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 63,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  height: 23,
                  child: fitText(
                    week(date),
                    type(12, weight: strong, color: context.secondary),
                  ),
                ),
                SizedBox(
                  height: 54,
                  child: fitText(
                    two(date.day),
                    type(46, weight: strong, spacing: -2),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Container(
            height: 74,
            width: .7,
            color: context.text.withValues(alpha: .14),
          ),
          const SizedBox(width: 17),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 18,
                  child: fitText('当日支出', type(13, color: context.secondary)),
                ),
                SizedBox(
                  height: 44,
                  child: Amount(
                    book.inBase(items.sum(Flow.expense)),
                    unit: book.base,
                    size: 33,
                    hidden: hidden,
                    align: Alignment.centerLeft,
                  ),
                ),
                SizedBox(
                  height: 19,
                  child: fitText(
                    hidden
                        ? '收入  ••••'
                        : '收入  +${book.showTotal(items.sum(Flow.income))}',
                    type(13, color: context.positive),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget yearGrid(int year) => Column(
    children: [
      for (int r = 0; r < 4; r++)
        SizedBox(
          height: 100,
          child: Row(
            children: [
              for (int m = r * 3 + 1; m <= r * 3 + 3; m++)
                Expanded(
                  child: GestureDetector(
                    key: ValueKey('month-$m'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => change(
                      () => calendar.focus(
                        dayOffset(
                          DateTime(
                            year,
                            m,
                            math.min(
                              calendar.date.day,
                              DateTime(year, m + 1, 0).day,
                            ),
                          ),
                        ),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(7),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            height: 20,
                            child: fitText(
                              '$m 月',
                              type(
                                13,
                                weight: strong,
                                color: calendar.date.month == m
                                    ? context.accent
                                    : null,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          SizedBox(
                            height: 60,
                            width: double.infinity,
                            child: CustomPaint(
                              painter: _Dots(
                                DateTime(year, m),
                                book,
                                hidden,
                                context.text,
                                context.accent,
                              ),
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
    ],
  );
  Widget monthGrid(DateTime d) {
    final c = calendar;
    return _Month(
      water: false,
      startOfWeek: book.weekStart,
      month: d,
      book: book,
      hidden: hidden,
      focus: c.selecting ? null : c.day,
      span: c.span,
      pick: (i) {
        tick();
        change(() => c.tap(i));
      },
      tick: tick,
      turn: (v) => change(() => c.turn(v, first, last)),
      drag: (a, b) => change(() => c.drag(a, b)),
      dragEnd: () => change(() => c.release()),
      onCancel: () => change(() => c.release(undo: true)),
    );
  }
}

class _Dots extends CustomPainter {
  _Dots(this.base, this.book, this.hidden, this.fg, this.accent);
  final DateTime base;
  final SampleBook book;
  final Color fg, accent;
  final bool hidden;
  @override
  void paint(Canvas canvas, Size size) {
    for (
      int day = 1;
      day <= DateTime(base.year, base.month + 1, 0).day;
      day++
    ) {
      final n = day + (base.weekday - book.weekStart) % 7 - 1;
      final has = !hidden && book.on(dayOffset(base) + day - 1).isNotEmpty;
      canvas.drawCircle(
        Offset((n % 7 + .5) * size.width / 7, (n ~/ 7 + .5) * 10),
        has ? 3 : 2.2,
        Paint()..color = has ? accent : fg.withValues(alpha: .13),
      );
    }
  }

  @override
  bool shouldRepaint(_Dots old) => true;
}

extension _CalendarTotals on _OverviewState {
  Widget calendarTotals(DaySpan span) {
    final paid = stats.sum(span, 0), income = stats.sum(span, 1);
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 3, 19, 13),
      child: Row(
        children: [
          Expanded(
            flex: 6,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${stats.rows(span).length} 笔  ·  支出',
                  style: type(13, color: context.secondary),
                ),
                const SizedBox(height: 4),
                SizedBox(
                  height: 42,
                  child: Amount(
                    book.inBase(paid),
                    unit: book.base,
                    size: 33,
                    hidden: hidden,
                    align: Alignment.centerLeft,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                fitText(
                  hidden ? '收入  ••••' : '收入  ${book.showTotal(income)}',
                  type(14, color: context.secondary, weight: semibold),
                  alignment: Alignment.centerRight,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
