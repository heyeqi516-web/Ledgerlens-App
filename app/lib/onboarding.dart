part of 'main.dart';

extension _GuidedDemo on _OverviewState {
  Future<void> startTour() async {
    if (_tourOpen || !mounted) return;
    _tourOpen = true;
    _dismissTourOffer();
    try {
      await surface<void>(
        (_) => _PracticePage(reduced: reduce, haptics: haptics),
        routeName: 'practice',
      );
    } finally {
      _tourOpen = false;
    }
  }
}

enum _Lesson {
  ticket(0, 'deck'),
  ruler(0, 'ruler'),
  voice(0),
  calendar(1, 'calendar-atlas'),
  graph(3, 'report-trace'),
  wallet(4),
  assistant(0);

  const _Lesson(this.tab, [this.anchor]);
  final int tab;
  final String? anchor;

  // Show where to start. Recording or saving an account belongs outside
  // the tour, even if the user taps the highlighted button.
  bool get hintOnly => this == voice || this == wallet;

  bool matches(Widget w) => switch (this) {
    _Lesson.voice => w is _AddButton,
    _Lesson.wallet => w is ActionIcon && w.label == '添加账户',
    _Lesson.assistant => w is ActionIcon && w.label == '问助手',
    _ => w.key == Key(anchor!),
  };
}

// The real pages are mounted over an isolated in-memory book. Forward only
// the gesture being taught. A long press must never reach the microphone,
// and the assistant button must never open a configured provider.
class _PracticePage extends StatefulWidget {
  const _PracticePage({required this.reduced, required this.haptics});
  final bool reduced, haptics;
  @override
  State<_PracticePage> createState() => _PracticePageState();
}

class _PracticePageState extends State<_PracticePage> {
  final home = GlobalKey<_OverviewState>();
  late final book = LedgerBook.showcase(extended: true);

  late final page = ExcludeFocus(
    child: ExcludeSemantics(
      child: IgnorePointer(
        child: Overview(
          key: home,
          classic: true,
          mode: ThemeMode.system,
          restart: () {},
          changeMode: (_) {},
          memoryBook: book,
          memoryPrefs: {'haptics': widget.haptics, 'reduced': widget.reduced},
          transport: (_, _, _) async => throw StateError('Offline practice'),
        ),
      ),
    ),
  );
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  void close() {
    if (ModalRoute.isCurrentOf(context) == true) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    onPopInvokedWithResult: (popped, _) {
      if (!popped) close();
    },
    child: Stack(
      fit: StackFit.expand,
      children: [
        page,
        if (home.currentState case final host?)
          _PracticeTour(owner: host, close: close),
      ],
    ),
  );
}

// First launch uses this overlay directly above the visible demo. The same
// controls run in the detached demo when launched from personal settings.
class _PracticeTour extends StatefulWidget {
  const _PracticeTour({required this.owner, required this.close});
  final _OverviewState owner;
  final VoidCallback close;

  @override
  State<_PracticeTour> createState() => _PracticeTourState();
}

class _PracticeTourState extends State<_PracticeTour> {
  _OverviewState get owner => widget.owner;
  LedgerBook get book => owner.book;
  _Lesson lesson = _Lesson.ticket;
  Rect? target, levelRect;
  Element? levels;
  bool ready = false;
  Element? anchor;
  Animation<Offset> arrival = const AlwaysStoppedAnimation(Offset.zero);
  final lensFrame = ValueNotifier<int>(0);
  _StudioLensState? lens;
  bool lensQueued = false;

  // Zoom controllers also notify during the calendar's LayoutBuilder.
  // Coalesce their ticks outside layout, before the next build.
  void syncLens() {
    if (lensQueued) return;
    lensQueued = true;
    scheduleMicrotask(() {
      lensQueued = false;
      if (mounted && lens != null) lensFrame.value++;
    });
  }

  void followLens(Element? e) {
    final state = e is StatefulElement ? e.state : null;
    if (identical(state, lens)) return;
    lens?.motion.removeListener(syncLens);
    lens = state is _StudioLensState ? state : null;
    lens?.motion.addListener(syncLens);
  }

