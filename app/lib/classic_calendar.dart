part of 'main.dart';

extension _ClassicCalendar on _OverviewState {
  Widget classicCalendar(Animation<double> transition) =>
      _CalendarLedger(this, transition);
}

int _monthNumber(DateTime d) => (d.year - 1900) * 12 + d.month - 1;
DateTime _monthAt(int n) => DateTime(1900, n + 1);
int _monthRows(DateTime first, int weekStart) =>
    ((first.weekday - weekStart) % 7 +
        DateTime(first.year, first.month + 1, 0).day +
        6) ~/
    7;

// PageView ignores all cell taps for the lifetime of its settling spring.
// With a 3.25x viewport the default spring can still be blocking taps when
// the last motion is about one physical pixel. Keep the standard damping
// ratio and page selection, and settle the month without a long slow tail.
class _MonthPhysics extends ScrollPhysics {
  const _MonthPhysics({super.parent});

  static final _settle = SpringDescription.withDampingRatio(
    mass: .5,
    stiffness: 460,
    ratio: 1.1,
  );

  @override
  SpringDescription get spring => _settle;

  @override
  _MonthPhysics applyTo(ScrollPhysics? ancestor) =>
      _MonthPhysics(parent: buildParent(ancestor));
}

// PageController notifies on every scroll pixel. Only the crossing between
// two different month heights needs to trigger a layout. Keep a separate
// value so even a 120 Hz drag across equal months updates just the viewport.
class _MonthPager extends PageController {
  _MonthPager(int initial, this._weekStart)
    : column = ValueNotifier(initial * 7),
      rows = ValueNotifier(
        _monthRows(_monthAt(initial), _weekStart).toDouble(),
      ),
      super(initialPage: initial, keepPage: false) {
    addListener(_syncRows);
  }

  final ValueNotifier<double> rows;
  final ValueNotifier<int> column;
  int _weekStart;
  int _from = -1, _a = 0, _b = 0;

  set weekStart(int value) {
    if (value == _weekStart) return;
    _weekStart = value;
    _from = -1;
    _syncRows();
  }

  void _syncRows() {
    final at = hasClients && position.hasContentDimensions ? page : null;
    final p = (at ?? initialPage.toDouble()).clamp(0.0, 3599.0);
    column.value = (p * 7).floor();
    final from = p.floor();
    if (from != _from) {
      _from = from;
      _a = _monthRows(_monthAt(from), _weekStart);
      _b = _monthRows(_monthAt(from + 1), _weekStart);
    }
    rows.value = _a + (_b - _a) * (p - from);
  }

  // Seven bits, Monday-first or Sunday-first according to the grid. Include
  // one column beyond each visible edge for the moving glass and shadows.
  // A fast jump materialises every exposed column in the very same frame.
  int visibleColumns(int month) {
    final x = column.value - 7 * month;
    final first = (x - 1).clamp(0, 7);
    final end = (x + 9).clamp(0, 7);
    return ((1 << end) - 1) & ~((1 << first) - 1);
  }

  @override
  void dispose() {
    column.dispose();
    rows.dispose();
    super.dispose();
  }
}

const _calendarRed = Color(0xffef3b2e);
const _calendarIndigo = Color(0xff585bd5);

class _CalendarLedger extends StatefulWidget {
  const _CalendarLedger(this.owner, this.transition);
  final _OverviewState owner;
  final Animation<double> transition;
  @override
  State<_CalendarLedger> createState() => _CalendarLedgerState();
}