  final tried = <_Lesson>{};
  bool get still => owner.reduced || MediaQuery.disableAnimationsOf(context);
  bool get en => context.english;
  bool summaryOnly = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.of(context);
    measure();
  }

  @override
  void dispose() {
    followLens(null);
    lensFrame.dispose();
    super.dispose();
  }

  // Resolve once after switching pages or changing the display metrics.
  // Never walk the element tree in a gesture update or animation tick.
  void measure() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !owner.mounted) return;
      Element? match, segments, summary;
      void visit(Element e) {
        final w = e.widget;
        if (match != null ||
            w is _PracticeTour ||
            w is Offstage && w.offstage) {
          return;
        }
        if (lesson == _Lesson.calendar &&
            w.key == const Key('calendar-levels')) {
          segments = e;
          return;
        }
        if (lesson == _Lesson.graph && w.key == const Key('classic-total')) {
          summary = e;
        }
        if (lesson.matches(w)) {
          match = e;
          return;
        }
        e.visitChildren(visit);
      }

      owner.context.visitChildElements(visit);
      // Hidden amounts, missing rates or an empty demo suppress the chart.
      // In that case explain the summary without asking for a gesture.
      final fallback = lesson == _Lesson.graph && match == null;
      match ??= summary;
      // Tab contents and the coach both fill the same stack. Resolve the
      // anchor in the resting tab's coordinates, and let its own animation
      // move the hit surface. The dock is outside the sliding page.
      final motion =
          match?.findAncestorStateOfType<_ClassicPagesState>()?.arrival ??
          const AlwaysStoppedAnimation<Offset>(Offset.zero);
      final node = match?.findRenderObject();
      final parent = context.findRenderObject();
      Rect? next, controls;
      if (node is RenderBox &&
          node.attached &&
          node.hasSize &&
          parent is RenderBox) {
        final offset = parent.globalToLocal(node.localToGlobal(Offset.zero));
        var raw = offset & node.size;
        if (lesson == _Lesson.ticket) {
          // The deck hit area extends above the paper under the date.
          // Highlight the visible sheet while retaining room for its fan.
          void sheet(Element e) {
            if (e.widget is! _RollingTicket) {
              e.visitChildren(sheet);
              return;
            }
            final face = e.findRenderObject();
            if (face is RenderBox && face.hasSize) {
              final top = parent
                  .globalToLocal(face.localToGlobal(Offset.zero))
                  .dy;
              raw = Rect.fromLTRB(raw.left, top, raw.right, raw.bottom);
            }
          }

          match?.visitChildren(sheet);
        }
        final displacement = motion.value.scale(
          parent.size.width,
          parent.size.height,
        );
        next = raw.shift(-displacement);
        final bar = segments?.findRenderObject();
        if (bar is RenderBox && bar.attached && bar.hasSize) {
          controls =
              (parent.globalToLocal(bar.localToGlobal(Offset.zero)) -
                  displacement) &
              bar.size;
        }
      }
      if (!ready ||
          summaryOnly != fallback ||
          next != target ||
          anchor != match ||
          motion != arrival ||
          controls != levelRect ||
          segments != levels) {
        setState(() {
          ready = true;
          summaryOnly = fallback;
          arrival = motion;
          target = next;
          anchor = match;
          followLens(match);
          levelRect = controls;
          levels = segments;
        });
        if (match case final e? when _moving(e)) {
          resizeAfterMotion();
        }
      }
    });
  }

  bool _moving(Element e) {
    final lens = e is StatefulElement ? e.state : null;
    if (lens is _StudioLensState) {
      return lens.phase.isAnimating ||
          lens.shift.isAnimating ||
          lens.travel.isAnimating;
    }
    return false;
  }

  // Read geometry only after the actual zoom settles. An
  // interrupted tab change invalidates this callback immediately.
  void resizeAfterMotion() {
    final e = anchor;
    if (e == null) return;
    void settled(Duration _) {
      if (!mounted || anchor != e) return;
      if (e.mounted && _moving(e)) {
        WidgetsBinding.instance.addPostFrameCallback(settled);
        return;
      }
      measure();
      WidgetsBinding.instance.scheduleFrame();
    }

    WidgetsBinding.instance.addPostFrameCallback(settled);
  }

  void close() => widget.close();

  void step(int direction) {
    final i = lesson.index + direction;
    if (i >= _Lesson.values.length) return close();
    if (i < 0 || !owner.mounted) return;
    final next = _Lesson.values[i];
    if (next == _Lesson.graph && book.demo) {
      // On the first day of a cycle there is only one point. Use the
      // reference journal, without changing the clock shared by both books.
      final span = today.isBefore(sampleDay)
          ? book.statement(0, shift: -1)
          : book.statement(dayOffset(sampleDay));
      owner._tourReport ??= _ReportSelection()
        ..reset(span.start, span.end, Flow.expense, preset: Period.month);
    }
    if (owner.tab != next.tab) owner.navigate(next.tab);
    if (next == _Lesson.voice || next == _Lesson.assistant) owner.settle(0);
    setState(() {
      followLens(null);
      anchor = levels = null;
      levelRect = null;
      lesson = next;
      summaryOnly = next == _Lesson.graph && owner.hidden;
    });
    measure();
  }

  void completeGesture() {
    if (mounted && (!tried.contains(lesson) || lesson == _Lesson.calendar)) {
      setState(() => tried.add(lesson));
    }
  }

  Future<void> ask() async {
    if (!owner.mounted ||
        !book.demo ||
        ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    owner.tick();
    final demo = book;
    await owner.surface<void>(
      (_) => _Assistant.practice(owner, demo),
      routeName: 'practice-chat',
    );
    if (mounted && lesson == _Lesson.assistant) completeGesture();
  }

  Widget action() {
    final e = anchor;
    if (e == null || !e.mounted) return const SizedBox.shrink();
    final w = e.widget;
    if (lesson.hintOnly || summaryOnly) return const AbsorbPointer();
    if (w is GestureDetector) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: w.dragStartBehavior,
        onTapUp: (event) {
          if (lesson == _Lesson.ticket) {
            owner.settle(owner.stepTicket(-1), byTicket: true, tactile: true);
          } else {
            w.onTapUp?.call(event);
          }
          completeGesture();
        },
        onHorizontalDragStart: w.onHorizontalDragStart,
        onHorizontalDragUpdate: w.onHorizontalDragUpdate,
        onHorizontalDragEnd: (event) {
          w.onHorizontalDragEnd?.call(event);
          completeGesture();
        },
        onHorizontalDragCancel: w.onHorizontalDragCancel,
        onLongPressStart: lesson == _Lesson.graph ? w.onLongPressStart : null,
        onLongPressMoveUpdate: lesson == _Lesson.graph
            ? w.onLongPressMoveUpdate
            : null,
        onLongPressEnd: lesson == _Lesson.graph
            ? (_) => completeGesture()
            : null,
      );
    }
    if (w is _StudioLens && e is StatefulElement) {
      final state = e.state as _StudioLensState;
      return RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: <Type, GestureRecognizerFactory>{
          _DatePinch: GestureRecognizerFactoryWithHandlers<_DatePinch>(
            _DatePinch.new,
            (g) {
              g.gestureSettings = const DeviceGestureSettings(touchSlop: 4);
              g.dragStartBehavior = DragStartBehavior.down;
              g.onStart = (event) {
                if (!g.multi) state.slide(event);
              };
              g.onUpdate = (event) {
                if (!g.multi) state.pan(event);
              };
              g.onEnd = (event) {
                if (!g.multi) {
                  state.finishSlide(event.velocity.pixelsPerSecond.dx);
                  completeGesture();
                  resizeAfterMotion();
                }
              };
              g.onCancel = () => state.finishSlide(0, cancel: true);
              g.begin = state.startPinch;
              g.change = state.scale;
              g.finish = (cancel) {
                state.endPinch(cancel);
                if (!cancel) completeGesture();
                resizeAfterMotion();
              };
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (event) {
            if (!state.mounted || !e.mounted || lesson != _Lesson.calendar) {
              return;
            }
            final before = (owner.calendar.day, owner.calendar.level);
            state.tap(event.localPosition);
            if (before != (owner.calendar.day, owner.calendar.level)) {
              completeGesture();
              resizeAfterMotion();
            }
          },
        ),
      );
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: lesson == _Lesson.assistant ? ask : null,
    );
  }

  Widget levelPicker(Rect bar) {
    void pick(int i) {
      final e = levels;
      if (e == null || !e.mounted || lesson != _Lesson.calendar) return;
      final control = e.widget as _Segments;
      if (i == owner.calendar.level) return;
      control.pick(i);
      completeGesture();
      resizeAfterMotion();
    }

    final labels = en ? const ['Year', 'Month', 'Day'] : const ['年', '月', '日'];
    return GestureDetector(
      key: const Key('try-calendar-levels'),
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: (event) =>
          pick((event.localPosition.dx * 3 / bar.width).floor().clamp(0, 2)),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: Semantics(
                button: true,
                label: labels[i],
                selected: owner.calendar.level == i,
                child: GestureDetector(
                  key: Key('try-calendar-level-$i'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => pick(i),
                ),
              ),
            ),
        ],
      ),
    );
  }

  (String, String) get copy => switch (lesson) {
    _Lesson.ticket =>
      en
          ? ('One receipt a day', 'Swipe right to see the previous receipt.')
          : ('一天一张小票', '在票面向右滑，翻到上一张'),
    _Lesson.ruler =>
      en
          ? ('Jump back in time', 'Drag the dates to move several days.')
          : ('一次翻好几天', '拖动日期尺，看看前几天的开销'),
    _Lesson.voice =>
      en ? ('Tap to add, hold to speak', '') : ('轻点记一笔，长按说话', ''),
    _Lesson.calendar when owner.calendar.level == 0 =>
      en
          ? ('Pick a month', 'Tap a month or spread two fingers to zoom in.')
          : ('看一整年', '点月份或双指张开，回到月历'),
    _Lesson.calendar when owner.calendar.level == 2 =>
      en
          ? ('A day at a time', 'Tap a date or swipe. Tap Month to zoom out.')
          : ('查看当天收支', '点日期或左右滑动换天，点「月」回到月历'),
    _Lesson.calendar =>
      en
          ? (
              'Tap a date or pinch to zoom',
              'Small figures show net spending. A plus or green dot marks income, a ring marks reminders.',
            )
          : ('点日期，双指缩放', '小字是净支出，＋或绿点是收入，空圈是待办'),
    _Lesson.graph when summaryOnly =>
      en
          ? ('Spending at a glance', 'Switch between weeks, months and years.')
          : ('看支出汇总', '按周、月或年查看支出'),
    _Lesson.graph =>
      en
          ? ('Where did it change?', 'Slide along the graph to compare dates.')
          : ('这期花了多少', '沿曲线左右拖，比较两期累计支出'),
    _Lesson.wallet =>
      en
          ? ('Tap + at the top right to add an account', '')
          : ('点右上角「＋」添加账户', ''),
    _Lesson.assistant =>
      en
          ? (
              'Ask on device',
              'Tap the assistant and ask “How much did I spend today?”',
            )
          : ('问问本机助手', '点助手，试着问「今天花了多少？」'),
  };
  @override
  Widget build(BuildContext context) {
    if (!ready) return const AbsorbPointer();
    return ListenableBuilder(
      listenable: lensFrame,
      child: SingleChildScrollView(
        key: ValueKey(lesson),
        child: instructions(),
      ),
      builder: (_, bubble) => frame(lens, bubble!),
    );
  }

  Widget frame(_StudioLensState? lens, Widget bubble) {
    final viewport = MediaQuery.sizeOf(context);
    final safe = MediaQuery.paddingOf(context);
    var raw =
        target ??
        Rect.fromLTWH(
          viewport.width * .25,
          viewport.height * .2,
          viewport.width * .5,
          50,
        );
    // The painter changes height during a pinch and when sliding between
    // five- and six-row months. Share that geometry, without a second timer.
    final tracking =
        lens != null &&
        lens.mounted &&
        (lens.busy ||
            lens.phase.isAnimating ||
            lens.shift.isAnimating ||
            lens.travel.isAnimating);
    if (lens != null && lens.mounted) {
      raw = Rect.fromLTWH(
        raw.left,
        raw.top,
        raw.width,
        lens.lensHeight(
          lens.focused ?? lens.widget.day,
          lens.phase.value,
          lens.hold,
        ),
      );
    }
    final focus = lesson == _Lesson.ticket
        ? Rect.fromCenter(
            center: raw.center,
            width: math.min(raw.width * .78, 248),
            height: raw.height,
          )
        : raw;
    final pad = focus
        .inflate(4)
        .intersect(
          Rect.fromLTWH(5, 5, viewport.width - 10, viewport.height - 10),
        );
    final above = pad.top - safe.top;
    final below = viewport.height - pad.bottom - safe.bottom;
    // On short phones the last row of months can sit flush with the
    // screen edge. Put the controls between the switch and grid.
    final compact = levelRect != null && below < 120;
    final onTop = compact || above > below && levelRect == null;
    final room = math.max(0.0, onTop ? above : below);
    final gap = math.min(48.0, room * .19);
    final duration = still || tracking
        ? Duration.zero
        : const Duration(milliseconds: 330);
    // Both edges stay finite when a bubble crosses its target. Reversing a
    // step re-targets the in-flight tween instead of jumping to an endpoint.
    final reserve = math.min(200.0, (viewport.height - safe.vertical) * .46);
    final air = compact || room < reserve + gap ? 12.0 : gap;
    final slot = math.max(levelRect == null ? reserve : 98.0, room - air);
    final top = compact
        ? levelRect!.bottom + 5
        : onTop
        ? safe.top + 8
        : viewport.height - slot - safe.bottom;
    final bottom = compact
        ? viewport.height - pad.top + 6
        : onTop
        ? viewport.height - slot - safe.top
        : safe.bottom + 8;
    final mark = (
      rect: pad,
      offset: air * (onTop ? -1.0 : 1.0),
      radius: lesson.hintOnly || lesson == _Lesson.assistant
          ? pad.shortestSide / 2
          : 19.0,
    );
    return BlockSemantics(
      child: Listener(
        behavior: HitTestBehavior.opaque,
        child: Material(
          type: MaterialType.transparency,
          child: Stack(
            fit: StackFit.expand,
            children: [
              IgnorePointer(
                child: RepaintBoundary(
                  child: TweenAnimationBuilder<_PracticeMark>(
                    duration: duration,
                    curve: Curves.easeInOutCubic,
                    tween: _PracticeMarkTween(mark),
                    builder: (_, spot, _) => TweenAnimationBuilder<double>(
                      key: ValueKey(lesson),
                      duration: still
                          ? Duration.zero
                          : const Duration(milliseconds: 460),
                      tween: Tween(begin: 0, end: 1),
                      curve: Curves.easeInOutCubic,
                      builder: (_, v, _) => CustomPaint(
                        key: const Key('guide-focus'),
                        painter: _PracticeFocus(
                          spot.rect,
                          spot.radius,
                          levelRect,
                          spot.offset < 0,
                          spot.offset.abs(),
                          v,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (anchor != null && target != null)
                widgets.Flow(
                  delegate: _TourTouchTarget(raw, arrival),
                  children: [
                    KeyedSubtree(
                      key: Key('try-${lesson.name}'),
                      child: action(),
                    ),
                  ],
                ),
              if (levelRect case final bar?)
                widgets.Flow(
                  delegate: _TourTouchTarget(bar, arrival),
                  children: [levelPicker(bar)],
                ),
              AnimatedPositioned(
                duration: duration,
                curve: Curves.easeInOutCubic,
                top: top,
                bottom: bottom,
                left: 12,
                right: 12,
                child: AnimatedAlign(
                  duration: duration,
                  curve: Curves.easeInOutCubic,
                  alignment: onTop
                      ? Alignment.bottomCenter
                      : Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 334),
                    child: Material(
                      key: const Key('practice-bubble'),
                      color: context.dark
                          ? const Color(0xff24262c)
                          : Colors.white,
                      shadowColor: const Color(0x55000000),
                      elevation: 8,
                      clipBehavior: Clip.antiAlias,
                      borderRadius: BorderRadius.circular(23),
                      child: compact
                          ? shortCalendarBar()
                          : still
                          ? bubble
                          : AnimatedSize(
                              duration: const Duration(milliseconds: 175),
                              curve: Curves.easeOutCubic,
                              child: bubble,
                            ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget shortCalendarBar() => Row(
    children: [
      IconButton(
        key: const Key('guide-prev'),
        tooltip: en ? 'Previous' : '上一步',
        onPressed: () => step(-1),
        icon: const Icon(Icons.arrow_back_rounded),
      ),
      Expanded(
        child: Semantics(
          label: copy.$2,
          child: fitText(
            copy.$1,
            type(16, weight: strong, color: context.text),
          ),
        ),
      ),
      IconButton(
        key: const Key('guide-next'),
        tooltip: en ? 'Next' : '下一步',
        onPressed: () => step(1),
        icon: Icon(Icons.arrow_forward_rounded, color: context.link),
      ),
      IconButton(
        key: const Key('guide-close'),
        tooltip: en ? 'Skip' : '跳过',
        onPressed: close,
        icon: const Icon(Icons.close_rounded),
      ),
    ],
  );

  Widget instructions() {
    final (title, tip) = copy;
    final last = lesson == _Lesson.assistant;
    final done = tried.contains(lesson);
    final hint = lesson.hintOnly || summaryOnly;
    final pace = still ? Duration.zero : const Duration(milliseconds: 190);
    return Padding(
      padding: const EdgeInsets.fromLTRB(17, 2, 9, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AnimatedSwitcher(
                duration: pace,
                child: Icon(
                  hint
                      ? Icons.info_outline_rounded
                      : done
                      ? Icons.check_circle_rounded
                      : Icons.touch_app_outlined,
                  key: Key(
                    hint
                        ? 'guide-hint'
                        : done
                        ? 'guide-checked'
                        : 'guide-untried',
                  ),
                  size: 18,
                  color: context.link,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${en ? "Guide" : "使用引导"}  ${lesson.index + 1} / ${_Lesson.values.length}',
                  style: type(13, weight: strong, color: context.link),
                ),
              ),
              TextButton(
                key: const Key('guide-close'),
                onPressed: close,
                child: Text(
                  en ? 'Skip' : '跳过',
                  style: type(14, color: context.secondary),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 9),
            child: Semantics(
              liveRegion: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TweenAnimationBuilder<double>(
                    key: ValueKey((lesson, title, tip)),
                    tween: Tween(begin: 0, end: 1),
                    duration: pace,
                    curve: Curves.easeOut,
                    builder: (_, v, child) => Opacity(
                      opacity: v,
                      child: Transform.translate(
                        offset: Offset(0, 8 * (1 - v)),
                        child: child,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: type(20, weight: strong, color: context.text),
                        ),
                        if (tip.isNotEmpty) ...[
                          const SizedBox(height: 5),
                          Text(
                            tip,
                            style: type(15, color: context.text, height: 1.35),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (last)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        en
                            ? 'API · Settings → AI assistant'
                            : '配置 API  ·  设置 → AI 助手',
                        style: type(13, color: context.secondary, height: 1.3),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              if (lesson != _Lesson.ticket)
                IconButton(
                  key: const Key('guide-prev'),
                  tooltip: en ? 'Previous' : '上一步',
                  icon: Icon(
                    Icons.arrow_back_rounded,
                    color: context.secondary,
                    size: 21,
                  ),
                  onPressed: () => step(-1),
                ),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: InkWell(
                    key: const Key('guide-next'),
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => step(1),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: 48,
                        minWidth: 72,
                      ),
                      child: Ink(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(20),
                          color: context.link.withValues(
                            alpha: context.dark ? .19 : .1,
                          ),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Flexible(
                              child: Text(
                                last
                                    ? (en ? 'Done' : '完成')
                                    : (en ? 'Next' : '下一步'),
                                style: type(
                                  15,
                                  color: context.link,
                                  weight: strong,
                                ),
                              ),
                            ),
                            Icon(
                              last
                                  ? Icons.check_rounded
                                  : Icons.chevron_right_rounded,
                              size: 18,
                              color: context.link,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// Flow applies the same translation to painting and hit testing. A new tab
// can reverse the shared controller during build, so follow it at paint time
// without scheduling a rebuild in a sibling subtree.
class _TourTouchTarget extends FlowDelegate {
  _TourTouchTarget(this.rect, this.arrival) : super(repaint: arrival);
  final Rect rect;
  final Animation<Offset> arrival;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints.tight(rect.size);
  @override
  void paintChildren(FlowPaintingContext context) {
    final shift = arrival.value.scale(context.size.width, context.size.height);
    context.paintChild(
      0,
      transform: Matrix4.translationValues(
        rect.left + shift.dx,
        rect.top + shift.dy,
        0,
      ),
    );
  }

  @override
  bool shouldRelayout(_TourTouchTarget old) => rect.size != old.rect.size;
  @override
  bool shouldRepaint(_TourTouchTarget old) =>
      rect != old.rect || arrival != old.arrival;
}

typedef _PracticeMark = ({Rect rect, double offset, double radius});

class _PracticeMarkTween extends Tween<_PracticeMark> {
  _PracticeMarkTween(_PracticeMark target) : super(begin: target, end: target);
  @override
  _PracticeMark lerp(double t) => (
    rect: Rect.lerp(begin!.rect, end!.rect, t)!,
    offset: ui.lerpDouble(begin!.offset, end!.offset, t)!,
    radius: ui.lerpDouble(begin!.radius, end!.radius, t)!,
  );
}

class _PracticeFocus extends CustomPainter {
  const _PracticeFocus(
    this.focus,
    this.radius,
    this.levels,
    this.above,
    this.gap,
    this.t,
  );
  final Rect focus;
  final double radius;
  final Rect? levels;
  final bool above;
  final double gap, t;
  @override
  void paint(Canvas c, Size size) {
    final ring = RRect.fromRectAndRadius(focus, Radius.circular(radius));
    final mask = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRRect(ring);
    RRect? switchRing;
    if (levels case final bar? when !focus.overlaps(bar)) {
      switchRing = RRect.fromRectAndRadius(
        bar.inflate(2),
        const Radius.circular(18),
      );
      mask.addRRect(switchRing);
    }
    c.drawPath(mask, Paint()..color = Colors.black.withValues(alpha: .51));
    final ink = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = Colors.white.withValues(alpha: .68 + t * .22)
      ..strokeCap = StrokeCap.round;
    c.drawRRect(ring, ink);
    if (switchRing != null) c.drawRRect(switchRing, ink);
    if (gap < 18) return;
    final dir = above ? -1.0 : 1.0;
    final end = Offset(
      focus.center.dx,
      (above ? focus.top : focus.bottom) + dir * 6,
    );
    final dx = end.dx > size.width * .65 ? -1.0 : 1.0;
    final arc = Path()
      ..moveTo(end.dx + dx * gap * .85, end.dy + dir * (gap - 14))
      ..quadraticBezierTo(
        end.dx - dx * gap * .25,
        end.dy + dir * gap * .56,
        end.dx,
        end.dy,
      );
    final metric = arc.computeMetrics().first;
    c.drawPath(metric.extractPath(0, metric.length * t), ink);
    if (t > .85) {
      c.drawPath(
        Path()
          ..moveTo(end.dx - dx * 8, end.dy + dir * 7)
          ..lineTo(end.dx, end.dy)
          ..lineTo(end.dx + dx * 5, end.dy + dir * 10),
        ink,
      );
    }
  }

  @override
  bool shouldRepaint(_PracticeFocus old) =>
      old.t != t ||
      old.levels != levels ||
      old.focus != focus ||
      old.radius != radius ||
      old.above != above ||
      old.gap != gap;
}