class _CalendarLedgerState extends State<_CalendarLedger>
    with WidgetsBindingObserver {
  _OverviewState get owner => widget.owner;
  _CalendarSelection get selected => owner.calendar;
  bool get reduced => owner.reduce;
  bool get still => reduced || owner.powerSave.value != false;
  bool tracking = false, sizing = false, showingDay = false;
  final scene = GlobalKey();
  final shadows = _DayShadows();
  final monthInk = <int, ui.Image>{};
  (TextStyle, TextDirection, Locale?)? inkStyle;
  Timer? warmTick;
  bool unobscured = false;
  static const _bleed = 16.0;
  final dayChange = ValueNotifier<int>(0);
  final monthChange = ValueNotifier<int>(0);
  final months = <int, _MonthLedger>{};
  final _terms = <int, List<Account>>{};
  LedgerBook? monthBook;
  int monthRevision = -1;
  DateTime? monthAnchor;
  String? monthBase;

  _MonthLedger month(int n) {
    final book = owner.book;
    if (book != monthBook ||
        book.revision != monthRevision ||
        monthBase != book.base ||
        monthAnchor != today) {
      months.clear();
      monthBook = book;
      monthRevision = book.revision;
      monthAnchor = today;
      monthBase = book.base;
      _terms.clear();
      if (owner.classic) {
        // A card can have a due day without any scheduled transfer. Show
        // only the next reminder, never a fabricated payment or forecast.
        for (final a in book.obligations) {
          if (a.dueDay <= 0 ||
              a.type.claim ||
              book.outstanding(a) == 0 ||
              book.paymentPlan(a) != null) {
            continue;
          }
          final d = dayOffset(nextCardDue(a.dueDay));
          (_terms[d] ??= <Account>[]).add(a);
        }
      }
    }
    if (!months.containsKey(n)) {
      if (owner.classic) {
        // Three years fit while paging the annual grid. Evict complete
        // years to avoid recomputing an adjacent month for each pointer.
        if (months.length >= 48) {
          months.removeWhere((k, _) => (k ~/ 12 - n ~/ 12).abs() > 1);
        }
      } else if (months.length >= 3) {
        months.removeWhere((key, _) => (key - n).abs() > 1);
      }
    }
    return months.putIfAbsent(n, () {
      final page = _MonthLedger(book, _monthAt(n));
      for (final e in _terms.entries) {
        final i = e.key - page.base;
        if (i >= 0 && i < page.days.length) page.days[i].terms = e.value;
      }
      return page;
    });
  }

  late var mode = TickerMode.getValuesNotifier(context);

  void tabStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      updateVisibility();
    }
  }

  void updateVisibility() {
    if (mode.value.enabled && active && widget.transition.isCompleted) {
      trackScroll();
      prepareAdjacent();
    }
  }

  final scrolling = <Axis>{};
  int? swipeDay, lastDetent;
  // Paging through a short month must not destroy an explicitly chosen day.
  // A new tap or a date supplied by another page establishes a fresh anchor.
  int? _pageFocus, _preferredDay;
  int get pageFocus => _pageFocus == selected.day && _preferredDay != null
      ? _preferredDay!
      : selected.date.day;
  bool onScroll(ScrollNotification notice) {
    if (notice is ScrollStartNotification) {
      warmTick?.cancel();
      scrolling.add(notice.metrics.axis);
      if (notice.metrics.axis == Axis.horizontal &&
          notice.dragDetails != null) {
        swipeDay = selected.day;
        lastDetent = null;
      }
    } else if (notice is ScrollEndNotification) {
      scrolling.remove(notice.metrics.axis);
      if (scrolling.isEmpty) prepareAdjacent();
      if (notice.metrics.axis == Axis.horizontal) {
        swipeDay = null;
        lastDetent = null;
      }
    }
    return false;
  }

  bool active = true, outside = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    owner.powerSave.addListener(powerChanged);
    owner.pages[1]!.addListener(trackScroll);
    widget.transition.addStatusListener(tabStatus);
    mode.addListener(updateVisibility);
    updateVisibility();
  }

  @override
  void activate() {
    super.activate();
    mode = TickerMode.getValuesNotifier(context);
    mode.addListener(updateVisibility);
    updateVisibility();
  }

  @override
  void deactivate() {
    mode.removeListener(updateVisibility);
    super.deactivate();
  }

  void trackScroll() {
    if (tracking || !active || !mounted || !mode.value.enabled) return;
    tracking = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      tracking = false;
      if (!mounted) return;
      final scroll = owner.pages[1]!;
      final box = scene.currentContext?.findRenderObject();
      if (scroll.positions.length != 1 || box is! RenderBox || !box.hasSize) {
        return;
      }
      final out = scroll.offset >= box.size.height;
      if (outside != out) setState(() => outside = out);
    });
  }

  void powerChanged() {
    if (!mounted) return;
    setState(() {});
    if (still) {
      warmTick?.cancel();
      earlyMonth?.cancel();
    } else {
      updateVisibility();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final on = state == AppLifecycleState.resumed;
    if (!on) {
      warmTick?.cancel();
      earlyMonth?.cancel();
      pointers.clear();
      scrolling.clear();
      swipeDay = null;
      lastDetent = null;
      sizing = false;
    }
    if (mounted && on != active) setState(() => active = on);
    if (mounted && on) updateVisibility();
  }

  void editSelection(VoidCallback action, {bool paging = false}) {
    if (!mounted) return;
    final anchor = paging && selected.level != 2 ? pageFocus : null;
    setState(action);
    _pageFocus = selected.day;
    _preferredDay = anchor;
  }

  int get index => _monthNumber(selected.date);
  late final pages = _MonthPager(index, owner.book.weekStart);
  final pointers = <int>{};
  bool showingYear = false;
  double drag = 0;

  @override
  void didUpdateWidget(_CalendarLedger old) {
    super.didUpdateWidget(old);
    if (old.transition != widget.transition) {
      old.transition.removeStatusListener(tabStatus);
      widget.transition.addStatusListener(tabStatus);
      updateVisibility();
    }
    pages.weekStart = owner.book.weekStart;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    owner.powerSave.removeListener(powerChanged);
    owner.pages[1]!.removeListener(trackScroll);
    widget.transition.removeStatusListener(tabStatus);
    warmTick?.cancel();
    for (final image in monthInk.values) {
      image.dispose();
    }
    shadows.dispose();
    dayChange.dispose();
    monthChange.dispose();
    pages.dispose();
    super.dispose();
  }

  void selectDay(int day, {bool jump = false, bool feedback = true}) {
    if (!mounted || !owner.mounted) return;
    final target = day.clamp(firstDay, lastDay);
    final previous = index;
    final current = _monthNumber(dateAt(target));
    if (target != selected.day) {
      if (feedback) owner.tick();
      selected.focus(target);
      if (previous != current) monthChange.value++;
      dayChange.value++;
    }
    if (jump && previous != current && pages.hasClients) {
      if (!reduced && (current - previous).abs() == 1) {
        pages.animateToPage(
          current,
          duration: const Duration(milliseconds: 370),
          curve: Curves.easeOutQuart,
        );
      } else {
        pages.jumpToPage(current);
      }
    }
  }

  // Calendar text and selection change at the detent. Give newly laid
  // out receipts their own frame slots instead of mounting the entire day's
  // vouchers in the same vsync as the incoming date column.
  bool crossing = false;

  void prepareHandoff() {
    owner.meter.mark('日历翻月');
    if (!still && !crossing) {
      crossing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => crossing = false);
    }
  }

  void monthChanged(int n) {
    if (index == n || sizing || showingYear) return;
    prepareHandoff();
    final origin = swipeDay;
    final returning = origin != null && _monthNumber(dateAt(origin)) == n;
    // Reversing before release must not lose an existing selection. Let
    // the user scrub across the midpoint without buzzing on every reversal.
    final feedback = !returning && lastDetent != n;
    if (feedback && origin != null) lastDetent = n;
    selectDay(
      returning
          ? origin
          : n == _monthNumber(today)
          ? 0
          : dayOffset(_monthAt(n)),
      feedback: feedback,
    );
  }

  void turn(int step) {
    final n = (index + step).clamp(0, 3599);
    if (index == n) return;
    selectDay(
      n == _monthNumber(today) ? 0 : dayOffset(_monthAt(n)),
      jump: true,
    );
  }

  void returnToToday() {
    selectDay(0, jump: true);
    owner.toTop(1);
  }

  Future<void> openDay(int d) async {
    if (sizing || showingYear || showingDay || !mounted) return;
    showingDay = true;
    try {
      if (selected.day != d) selectDay(d);
      await owner.dayLedger(d);
    } finally {
      showingDay = false;
    }
  }

  Future<void> openYear() async {
    if (showingYear) return;
    showingYear = true;
    owner.tick();
    final start = selected.date;
    final result = await owner.surface<int>(
      (_) => _YearLedger(owner, start),
      routeName: 'calendar-year',
    );
    if (!mounted) return;
    showingYear = false;
    if (sizing) setState(() => sizing = false);
    pointers.clear();
    if (result != null) {
      selectDay(result, jump: true);
      owner.toTop(1);
    }
  }

  // The native pager handles flings, touchpads and accessibility. Give a
  // deliberate, slow horizontal start the same short run-up as the date
  // ruler, then hand its deltas to the pager's own scroll activity. If
  // Flutter wins on a larger first move, only its recognizer receives it.
  Drag? earlyMonth;
  void startMonth(DragStartDetails d) {
    if (!mounted ||
        !active ||
        sizing ||
        showingYear ||
        showingDay ||
        pointers.length != 1 ||
        !pages.hasClients) {
      return;
    }
    earlyMonth = pages.position.drag(d, () => earlyMonth = null);
  }

  void watchDown(PointerDownEvent e) {
    pointers.add(e.pointer);
    if (pointers.length == 2) {
      earlyMonth?.cancel();
      setState(() => sizing = true);
      if (pages.hasClients) pages.jumpToPage(index);
    }
  }

  void watchEnd(int id) {
    pointers.remove(id);
    if (pointers.isNotEmpty || !sizing) return;
    // Tap recognizers run after Listener.onPointerUp. Keep both fingers
    // blocked until those callbacks have drained.
    Future<void>.microtask(() {
      if (mounted && sizing && pointers.isEmpty) setState(() => sizing = false);
    });
  }

  Widget header() {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (_) => drag = 0,
      onHorizontalDragUpdate: (d) => drag += d.delta.dx,
      onHorizontalDragEnd: (d) {
        if (drag.abs() > 38 || (d.primaryVelocity ?? 0).abs() > 480) {
          turn((drag == 0 ? d.primaryVelocity ?? 0 : drag) > 0 ? -1 : 1);
        }
      },
      child: SizedBox(
        height: 156,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 12, 18, 0),
              child: Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      key: const Key('calendar-month-title'),
                      behavior: HitTestBehavior.opaque,
                      onTap: returnToToday,
                      onLongPress: openYear,
                      child: SizedBox(
                        height: 46,
                        child: ListenableBuilder(
                          listenable: monthChange,
                          builder: (_, _) => AnimatedSwitcher(
                            duration: Duration(milliseconds: reduced ? 0 : 155),
                            child: Align(
                              // A quick reversal can revisit the same month
                              // while its previous title is still fading out.
                              key: ValueKey((index, monthChange.value)),
                              alignment: Alignment.centerLeft,
                              child: fitText(
                                '${selected.date.month}月',
                                type(
                                  36,
                                  weight: FontWeight.w900,
                                  spacing: -1.1,
                                  color: Colors.white,
                                ),
                                alignment: Alignment.centerLeft,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  _CalendarControl(
                    '年',
                    openYear,
                    key: const Key('calendar-year'),
                    wide: true,
                  ),
                  const SizedBox(width: 10),
                  _CalendarControl(
                    '记一笔',
                    () => owner.edit(date: selected.day),
                    key: const Key('calendar-add'),
                    icon: Icons.add_rounded,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 9),
            ListenableBuilder(
              listenable: monthChange,
              builder: (_, trailing) {
                final period = Period.month.at(selected.day);
                return _LedgerSummary(
                  owner,
                  period,
                  count: month(index).count,
                  trailing: trailing,
                  onTap: (flow) {
                    owner.window.reset(period.start, period.end, flow);
                    owner.navigate(3, follow: true);
                  },
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget monthPanel() {
    final book = owner.book;
    final start = book.weekStart;
    return LayoutBuilder(
      builder: (ctx, box) {
        final step = ((box.maxWidth - 16) / 7).clamp(43.0, 55.0);
        final actualStep = (step + 3.8).clamp(45.0, 55.0);
        // A 3.25x screen has a repeating fractional width. Pager offsets
        // span 3,600 months. A binary fraction keeps their boundaries exact
        // after multiplication, down to less than 1/1,024 of a logical pixel.
        final pageWidth =
            (math.max(0, box.maxWidth - 16) * 1024).floor() / 1024;
        final pager = PageView.builder(
          key: const Key('calendar-swipe'),
          controller: pages,
          dragStartBehavior: DragStartBehavior.down,
          physics: sizing
              ? const NeverScrollableScrollPhysics(parent: _MonthPhysics())
              : const _MonthPhysics(),
          itemCount: 3600,
          onPageChanged: monthChanged,
          itemBuilder: (ctx, n) => OverflowBox(
            alignment: Alignment.topCenter,
            minHeight: 0,
            maxHeight: 6 * actualStep,
            child: Align(
              alignment: Alignment.topCenter,
              child: ListenableBuilder(
                listenable: dayChange,
                builder: (_, _) => _CalendarTiles(
                  pages: pages,
                  month: month(n),
                  shadows: shadows,
                  owner: owner,
                  step: actualStep,
                  selected: selected.day,
                  weekStart: start,
                  details: openDay,
                  select: (d) {
                    if (showingYear || sizing || showingDay) return;
                    if (d == selected.day) {
                      openDay(d);
                    } else {
                      selectDay(d);
                    }
                  },
                ),
              ),
            ),
          ),
        );
        return DecoratedBox(
          decoration: BoxDecoration(
            color: ctx.surface,
            borderRadius: BorderRadius.circular(23),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 11),
              SizedBox(
                height: 24,
                child: Row(
                  children: [
                    for (int i = 0; i < 7; i++)
                      Expanded(
                        child: fitText(
                          '一二三四五六日'[(start + i - 1) % 7],
                          type(
                            13,
                            weight: FontWeight.w400,
                            color: ctx.dark
                                ? Colors.white70
                                : const Color(0xff5d5d62),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 5),
              ValueListenableBuilder<double>(
                valueListenable: pages.rows,
                child: Listener(
                  onPointerDown: watchDown,
                  onPointerCancel: (e) => watchEnd(e.pointer),
                  onPointerUp: (e) => watchEnd(e.pointer),
                  child: RawGestureDetector(
                    excludeFromSemantics: true,
                    gestures: <Type, GestureRecognizerFactory>{
                      _DateDrag:
                          GestureRecognizerFactoryWithHandlers<_DateDrag>(
                            _DateDrag.new,
                            (g) {
                              g.gestureSettings = const DeviceGestureSettings(
                                touchSlop: 4,
                              );
                              g.dragStartBehavior = DragStartBehavior.down;
                              g.onStart = startMonth;
                              g.onUpdate = (d) => earlyMonth?.update(d);
                              g.onEnd = (d) => earlyMonth?.end(d);
                              g.onCancel = () => earlyMonth?.cancel();
                            },
                          ),
                    },
                    child: pager,
                  ),
                ),
                builder: (_, rows, child) => SizedBox(
                  width: pageWidth,
                  height: actualStep * rows + 6,
                  child: child,
                ),
              ),
              const SizedBox(height: 29),
            ],
          ),
        );
      },
    );
  }

  Widget heading(Entries entries) {
    final date = selected.date;
    final ledger = owner.book;
    final index = owner.stats.forBook(ledger);
    final span = DaySpan(selected.day, selected.day);
    final prices = index.coverage(span);
    final paid = index.sum(span, 0), earned = index.sum(span, 1);
    final label =
        '${shortDate(date)} ${week(date)}${selected.day == 0 ? ' · 今天' : ''}';
    String amount(int n) => owner.hidden ? '••••' : cash(n, ledger.base);
    Widget money(String title, int value) => Text.rich(
      TextSpan(
        text: '$title ',
        style: type(14, color: context.secondary),
        children: [
          TextSpan(
            text: amount(value),
            style: type(14, weight: strong, color: context.text),
          ),
        ],
      ),
      maxLines: 1,
    );
    final refunds = entries.any((e) => e.isRefund);
    final hasExpense = paid != 0 || refunds;
    final split = hasExpense && earned > 0;
    final values = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (hasExpense) money(refunds ? '净支出' : '支出', paid),
        if (split) const SizedBox(width: 14),
        if (earned > 0) money('收入', earned),
      ],
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(22, split ? 24 : 12, 22, split ? 9 : 0),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => openDay(selected.day),
        key: const Key('calendar-selected-day'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: split ? 27 : 48,
              child: Row(
                children: [
                  Flexible(
                    flex: split ? 6 : 7,
                    child: fitText(
                      label,
                      type(18, weight: FontWeight.w800, spacing: -.24),
                      alignment: Alignment.centerLeft,
                    ),
                  ),
                  if (!split) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 5,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: values,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (split)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: SizedBox(
                  height: 20,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: values,
                  ),
                ),
              ),
            if (!owner.hidden && !prices.exact)
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text(
                  prices.note,
                  style: type(12.5, color: context.secondary),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget emptyDay(int day) {
    final canPost = day <= 0;
    final text = Text(
      canPost
          ? (context.english ? 'No entries this day' : '这天还没有记账')
          : (context.english ? 'No recurring bills this day' : '这天没有周期账单'),
      style: type(14.5, color: context.secondary),
    );
    final content = Container(
      key: Key(canPost ? 'calendar-empty-day' : 'calendar-no-due'),
      margin: const EdgeInsets.fromLTRB(16, 3, 16, 0),
      alignment: Alignment.center,
      constraints: const BoxConstraints(minHeight: 80),
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
      decoration: BoxDecoration(
        border: Border.all(color: context.text.withValues(alpha: .12)),
        borderRadius: BorderRadius.circular(21),
      ),
      child: canPost
          ? Wrap(
              spacing: 19,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.center,
              children: [
                text,
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add_rounded, size: 21, color: context.link),
                    const SizedBox(width: 5),
                    Text(
                      '记一笔',
                      style: type(15.5, weight: semibold, color: context.link),
                    ),
                  ],
                ),
              ],
            )
          : text,
    );
    if (!canPost) return content;
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => owner.edit(date: day),
        child: content,
      ),
    );
  }

  Widget scheduled(Entry bill, {required bool monthly}) {
    final date = shortDate(dateAt(bill.day));
    final status = monthly ? _when(bill.day) : bill.category;
    // The stub already describes the payment state. In a narrow ticket
    // keep the day intact, retaining urgency and the full spoken date.
    final compact =
        MediaQuery.sizeOf(context).width < 350 ||
        MediaQuery.textScalerOf(context).scale(14) > 16;
    final caption = compact && monthly && bill.day > 2
        ? date
        : '$date  ·  $status';
    return Padding(
      key: ValueKey(
        'calendar-${monthly ? 'month' : 'day'}-${bill.id}-${bill.day}',
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 1),
      child: _Voucher(
        key: ObjectKey(bill),
        item: bill,
        owner: owner.book,
        hide: owner.hidden,
        reduce: owner.reduce,
        spokenDate: monthly ? '$date，$status' : date,
        subtitle: caption,
        open: () => owner.plannedDetail(bill),
        tick: owner.tick,
      ),
    );
  }

  // The summary always follows the civil month on the grid. A statement
  // payday, projected charges and transfers cannot move its cash totals.
  Widget monthTotals(String label, DaySpan period, int count) {
    final totals = owner.stats.forBook(owner.book);
    final paid = totals.sum(period, 0), earned = totals.sum(period, 1);
    Widget money(String title, int amount) => Text.rich(
      TextSpan(
        text: '$title ',
        style: type(13.5, color: context.secondary),
        children: [
          TextSpan(
            text: owner.hidden ? '••••' : cash(amount, owner.book.base),
            style: type(14, weight: strong, color: context.text),
          ),
        ],
      ),
    );
    return Padding(
      key: const Key('calendar-month-totals'),
      padding: const EdgeInsets.fromLTRB(22, 25, 22, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: fitText(
                  '$label流水',
                  type(18, weight: FontWeight.w800),
                  alignment: Alignment.centerLeft,
                ),
              ),
              const SizedBox(width: 10),
              Text('$count 笔', style: type(14, color: context.secondary)),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 15,
            runSpacing: 2,
            children: [
              money('支出', paid),
              money('收入', earned),
              money('结余', totals.net(period)),
            ],
          ),
        ],
      ),
    );
  }

  Widget monthQueue() {
    final snapshot = month(index), book = owner.book;
    final date = snapshot.date;
    final label =
        '${date.year == today.year ? '' : '${date.year}年'}${date.month}月';
    final span = Period.month.at(snapshot.base);
    // The number of lines is known from the date stamps. Only enumerate
    // exact occurrences for the selected month once the queue is in view.
    late final agenda = snapshot.agenda(book);
    final lines = snapshot.pendingCount + snapshot.intents.length;
    return SliverList.builder(
      itemCount: 1 + math.max(1, lines),
      itemBuilder: (ctx, i) {
        if (i == 0) return monthTotals(label, span, snapshot.count);
        if (lines == 0) {
          return Padding(
            key: const Key('calendar-month-empty'),
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Text(
              ctx.english ? 'No recurring bills this month' : '本月没有周期账单',
              style: type(13.5, color: ctx.secondary),
            ),
          );
        }
        final item = agenda[i - 1];
        if (item is Entry) return scheduled(item, monthly: true);
        final group = item as _CalendarBillGroup;
        final action = switch (group.intent) {
          Flow.income => '待收',
          Flow.transfer => '待转',
          _ => '还要扣',
        };
        final amount = owner.hidden
            ? '••••'
            : group.unpriced
            ? '部分账单缺少报价'
            : cash(group.total, book.base);
        return Padding(
          key: Key('calendar-month-${group.intent.name}-due'),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: Text(
            '$label$action $amount',
            style: type(15, color: ctx.secondary, weight: semibold),
          ),
        );
      },
    );
  }

  // This faint background numeral would otherwise request a 709 px font
  // at 3.25x density next to the small dates. Keep the original type metrics
  // in one logical-resolution mask, independent of the scrolling glyph atlas.
  // Only the decorative month is rasterised. Header and dates stay live text.
  // Keep only three unlabelled month masks. Date cells and amounts remain
  // live, including while reversing a drag. Warm one neighbouring aggregate
  // per idle interval, only on the visible, settled calendar.
  void prepareAdjacent() {
    warmTick?.cancel();
    final center = index;
    void prepare(int direction) {
      warmTick = Timer(const Duration(milliseconds: 86), () {
        if (!mounted ||
            !active ||
            outside ||
            still ||
            showingYear ||
            showingDay ||
            !mode.value.enabled ||
            !widget.transition.isCompleted ||
            index != center ||
            pointers.isNotEmpty ||
            scrolling.isNotEmpty ||
            owner.tab != 1 ||
            !unobscured) {
          return;
        }
        final n = center + direction;
        if (owner.classic && n >= 0 && n < 3600) {
          month(n);
        } else if (n >= 0 && n < 3600 && inkStyle != null) {
          final m = month(n);
          paintMonth(m.date.month);
          final d = n == _monthNumber(today) ? 0 : m.base;
          owner.book.on(d);
        }
        if (direction == -1) prepare(1);
      });
    }

    if (!still && active && !outside) prepare(-1);
  }

  ui.Image paintMonth(int month) {
    final (style, direction, locale) = inkStyle!;
    if (monthInk.containsKey(month)) return monthInk[month]!;
    final current = selected.date.month;
    if (monthInk.length >= 3) {
      final retire = monthInk.keys.firstWhere(
        (m) => (m - current) % 12 > 1 && (current - m) % 12 > 1,
        orElse: () => monthInk.keys.firstWhere((m) => m != current),
      );
      monthInk.remove(retire)?.dispose();
    }
    final text = TextPainter(
      text: TextSpan(text: '$month', style: style),
      textDirection: direction,
      locale: locale,
      textScaler: TextScaler.noScaling,
    )..layout();
    try {
      final width = (text.width + 2 * _bleed).ceilToDouble();
      final image = _materialTexture(
        Size(width, text.height),
        1,
        (c) => text.paint(c, Offset(width - text.width - _bleed, 0)),
      );
      return monthInk[month] = image;
    } finally {
      text.dispose();
    }
  }

  Widget watermark() {
    final month = selected.date.month;
    final style = DefaultTextStyle.of(context).style.merge(
      type(
        218,
        spacing: -13,
        color: Colors.white.withValues(alpha: context.dark ? .052 : .108),
        weight: FontWeight.w900,
        height: 1.205,
      ),
    );
    final direction = Directionality.of(context);
    final locale = Localizations.maybeLocaleOf(context);
    final appearance = (style, direction, locale);
    if (appearance != inkStyle) {
      for (final image in monthInk.values) {
        image.dispose();
      }
      monthInk.clear();
      inkStyle = appearance;
    }
    return RawImage(
      key: const Key('calendar-watermark'),
      image: paintMonth(month),
      filterQuality: FilterQuality.low,
    );
  }

  Widget watchCover(Widget panel) => Builder(
    builder: (scope) {
      final visible =
          active && !outside && ModalRoute.isCurrentOf(scope) != false;
      unobscured = visible;
      return TickerMode(enabled: visible, child: panel);
    },
  );

  @override
  Widget build(BuildContext context) {
    final top = math.max(28.0, MediaQuery.paddingOf(context).top);
    trackScroll();
    if (owner.studio || !_referenceSurface) {
      return studioCalendar(top);
    }
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: NotificationListener<ScrollNotification>(
        onNotification: onScroll,
        child: CustomScrollView(
          controller: owner.pages[1],
          key: const PageStorageKey('classic-calendar'),
          // A month crossing invalidates the day and upcoming queue together.
          // Only prefetch the first incoming row below the glass.
          scrollCacheExtent: const ScrollCacheExtent.pixels(56),
          slivers: [
            SliverToBoxAdapter(
              child: watchCover(
                Stack(
                  key: scene,
                  clipBehavior: Clip.none,
                  children: [
                    const Positioned.fill(child: _CalendarWash()),
                    Positioned(
                      right: -5 - _bleed,
                      top: top + 26,
                      child: IgnorePointer(
                        child: ExcludeSemantics(
                          child: ListenableBuilder(
                            listenable: monthChange,
                            builder: (_, _) => watermark(),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.only(top: top),
                      child: Column(
                        children: [
                          header(),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            child: monthPanel(),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            ListenableBuilder(
              listenable: dayChange,
              builder: (_, _) {
                final entries = owner.book.on(selected.day);
                return SliverMainAxisGroup(
                  slivers: [
                    SliverToBoxAdapter(child: heading(entries)),
                    if (entries.isEmpty)
                      SliverToBoxAdapter(child: emptyDay(selected.day)),
                    SliverList.builder(
                      itemCount: entries.length,
                      itemBuilder: (ctx, i) {
                        final item = entries[i];
                        return _IncomingSlip(
                          key: ValueKey((selected.day, i)),
                          frames: crossing ? 1 + math.min(i, 2) : 0,
                          extra: item.planned ? 2 : 0,
                          child: item.planned
                              ? scheduled(item, monthly: false)
                              : owner.voucher(item, page: 1),
                        );
                      },
                    ),
                  ],
                );
              },
            ),
            ListenableBuilder(
              listenable: monthChange,
              builder: (_, _) => monthQueue(),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 112 + MediaQuery.paddingOf(context).bottom,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// The fixed controls use _PaperShadows. Unlike a fixed control, the day
// halo varies continuously. Use at most three masks for the entire month,
// regardless of the number of animation ticks or taps.
class _DayShadows {
  final _masks = <double, ui.Image>{};
  double? _side;

  void focus(Canvas c, Rect bounds, double side, double k, double opacity) {
    if (_side != side) {
      dispose();
      _side = side;
    }
    void apply(double p, double alpha) {
      if (alpha <= 0) return;
      final width = side + 6 * p;
      final sigma = 4.5 + 3.5 * p;
      final pad = (3.25 * sigma).ceilToDouble();
      final frame = Size.square(width + 2 * pad);
      final image = _masks.putIfAbsent(
        p,
        () => _materialTexture(frame, 1, (canvas) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(pad, pad, width, width),
              Radius.circular(10.5 + 2.5 * p),
            ),
            Paint()..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma),
          );
        }),
      );
      c.drawImageRect(
        image,
        Offset.zero & frame,
        bounds.inflate(pad * bounds.width / width),
        Paint()
          ..color = Colors.white.withValues(alpha: alpha)
          ..filterQuality = FilterQuality.low,
      );
    }

    // Interpolate the original focus curve. The outer diameter and the
    // centre alpha vary continuously. Compensate for source-over when both
    // masks contribute to the same contact area.
    final from = (2 * k).floor() / 2;
    final t = (k - from) * 2;
    final first = opacity * (1 - t);
    apply(from, first);
    if (t > 0) apply(from + .5, opacity * t / (1 - first));
  }

  void dispose() {
    for (final mask in _masks.values) {
      mask.dispose();
    }
    _masks.clear();
  }
}

class _CalendarControl extends StatelessWidget {
  const _CalendarControl(
    this.label,
    this.tap, {
    this.icon,
    this.wide = false,
    super.key,
  });
  final String label;
  final VoidCallback? tap;
  final IconData? icon;
  final bool wide;
  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    button: true,
    enabled: tap != null,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: tap,
      child: Opacity(
        opacity: tap == null ? .34 : 1,
        child: CustomPaint(
          painter: const _PaperShadows(
            27,
            BoxShadow(
              color: Color(0x21000000),
              blurRadius: 17,
              offset: Offset(0, 6),
            ),
            null,
          ),
          child: Container(
            width: wide ? 56 : 48,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(27),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                stops: [0, .23, .65, 1],
                colors: [
                  Color(0x83ffffff),
                  Color(0x45e6ebf6),
                  Color(0x34e5e8ee),
                  Color(0x62edeef3),
                ],
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: .49),
                width: .85,
              ),
            ),
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(27),
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x7bffffff),
                  Colors.transparent,
                  Colors.transparent,
                  Color(0x41ffffff),
                ],
                stops: [0, .106, .8, 1],
              ),
            ),
            child: ExcludeSemantics(
              child: icon != null
                  ? Icon(
                      icon,
                      size: icon == Icons.add_rounded ? 26 : 23,
                      color: Colors.white,
                    )
                  : fitText(
                      label,
                      type(16, weight: FontWeight.w800, color: Colors.white),
                    ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _LedgerSummary extends StatelessWidget {
  const _LedgerSummary(
    this.owner,
    this.period, {
    this.trailing,
    this.onTap,
    this.annual = false,
    this.count,
  });
  final _OverviewState owner;
  final DaySpan period;
  final Widget? trailing;
  final ValueChanged<Flow>? onTap;
  final bool annual;
  final int? count;
  @override
  Widget build(BuildContext context) {
    final book = owner.book, index = owner.stats.forBook(book);
    final count = this.count ?? index.rows(period).length;
    final prices = index.coverage(period);
    final paid = index.sum(period, 0), earned = index.sum(period, 1);
    final year = dateAt(period.start).year;
    final prefix = annual
        ? '全年 '
        : year == today.year
        ? ''
        : '$year年 · ';
    const soft = Color(0xccffffff);
    Widget target(Flow flow, Widget child) {
      final callback = onTap;
      if (callback == null) return child;
      final expense = flow == Flow.expense;
      return Semantics(
        button: true,
        label: expense ? '查看本月支出报告' : '查看本月收入报告',
        child: GestureDetector(
          key: Key(
            expense ? 'calendar-month-expense' : 'calendar-month-income',
          ),
          behavior: HitTestBehavior.opaque,
          onTap: () => callback(flow),
          child: child,
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 22),
      child: Column(
        children: [
          SizedBox(
            height: 28,
            child: Row(
              children: [
                Expanded(
                  flex: 6,
                  child: fitText(
                    '$prefix$count 笔  ·  支出${owner.hidden || prices.exact ? '' : '  ·  ${prices.shortNote}'}',
                    type(14, weight: FontWeight.w400, color: soft),
                    alignment: Alignment.centerLeft,
                  ),
                ),
                if (trailing != null) Flexible(flex: 5, child: trailing!),
              ],
            ),
          ),
          SizedBox(
            height: 42,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 59,
                  child: target(
                    Flow.expense,
                    Amount(
                      paid,
                      size: 39,
                      unit: book.base,
                      hidden: owner.hidden,
                      color: Colors.white,
                      align: Alignment.centerLeft,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 41,
                  child: target(
                    Flow.income,
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5.5),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.bottomRight,
                        child: Text.rich(
                          TextSpan(
                            text: '收入  ',
                            style: type(
                              13.8,
                              color: soft,
                              weight: FontWeight.w400,
                            ),
                            children: [
                              TextSpan(
                                text: owner.hidden
                                    ? '••••'
                                    : cash(earned, book.base),
                                style: type(
                                  14.2,
                                  color: Colors.white,
                                  weight: strong,
                                ),
                              ),
                            ],
                          ),
                          maxLines: 1,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// A whole month fits in at most 31 small buckets. Visit each matching
// posting once and expand each recurring plan once for the month. Calling
// book.on() for each cell would scan all plans up to 31 times per page.
class _MonthLedger {
  _MonthLedger(LedgerBook book, this.date)
    : base = dayOffset(date),
      days = List.generate(
        DateTime(date.year, date.month + 1, 0).day,
        (_) => _DateBucket(),
        growable: false,
      ) {
    final end = base + days.length - 1;
    final source = book.all;
    int low = 0, high = source.length;
    while (low < high) {
      final mid = (low + high) >>> 1;
      if (source[mid].day > end) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    final expenses = <int, FenTotal>{}, income = <int, FenTotal>{};
    for (var i = low; i < source.length; i++) {
      final entry = source[i];
      if (entry.day < base) break;
      if (entry.planned) continue;
      final bucket = days[entry.day - base];
      bucket.posted = true;
      if (entry.transfer) bucket.transfer = true;
      if (entry.isRefund) bucket.hasRefund = true;
      if (!entry.counts) continue;
      count++;
      final totals = entry.income ? income : expenses;
      (totals[entry.day - base] ??= FenTotal()).add(entry, reporting: book);
    }
    for (final bill in expenses.entries) {
      final paid = days[bill.key].paid = bill.value.value;
      peak = math.max(peak, paid.abs());
    }
    for (final receipt in income.entries) {
      days[receipt.key].earned = receipt.value.value;
    }
    for (final plan in book.plans.values) {
      if (plan.paused || plan.day > end) continue;
      for (final e in book.occurrences(plan, base, end)) {
        final bucket = days[e.day - base];
        pendingCount++;
        intents.add(e.intent);
        bucket.pending[e.intent] = (bucket.pending[e.intent] ?? 0) + 1;
        // The stamp stack shows at most two logos in voucher order.
        if (bucket.first == null || compareEntries(e, bucket.first!) < 0) {
          bucket.second = bucket.first;
          bucket.first = e;
        } else if (bucket.second == null ||
            compareEntries(e, bucket.second!) < 0) {
          bucket.second = e;
        }
      }
    }
  }

  final DateTime date;
  final int base;
  final List<_DateBucket> days;
  final intents = <Flow>{};
  int peak = 0, count = 0, pendingCount = 0;

  List<Object> agenda(LedgerBook book) {
    final lines = <Object>[];
    final bills = book.upcoming(base, base + days.length - 1);
    for (final intent in const [Flow.expense, Flow.income, Flow.transfer]) {
      if (!intents.contains(intent)) continue;
      final rows = bills.where((e) => e.intent == intent).toList();
      lines.add((
        intent: intent,
        total: book.costOf(rows, target: book.base),
        unpriced: rows.any((e) => book.rate(e.unit) == null && !e.hasQuote),
      ));
      lines.addAll(rows);
    }
    return lines;
  }
}

typedef _CalendarBillGroup = ({Flow intent, int total, bool unpriced});

class _DateBucket {
  final pending = <Flow, int>{};
  int paid = 0, earned = 0;
  bool hasRefund = false;
  bool get showExpense => paid != 0 || hasRefund;
  String get expenseLabel => hasRefund ? '净支出' : '支出';
  double intensity(num peak) =>
      peak <= 0 ? 0 : math.sqrt(paid.abs() / peak).clamp(0.0, 1.0);
  List<Account> terms = const [];
  bool get pendingDay => pending.isNotEmpty || terms.isNotEmpty;
  bool posted = false, transfer = false;
  Entry? first, second;
}

class _CalendarTiles extends StatefulWidget {
  const _CalendarTiles({
    required this.pages,
    required this.month,
    required this.shadows,
    required this.owner,
    required this.step,
    required this.selected,
    required this.weekStart,
    required this.select,
    required this.details,
  });
  final _MonthPager pages;
  final _MonthLedger month;
  final _DayShadows shadows;
  final _OverviewState owner;
  final double step;
  final int selected, weekStart;
  final ValueChanged<int> select, details;
  @override
  State<_CalendarTiles> createState() => _CalendarTilesState();
}

class _CalendarTilesState extends State<_CalendarTiles>
    with SingleTickerProviderStateMixin {
  // One selection animation per visible month. The two changing cells repaint
  // independently. A day tap leaves the other cells and their text laid out.
  late final pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 265),
    value: 1,
  );
  List<Widget> cells = const [];
  Object? configuration;
  int? selected, previous;
  int columns = 0;

  int get visible =>
      widget.pages.visibleColumns(_monthNumber(widget.month.date));

  void expose() {
    if (columns == 0x7f || (visible & ~columns) == 0) return;
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    widget.pages.column.addListener(expose);
  }

  @override
  void didUpdateWidget(_CalendarTiles old) {
    super.didUpdateWidget(old);
    if (old.pages != widget.pages) {
      old.pages.column.removeListener(expose);
      widget.pages.column.addListener(expose);
    }
  }

  @override
  void dispose() {
    widget.pages.column.removeListener(expose);
    pulse.dispose();
    super.dispose();
  }

  String compact(int n) {
    if (n < 0) return '−${compact(-n)}';
    if (n == 0) return '0';
    final book = widget.owner.book;
    final v = n / math.pow(10, places(book.base));
    if (v >= 10000) return '${(v / 10000).toStringAsFixed(1)}万';
    if (v >= 1000) return '${(v / 1000).toStringAsFixed(1)}k';
    return v < 1 ? '<1' : v.round().toString();
  }

  Widget cell(int i, bool dark) {
    final month = widget.month;
    final data = month.days[i];
    final d = month.base + i;
    final today = d == 0, current = d == selected;
    final owner = widget.owner;
    final has = data.showExpense || data.earned > 0;
    final hasPlan = data.first != null;
    final stamp = !data.posted && hasPlan;
    final showIndicator = data.posted && (!has || hasPlan);
    final hidden = owner.hidden;
    final received = data.earned > 0 && !data.showExpense;
    final intensity = hidden ? 0.0 : data.intensity(month.peak);
    final ink = today
        ? _calendarRed
        : dark
        ? const Color(0xfff4f3f8)
        : const Color(0xff333338);
    final tint = dark ? Colors.white70 : const Color(0xff65656a);
    final label = [
      '${month.date.year}年${month.date.month}月${i + 1}日',
      if (!hidden) ...[
        if (data.showExpense)
          '${data.expenseLabel} ${cash(data.paid, owner.book.base)}',
        if (data.earned > 0) '收入 ${cash(data.earned, owner.book.base)}',
      ] else if (has)
        '金额已隐藏',
      if (data.posted && !has) '有流水',
      if (data.transfer) '有转账',
      for (final row in data.pending.entries)
        '${row.value} 笔${switch (row.key) {
          Flow.income => '待收账单',
          Flow.transfer => '待转账',
          _ => '周期账单',
        }}',
      if (!hasPlan && !data.posted) '没有记账',
    ].join('，');
    final side = (widget.step - 12).clamp(31.0, 41.0);
    final value = !has
        ? ''
        : hidden
        ? '•••'
        : received
        ? '+${compact(data.earned)}'
        : compact(data.paid);
    final active = current || d == previous;
    final child = stamp
        ? _PlanStamp(owner.book, [data.first!, ?data.second], side)
        : SizedBox(
            width: side - 3,
            height: has ? 30.2 : 22,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: has ? '${i + 1}\n' : '${i + 1}',
                      style: type(
                        has ? 14.8 : 16.5,
                        color: has ? ink : ink.withValues(alpha: .84),
                        weight: today
                            ? FontWeight.w800
                            : has
                            ? strong
                            : FontWeight.w500,
                        spacing: -.22,
                        height: has ? 1.15 : 1.05,
                      ),
                    ),
                    if (has)
                      TextSpan(
                        text: value,
                        style: type(
                          11.25,
                          color: received && !hidden
                              ? (dark
                                    ? const Color(0xff87e9ca)
                                    : const Color(0xff027059))
                              : tint,
                          weight: semibold,
                          spacing: -.2,
                          height: 1.15,
                        ),
                      ),
                  ],
                ),
                maxLines: 2,
                textAlign: TextAlign.center,
              ),
            ),
          );
    void tap() => widget.select(d);
    void longPress() => widget.details(d);
    return Semantics(
      button: true,
      selected: current,
      label: label,
      onTap: tap,
      onLongPress: longPress,
      excludeSemantics: true,
      hint: current ? '查看当天流水' : '选择日期，长按查看当天流水',
      child: GestureDetector(
        key: ValueKey('date-$d'),
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: tap,
        onLongPress: longPress,
        child: CustomPaint(
          painter: _DateSurface(
            shadows: widget.shadows,
            side: side,
            dark: dark,
            filled: has,
            shadow: stamp || intensity > .41,
            selected: current,
            motion: active ? pulse : null,
            intensity: intensity,
            marker: showIndicator ? (hasPlan ? _calendarIndigo : tint) : null,
          ),
          child: Center(
            child: active && !owner.reduce
                ? SlideTransition(
                    position:
                        Tween<Offset>(
                              begin: current
                                  ? Offset.zero
                                  : const Offset(0, -.035),
                              end: current
                                  ? const Offset(0, -.035)
                                  : Offset.zero,
                            )
                            .chain(CurveTween(curve: Curves.easeOutBack))
                            .animate(pulse),
                    child: child,
                  )
                : child,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = context.dark, month = widget.month;
    final skip = (month.date.weekday - widget.weekStart) % 7;
    final rows = (skip + month.days.length + 6) ~/ 7;
    final settings = (
      month,
      skip,
      widget.step,
      dark,
      widget.owner.hidden,
      widget.owner.reduce,
      widget.owner.book.base,
    );
    int bit(int i) => 1 << ((i + skip) % 7);
    if (configuration != settings) {
      configuration = settings;
      columns = visible;
      selected = widget.selected;
      previous = null;
      pulse.value = 1;
      cells = List.generate(
        month.days.length,
        (i) =>
            (columns & bit(i)) != 0 ? cell(i, dark) : const SizedBox.shrink(),
        growable: false,
      );
    } else if (columns != 0x7f) {
      // Never replace a live cell just because the user reverses a drag.
      // PageView removes the whole page once it leaves the viewport.
      final entering = visible & ~columns;
      if (entering != 0) {
        columns |= entering;
        cells = List.of(cells, growable: false);
        for (int i = 0; i < cells.length; i++) {
          if ((entering & bit(i)) != 0) cells[i] = cell(i, dark);
        }
      }
    }
    if (selected != widget.selected) {
      final older = previous;
      previous = selected;
      selected = widget.selected;
      bool here(int d) => d >= month.base && d < month.base + month.days.length;
      if (here(previous!) || here(selected!)) {
        if (widget.owner.reduce) {
          pulse.value = 1;
        } else {
          pulse.forward(from: 0);
        }
      }
      cells = List.of(cells, growable: false);
      for (final day in {?older, previous!, selected!}) {
        if (!here(day)) continue;
        final i = day - month.base;
        if ((columns & bit(i)) != 0) cells[i] = cell(i, dark);
      }
    }
    return CalendarRippleGrid(
      step: widget.step,
      rows: rows,
      start: skip,
      children: cells,
    );
  }
}

class _DateSurface extends CustomPainter {
  _DateSurface({
    required this.shadows,
    required this.side,
    required this.dark,
    required this.filled,
    required this.shadow,
    required this.selected,
    required this.motion,
    required this.intensity,
    required this.marker,
  }) : super(repaint: motion);
  final double side, intensity;
  final _DayShadows shadows;
  final bool dark, filled, shadow, selected;
  final Animation<double>? motion;
  final Color? marker;

  @override
  void paint(Canvas canvas, Size size) {
    final t = motion?.value ?? 1;
    final p = Curves.easeOutQuart.transform((t * 265 / 175).clamp(0.0, 1.0));
    final k = selected ? p : 1 - p;
    final center = size.center(Offset.zero);
    final rect = Rect.fromCenter(
      center: center,
      width: side + k * 6,
      height: side + k * 6,
    );
    final plate = RRect.fromRectAndRadius(
      rect,
      Radius.circular(10.5 + k * 2.5),
    );
    final paint = Paint();
    final paper = dark
        ? mix(const Color(0xff3c404d), const Color(0xff636d80), intensity)
        : Colors.white;
    if (shadow || k > 0) {
      // Only focus needs the larger, changing halo.
      final shade = plate.shift(const Offset(0, 3));
      final density = (dark ? .20 : .12) * (shadow ? 1 : k);
      if (k > 0) {
        shadows.focus(canvas, shade.outerRect, side, k, density);
      } else {
        for (final (spread, a) in const [
          (4.5, .12),
          (2.3, .20),
          (.0, .29),
          (-2.3, .34),
        ]) {
          canvas.drawRRect(
            shade.inflate(spread),
            paint..color = Colors.black.withValues(alpha: a * density),
          );
        }
      }
    }
    final alpha = filled ? .53 + intensity * .47 : .34;
    canvas.drawRRect(
      plate,
      paint..color = paper.withValues(alpha: alpha + (.83 - alpha) * k),
    );
    if (k > 0) {
      paint
        ..color = Colors.white.withValues(alpha: k * (dark ? .54 : 1.0))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.3 * k;
      canvas.drawRRect(plate.deflate(1.15 * k), paint);
      paint.style = PaintingStyle.fill;
    }
    if (marker != null) {
      final at = Offset(size.width - 5.25, 6.25);
      canvas.drawCircle(at, 3.25, paint..color = paper);
      canvas.drawCircle(at, 2.15, paint..color = marker!);
    }
    if (selected) {
      final dash = Rect.fromCenter(
        center: Offset(center.dx, size.height + 2),
        width: 24,
        height: 4,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(dash, const Radius.circular(2)),
        paint..color = _calendarRed,
      );
    }
  }

  @override
  bool shouldRepaint(_DateSurface old) =>
      shadows != old.shadows ||
      selected != old.selected ||
      motion != old.motion ||
      marker != old.marker ||
      intensity != old.intensity ||
      dark != old.dark ||
      filled != old.filled ||
      shadow != old.shadow ||
      side != old.side;
}

class _PlanStamp extends StatelessWidget {
  const _PlanStamp(this.book, this.items, this.size);
  final LedgerBook book;
  final Entries items;
  final double size;
  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    clipBehavior: Clip.none,
    children: [
      if (items.length > 1)
        Transform.translate(
          offset: const Offset(-3, -1),
          child: Transform.rotate(
            angle: -.14,
            child: _EntryIcon(
              book,
              items.last,
              size: size * .96,
              stacked: true,
              behind: true,
            ),
          ),
        ),
      Transform.rotate(
        angle: items.length > 1 ? .06 : 0,
        child: _EntryIcon(
          book,
          items.first,
          size: size,
          stacked: items.length > 1,
        ),
      ),
    ],
  );
}

class _CalendarWash extends StatelessWidget {
  const _CalendarWash();
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          context.dark ? const Color(0xff182334) : const Color(0xff454e62),
          context.sheet,
        ],
        stops: const [.15, .88],
      ),
    ),
  );
}

class _YearLedger extends StatefulWidget {
  const _YearLedger(this.owner, this.focus);
  final _OverviewState owner;
  final DateTime focus;
  @override
  State<_YearLedger> createState() => _YearLedgerState();
}

class _YearLedgerState extends State<_YearLedger> {
  _OverviewState get owner => widget.owner;
  late int year = widget.focus.year;
  int lastYear = 0;
  double drag = 0;
  void turn(int direction) {
    final next = (year + direction).clamp(1900, 2199);
    if (next == year) return;
    owner.tick();
    setState(() {
      lastYear = year;
      year = next;
    });
  }

  void selectMonth(int m) {
    final target = DateTime(year, m);
    final index = _monthNumber(target);
    final day = index == _monthNumber(today)
        ? 0
        : index == _monthNumber(widget.focus)
        ? dayOffset(widget.focus)
        : dayOffset(target);
    Navigator.of(context).pop(day);
  }

  Widget monthCard(int m, int paid, int top, List<int> days, int peak) {
    final date = DateTime(year, m);
    final focused = year == widget.focus.year && m == widget.focus.month;
    final hidden = owner.hidden;
    final hue = context.dark ? const Color(0xff9798ff) : _calendarIndigo;
    final label = hidden
        ? '••••'
        : paid == 0
        ? '—'
        : cash(paid, owner.book.base);
    return Expanded(
      child: GestureDetector(
        key: ValueKey('month-$m'),
        onTap: () => selectMonth(m),
        behavior: HitTestBehavior.opaque,
        child: CustomPaint(
          painter: _PaperShadows(
            20,
            BoxShadow(
              color: Colors.black.withValues(alpha: context.dark ? .20 : .055),
              offset: const Offset(0, 7),
              blurRadius: 15,
            ),
            null,
          ),
          child: Container(
            height: 139,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
              color: context.surface.withValues(
                alpha: context.dark ? .96 : .91,
              ),
              borderRadius: BorderRadius.circular(20),
            ),
            foregroundDecoration: focused
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: _calendarRed, width: 1.75),
                  )
                : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 20,
                  child: fitText(
                    '$m月',
                    type(15.8, weight: FontWeight.w800),
                    alignment: Alignment.centerLeft,
                  ),
                ),
                const SizedBox(height: 6),
                RepaintBoundary(
                  child: SizedBox(
                    height: 65,
                    child: CustomPaint(
                      painter: _YearDays(
                        days,
                        peak,
                        (date.weekday - owner.book.weekStart) % 7,
                        hidden,
                        context.dark,
                        hue,
                      ),
                    ),
                  ),
                ),
                const Spacer(),
                SizedBox(
                  height: 18,
                  child: fitText(
                    label,
                    type(12.6, weight: semibold, spacing: -.29),
                    alignment: Alignment.centerLeft,
                  ),
                ),
                const SizedBox(height: 3),
                ExcludeSemantics(
                  // Bar length is relative to the year's peak, not a
                  // second amount or the percentage of a monthly budget.
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: hidden || top == 0 ? 0 : unit(paid / top),
                      color: hue,
                      backgroundColor: context.text.withValues(alpha: .075),
                      minHeight: 3,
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

  Widget months() {
    final values = <int>[], days = <List<int>>[];
    int peak = 0, top = 0;
    final stats = owner.stats.forBook(owner.book);
    for (int m = 1; m <= 12; m++) {
      final span = Period.month.at(dayOffset(DateTime(year, m)));
      final paid = stats.sum(span, 0);
      final list = List.generate(
        span.length,
        (i) => stats.total(span.start + i, span.start + i, 0),
      );
      top = math.max(paid, top);
      peak = math.max(peak, list.reduce(math.max));
      values.add(paid);
      days.add(list);
    }
    return Column(
      key: ValueKey('calendar-year-$year'),
      children: [
        for (int r = 0; r < 4; r++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                for (int i = 3 * r; i < 3 * r + 3; i++) ...[
                  if (i > 3 * r) const SizedBox(width: 10),
                  monthCard(i + 1, values[i], top, days[i], peak),
                ],
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context);
    final period = Period.year.at(dayOffset(DateTime(year)));
    final motion = owner.reduce ? 0 : 310;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: context.sheet,
        body: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart: (_) => drag = 0,
          onHorizontalDragUpdate: (d) => drag += d.delta.dx,
          onHorizontalDragEnd: (d) {
            if (drag.abs() > 55 || (d.primaryVelocity ?? 0).abs() > 550) {
              turn(drag > 0 ? -1 : 1);
            }
          },
          child: SingleChildScrollView(
            child: Stack(
              children: [
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: safe.top + 510,
                  child: _CalendarWash(),
                ),
                Padding(
                  padding: EdgeInsets.only(
                    top: safe.top + 8,
                    bottom: safe.bottom + 12,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        child: Row(
                          children: [
                            _CalendarControl(
                              '返回月历',
                              () => Navigator.pop(context),
                              icon: Icons.arrow_back_rounded,
                              key: const Key('year-back'),
                            ),
                            const Spacer(),
                            _CalendarControl(
                              '上一年',
                              year > 1900 ? () => turn(-1) : null,
                              icon: Icons.chevron_left_rounded,
                              key: const Key('year-previous'),
                            ),
                            const SizedBox(width: 12),
                            _CalendarControl(
                              '下一年',
                              year < 2199 ? () => turn(1) : null,
                              icon: Icons.chevron_right_rounded,
                              key: const Key('year-next'),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(22, 17, 22, 11),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => turn(today.year - year),
                          child: SizedBox(
                            height: 48,
                            child: fitText(
                              '$year年',
                              type(
                                36.5,
                                color: Colors.white,
                                weight: FontWeight.w900,
                                spacing: -.6,
                              ),
                              alignment: Alignment.centerLeft,
                            ),
                          ),
                        ),
                      ),
                      _LedgerSummary(owner, period, annual: true),
                      const SizedBox(height: 39),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: AnimatedSwitcher(
                          duration: Duration(milliseconds: motion),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          transitionBuilder: (child, progress) =>
                              FadeTransition(
                                opacity: progress,
                                child: SlideTransition(
                                  position: Tween<Offset>(
                                    begin: Offset(
                                      lastYear < year ? .08 : -.08,
                                      0,
                                    ),
                                    end: Offset.zero,
                                  ).animate(progress),
                                  child: child,
                                ),
                              ),
                          child: months(),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _YearDays extends CustomPainter {
  _YearDays(
    this.values,
    this.peak,
    this.skip,
    this.hidden,
    this.dark,
    this.tint,
  );
  final List<int> values;
  final int skip, peak;
  final bool hidden, dark;
  final Color tint;
  @override
  void paint(Canvas c, Size s) {
    final base = dark ? const Color(0xff444449) : const Color(0xffdadadd);
    final p = Paint();
    final dx = s.width / 7;
    for (int i = 0; i < values.length; i++) {
      final pos = i + skip;
      final intensity = peak == 0 || hidden || values[i] == 0
          ? 0.0
          : .24 + .76 * math.pow(values[i] / peak, .51);
      p.color = mix(base, tint, intensity);
      c.drawCircle(
        Offset((pos % 7 + .5) * dx, (pos ~/ 7 + .53) * s.height / 6),
        math.min(2.55, dx * .24),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_YearDays old) =>
      old.values != values ||
      old.peak != peak ||
      old.skip != skip ||
      old.hidden != hidden ||
      old.dark != dark ||
      old.tint != tint;
}
