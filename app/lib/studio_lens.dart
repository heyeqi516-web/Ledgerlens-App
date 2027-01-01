part of 'main.dart';

/// One recognizer owns horizontal motion and the pinch that may follow.
/// A vertical stroke or a held range is still won by the scroll view or
/// long press. Neither can be repurposed by a late second pointer.
class _DatePinch extends _DateDrag {
  final _points = <int, Offset>{};
  late void Function(Offset, double) begin, change;
  late void Function(bool) finish;
  bool active = false, ended = false;
  bool get multi => active || ended;
  @override
  String get debugDescription => 'calendar pan or pinch';

  void emit(void Function(Offset, double) send) {
    final a = _points.values.first, b = _points.values.elementAt(1);
    send((a + b) / 2, math.max(2.0, (a - b).distance));
  }

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _points[event.pointer] = event.localPosition;
    super.addAllowedPointer(event);
    if (_points.length == 2 && !multi) {
      active = true;
      resolve(GestureDisposition.accepted);
      emit(begin);
    } else if (active && _points.length > 2) {
      // A third fingertip cannot silently replace either end of the span.
      active = false;
      ended = true;
      finish(true);
    }
  }

  @override
  void handleEvent(PointerEvent event) {
    if (active && _points.containsKey(event.pointer)) {
      if (event is PointerMoveEvent) {
        _points[event.pointer] = event.localPosition;
        emit(change);
      } else if (event is PointerCancelEvent || event is PointerUpEvent) {
        active = false;
        ended = true;
        finish(event is PointerCancelEvent);
      }
    } else if (event is PointerMoveEvent &&
        _points.containsKey(event.pointer)) {
      _points[event.pointer] = event.localPosition;
    }
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      _points.remove(event.pointer);
    }
    super.handleEvent(event);
  }

  @override
  void rejectGesture(int pointer) {
    _points.remove(pointer);
    super.rejectGesture(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    super.didStopTrackingLastPointer(pointer);
    _points.clear();
    active = false;
    ended = false;
  }
}

const _lensSpring = SpringDescription(mass: 1, stiffness: 338, damping: 34);
const _dateTolerance = Tolerance(distance: .0015, velocity: .019);
int _moveDate(int day, int level, int delta, int preferredDay) {
  if (delta == 0) return day;
  if (level == 2) return (day + delta).clamp(firstDay, lastDay);
  final d = dateAt(day);
  final target = DateTime(
    d.year + (level == 0 ? delta : 0),
    d.month + (level == 1 ? delta : 0),
  );
  final count = DateTime(target.year, target.month + 1, 0).day;
  return dayOffset(
    DateTime(target.year, target.month, math.min(count, preferredDay)),
  ).clamp(firstDay, lastDay);
}

class _StudioLens extends StatefulWidget {
  const _StudioLens({
    required this.day,
    required this.preferredDay,
    required this.level,
    required this.frame,
    required this.selection,
    required this.span,
    required this.choose,
    required this.move,
    required this.show,
    required this.beginRange,
    required this.previewRange,
    required this.endRange,
    required this.month,
    required this.grid,
    required this.host,
    required this.reduce,
    super.key,
  });
  final int day, level, preferredDay;
  final DateTime frame;
  final bool selection, reduce;
  final DaySpan? span;
  final _OverviewState host;
  final _DatePlate grid;
  final ValueChanged<int> choose, move, beginRange, previewRange;
  final void Function(int, int) show;
  final ValueChanged<bool> endRange;
  final _MonthLedger Function(int) month;
  @override
  State<_StudioLens> createState() => _StudioLensState();
}

class _StudioLensState extends State<_StudioLens>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final phase = AnimationController(
    vsync: this,
    lowerBound: 0,
    upperBound: 2,
    value: widget.level.toDouble(),
  );
  // Slide amounts are fractions of the visible grid. A reversal can read
  // the current displacement instead of snapping to a neighbour.
  late final shift = AnimationController.unbounded(vsync: this);
  late final travel = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 275),
    value: 1,
  );
  late final halo = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 225),
    value: 1,
  );
  late final motion = Listenable.merge([phase, shift, travel, halo]);
  final labels = _DatePrint();
  DateTime get first => widget.frame;
  int? focused, oldDay;
  bool pinch = false, rangeDrag = false, sliding = false;
  double sourceZoom = 1,
      wantedZoom = 1,
      grip = 0,
      initialGap = 1,
      startingHeight = 0,
      originShift = 0;
  Offset anchor = Offset.zero;
  Offset pull = Offset.zero;
  Timer? edgeTimer;
  int edge = 0;
  // Snapshot the outgoing page only until the new page is at rest.
  int? retiring;
  double dragStart = 0;
  _DatePlate get grid => widget.grid;
  bool get busy => pinch || rangeDrag || sliding;
  bool get available => mounted && widget.host.tab == 1 && widget.host.mounted;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    shift.addStatusListener(onShift);
    travel.addStatusListener(onTravel);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    edgeTimer?.cancel();
    labels.clear();
    phase.dispose();
    shift.dispose();
    travel.dispose();
    halo.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) cancelInput();
  }

  void cancelInput() {
    if (!mounted) return;
    if (rangeDrag) stopRange(true);
    if (pinch) endPinch(true);
    if (sliding) finishSlide(0, cancel: true);
    edgeTimer?.cancel();
    edge = 0;
  }

  void onShift(AnimationStatus status) {
    if (shift.value.abs() < .003 && !shift.isAnimating) retiring = null;
  }

  void onTravel(AnimationStatus status) {
    if (status == AnimationStatus.completed && !pinch) {
      focused = null;
      pull = Offset.zero;
    }
  }

  int page(int d, int level) => switch (level) {
    0 => dateAt(d).year,
    1 => _monthNumber(dateAt(d)),
    _ => d,
  };
  @override
  void didUpdateWidget(_StudioLens old) {
    super.didUpdateWidget(old);
    if (old.host.hidden != widget.host.hidden) labels.clear();
    if (widget.reduce ||
        old.grid.weekStart != grid.weekStart ||
        old.grid.width != grid.width) {
      shift.value = 0;
      phase.value = widget.level.toDouble();
      halo.value = travel.value = 1;
      return;
    }
    if (busy) return;
    if (old.level != widget.level) {
      shift.value = 0;
      if (!phase.isAnimating || focused == null || zoomTarget != widget.level) {
        zoomTo(widget.level);
      }
      return;
    }
    if (page(old.day, widget.level) != page(widget.day, widget.level)) {
      if (!shift.isAnimating && !phase.isAnimating) {
        retiring = old.day;
        shift.value = (widget.day - old.day).sign.toDouble();
        springBack(0);
      }
    } else if (widget.day != old.day &&
        !widget.selection &&
        widget.level == 1) {
      oldDay = old.day;
      halo.forward(from: 0);
    }
  }

  int? zoomTarget;
  void zoomTo(int target) {
    zoomTarget = target;
    final value = target.toDouble();
    if (widget.reduce || (phase.value - value).abs() < .001) {
      phase.value = value;
      return;
    }
    final velocity = phase.velocity;
    phase.animateWith(
      SpringSimulation(
        _lensSpring,
        phase.value,
        value,
        // A quick reversal must not move further towards the old target.
        velocity * (value - phase.value) > 0 ? velocity.clamp(-3.0, 3.0) : 0,
        snapToEnd: true,
        tolerance: _dateTolerance,
      ),
    );
  }

  Offset spot(int d, double at) {
    final f = monthOf(d);
    if (at < 1) {
      return Offset.lerp(grid.dot(f, d).center, grid.cell(f, d).center, at)!;
    }
    return Offset.lerp(grid.cell(f, d).center, grid.detail.center, at - 1)!;
  }

  double get hold => 1 - Curves.easeOutCubic.transform(travel.value);

  // Use the same geometry to paint and to catch a moving calendar with two
  // fingers. The previous pinch may still be releasing its focal offset.
  double lensHeight(int d, double at, double held) {
    var height = grid.height(monthOf(d), at);
    if (shift.value.abs() > .0001 && at == 1 && held == 0) {
      final other = retiring ?? stepFor(shift.value > 0 ? -1 : 1);
      final target = grid.height(monthOf(other), at);
      height += (target - height) * shift.value.abs().clamp(0.0, 1.0);
    }
    return height + (startingHeight - height) * held;
  }

  void startPinch(Offset focus, double gap) {
    if (!available) return;
    if (rangeDrag) stopRange(true);
    final held = hold;
    final height = lensHeight(focused ?? widget.day, phase.value, held);
    final carried = pull * held;
    final dx = shift.value * grid.width;
    final step = -shift.value.sign.toInt();
    final neighbour = retiring ?? stepFor(step);
    if (sliding) finishSlide(0, cancel: true);
    if (widget.selection) return;
    // A date may already have moved under the second finger. Hit-test
    // the page as drawn and carry that offset into the first pinch frame.
    final x = focus.dx - dx - carried.dx;
    final movingIn = neighbour != widget.day && (x < 0 || x >= grid.width);
    final point = movingIn ? neighbour : widget.day;
    final page = monthOf(point);
    final origin = Offset(dx + (movingIn ? step * grid.width : 0), 0) + carried;
    final local = focus - origin;
    shift.value = 0;
    phase.stop();
    travel.stop();
    sourceZoom = phase.value;
    wantedZoom = sourceZoom;
    initialGap = gap;
    grip = held > 0 ? grip * held : (sourceZoom <= 1.01 ? 1 : 0);
    final d =
        focused ??
        switch (widget.level) {
          0 => grid.miniAt(page.year, local),
          1 => grid.dayAt(page, local, clamp: true) ?? point,
          _ => point,
        };
    focused = d;
    anchor = spot(d, sourceZoom) - local;
    startingHeight = height;
    pull = origin;
    pinch = true;
    travel.value = 0;
  }

  void scale(Offset focus, double gap) {
    if (!pinch || !available) return;
    wantedZoom = (sourceZoom + math.log(gap / initialGap) / math.log(1.76))
        .clamp(
          math.max(0.0, widget.level - 1.0),
          math.min(2.0, widget.level + 1.0),
        );
    if (widget.reduce) return;
    final drift = focus + anchor - spot(focused!, wantedZoom);
    pull = Offset(
      drift.dx.clamp(-grid.width * .62, grid.width * .62),
      drift.dy.clamp(-startingHeight * .77, startingHeight * .77),
    );
    // A pure translation also updates the anchor when the span is constant.
    phase.value = wantedZoom;
  }

  void endPinch(bool cancel) {
    if (!pinch) return;
    pinch = false;
    final base = widget.level;
    final delta = wantedZoom - base;
    final target = cancel || delta.abs() < .385
        ? base
        : (base + delta.sign.toInt()).clamp(0, 2);
    if (!cancel && available && target != base) {
      widget.show(focused!, target);
    } else if (page(focused!, base) != page(widget.day, base)) {
      // A pinch abandoned on the incoming page must settle back on the
      // original month rather than briefly selecting the neighbour.
      final other = focused!;
      focused = null;
      final dir = (other - widget.day).sign;
      shift.value = (pull.dx / grid.width - dir).clamp(-1.0, 1.0);
      retiring = other;
      pull = Offset.zero;
      springBack(0);
    }
    zoomTo(target);
    if (widget.reduce) {
      travel.value = 1;
    } else {
      travel.forward(from: 0);
    }
  }

  int stepFor(int direction) =>
      _moveDate(widget.day, widget.level, direction, widget.preferredDay);
  void springBack(double velocity) {
    if (widget.reduce || shift.value.abs() < .002) {
      shift.value = 0;
      retiring = null;
      return;
    }
    shift.animateWith(
      SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 320, damping: 34),
        shift.value,
        0,
        velocity.clamp(-5.5, 5.5),
        snapToEnd: true,
        tolerance: _dateTolerance,
      ),
    );
  }

  void slide(DragStartDetails d) {
    if (!available || pinch || rangeDrag) return;
    sliding = true;
    phase.value = widget.level.toDouble();
    travel.value = 1;
    shift.stop();
    originShift = shift.value;
    dragStart = d.localPosition.dx;
    if (originShift.abs() < .005) retiring = null;
  }

  void pan(DragUpdateDetails d) {
    if (!sliding || !available) return;
    final x = (originShift + (d.localPosition.dx - dragStart) / grid.width)
        .clamp(-1.0, 1.0);
    if (x.sign != originShift.sign) retiring = null;
    final locked = stepFor(-x.sign.toInt()) == widget.day;
    shift.value = locked ? x * .13 : x;
  }

  void finishSlide(double velocity, {bool cancel = false}) {
    if (!sliding) return;
    sliding = false;
    final fraction = shift.value;
    final v = velocity / grid.width;
    final bySpeed = v.abs() > 1.45;
    final dir = -(bySpeed ? v : fraction).sign.toInt();
    final candidate = stepFor(dir);
    if (available &&
        !cancel &&
        candidate != widget.day &&
        (bySpeed || fraction.abs() > .25) &&
        (fraction.abs() < .13 || fraction.sign == -dir)) {
      retiring = widget.day;
      shift.value = fraction + dir;
      widget.move(dir);
    }
    springBack(v);
  }

  void longPress(LongPressStartDetails d) {
    if (!available || pinch || sliding || widget.level != 1) return;
    final day = grid.dayAt(first, d.localPosition);
    if (day == null) return;
    rangeDrag = true;
    shift.value = 0;
    widget.beginRange(day);
  }

  void stretch(LongPressMoveUpdateDetails event) {
    if (!rangeDrag || !available) return;
    final p = event.localPosition;
    final d = grid.dayAt(first, p, clamp: true);
    if (d != null && d != widget.day) widget.previewRange(d);
    final next = p.dx < 12
        ? -1
        : p.dx > grid.width - 12
        ? 1
        : 0;
    if (next == edge) return;
    edge = next;
    edgeTimer?.cancel();
    if (edge != 0) edgeTimer = Timer(const Duration(milliseconds: 425), extend);
  }

  void extend() {
    if (!rangeDrag || !available || edge == 0) return;
    final start = DateTime(first.year, first.month + edge);
    if (start.year < 1900 || start.year > 2199) return;
    final d = dayOffset(
      edge > 0 ? start : DateTime(start.year, start.month + 1, 0),
    );
    widget.previewRange(d);
    edgeTimer = Timer(const Duration(milliseconds: 665), extend);
  }

  void stopRange(bool cancelled) {
    if (!rangeDrag) return;
    rangeDrag = false;
    edge = 0;
    edgeTimer?.cancel();
    widget.endRange(cancelled);
  }

  void tap(Offset p) {
    if (!available || busy) return;
    if (widget.level == 0) {
      final target = DateTime(first.year, grid.monthAt(p));
      final d = DateTime(
        target.year,
        target.month,
        math.min(
          dateAt(widget.day).day,
          DateTime(target.year, target.month + 1, 0).day,
        ),
      );
      widget.show(dayOffset(d), 1);
    } else if (widget.level == 1) {
      final picked = grid.dayAt(first, p);
      if (picked != null) widget.choose(picked);
    } else {
      final target = weekHit(widget.day, p, grid);
      if (target != null) widget.show(target, 2);
    }
  }

  static int? weekHit(int day, Offset p, _DatePlate grid) {
    if (p.dy < grid.detailHeight - 67) return null;
    final base = day - (dateAt(day).weekday - grid.weekStart) % 7;
    return (base + (p.dx / grid.column).floor().clamp(0, 6)).clamp(
      firstDay,
      lastDay,
    );
  }

  bool? masked;
  @override
  Widget build(BuildContext context) {
    final host = widget.host;
    if (masked != host.hidden) {
      labels.clear();
      masked = host.hidden;
    }
    final surface = host.calendarPool
        ? context.dependOnInheritedWidgetOfExactType<_WaterScope>()?.surface
        : null;
    final ink = _DateInk(
      context,
      labels,
      host.hidden,
      host.book.base,
      onWater: surface != null,
    );
    final numbers = host.stats.forBook(host.book);
    return RawGestureDetector(
      excludeFromSemantics: true,
      gestures: <Type, GestureRecognizerFactory>{
        _DatePinch: GestureRecognizerFactoryWithHandlers<_DatePinch>(
          _DatePinch.new,
          (g) {
            g.gestureSettings = const DeviceGestureSettings(touchSlop: 4);
            g.dragStartBehavior = DragStartBehavior.down;
            g.onStart = (e) {
              if (!g.multi) slide(e);
            };
            g.onUpdate = (e) {
              if (!g.multi) pan(e);
            };
            g.onEnd = (e) {
              if (!g.multi) finishSlide(e.velocity.pixelsPerSecond.dx);
            };
            g.onCancel = () => finishSlide(0, cancel: true);
            g.begin = startPinch;
            g.change = scale;
            g.finish = endPinch;
          },
        ),
      },
      child: GestureDetector(
        key: const Key('g-lens'),
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTapUp: (e) => tap(e.localPosition),
        onLongPressStart: widget.level == 1 ? longPress : null,
        onLongPressMoveUpdate: widget.level == 1 ? stretch : null,
        onLongPressEnd: (_) => stopRange(false),
        onLongPressCancel: () => stopRange(true),
        child: Listener(
          // A long press that has won the arena can no longer yield its
          // pointer to a pinch. A second finger must not commit that edit.
          onPointerDown: (_) {
            if (rangeDrag) cancelInput();
          },
          onPointerCancel: (_) => cancelInput(),
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: motion,
              builder: (context, _) {
                final d = focused ?? widget.day;
                final at = phase.value;
                final held = hold;
                final paintHeight = lensHeight(d, at, held);
                return CustomPaint(
                  size: Size(grid.width, paintHeight),
                  painter: _DateAtlasPaint(
                    surface: surface,
                    grid: grid,
                    ink: ink,
                    month: widget.month,
                    numbers: numbers,
                    day: d,
                    preferredDay: widget.preferredDay,
                    level: at,
                    shift: shift.value,
                    retiring: retiring,
                    offset: pull * held,
                    holding: grip * held,
                    previous: oldDay,
                    halo: Curves.easeOutCubic.transform(halo.value),
                    selecting: widget.selection,
                    range: widget.span,
                    press: widget.choose,
                    open: widget.show,
                    paintHeight: paintHeight,
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _DateAtlasPaint extends CustomPainter {
  _DateAtlasPaint({
    this.surface,
    required this.grid,
    required this.ink,
    required this.month,
    required this.numbers,
    required this.day,
    required this.preferredDay,
    required this.level,
    required this.shift,
    required this.retiring,
    required this.offset,
    required this.previous,
    required this.halo,
    required this.selecting,
    required this.range,
    required this.press,
    required this.open,
    required this.paintHeight,
    this.holding = 0,
  }) : super(repaint: surface);
  final _WaterSurface? surface;
  final _DatePlate grid;
  final _DateInk ink;
  final _MonthLedger Function(int) month;
  final SpendingIndex numbers;
  final int day, preferredDay;
  final double level, shift, halo, paintHeight, holding;
  final int? retiring, previous;
  final Offset offset;
  final bool selecting;
  final DaySpan? range;
  final ValueChanged<int> press;
  final void Function(int, int) open;

  @override
  void paint(Canvas c, Size size) {
    c.save();
    c.clipRect(Offset.zero & size);
    if (shift.abs() > .002) {
      final dir = shift > 0 ? -1 : 1;
      final other =
          retiring ?? _moveDate(day, level.round(), dir, preferredDay);
      if (other != day) {
        c.save();
        c.translate((shift + dir) * grid.width, 0);
        drawPage(c, other, level.roundToDouble(), false);
        c.restore();
      }
    }
    c.translate(offset.dx + shift * grid.width, offset.dy);
    drawPage(c, day, level, true);
    c.restore();
  }

  void drawPage(Canvas c, int anchor, double zoom, bool current) {
    final first = monthOf(anchor);
    final monthData = month(_monthNumber(first));
    if (zoom < .9999) {
      annual(c, first, monthData, zoom);
    }
    if (zoom > .004 && (zoom < 1.9999 || holding > .53)) {
      monthly(c, first, monthData, anchor, zoom, current);
    }
    // monthly() hands the chosen tile to detail() for every zoom above 1.
    // A separate epsilon here would leave a transparent frame on return.
    if (zoom > 1) detail(c, anchor, zoom - 1);
  }

  void annual(Canvas c, DateTime first, _MonthLedger selected, double z) {
    final year = first.year;
    final jan = (year - 1900) * 12;
    final pivot = grid.miniMonth(first.month).center;
    final alpha = unit(1 - z * 1.27);
    if (alpha < .006) return;
    final inkAlpha = (alpha * 9).round() / 9;
    double peak = 0;
    if (!ink.hidden) {
      for (int i = 0; i < 12; i++) {
        peak = math.max(peak, month(jan + i).peak.toDouble());
      }
    }
    final pen = Paint();
    for (var i = 0; i < 12; i++) {
      final m = i + 1;
      final block = grid.miniMonth(m);
      final active = first.month == m;
      if (active && z > .135) continue;
      final labelAlpha = active ? unit(1 - z * 7.4) : inkAlpha;
      final destination = Offset(grid.width * .5, grid.monthHeight(first) * .5);
      final shift =
          (destination - pivot) * z + (block.center - pivot) * (z * 2.84);
      if (!(block.shift(shift)).overlaps(
        Rect.fromLTWH(-offset.dx, -offset.dy, grid.width, paintHeight),
      )) {
        continue;
      }
      c.save();
      c.translate(shift.dx, shift.dy);
      if (active || (m == today.month && year == today.year)) {
        c.drawRRect(
          RRect.fromRectAndRadius(block.deflate(2), const Radius.circular(15)),
          pen
            ..color = (active ? ink.wash : ink.quiet).withValues(
              alpha: labelAlpha * .67,
            ),
        );
      }
      ink.label(
        c,
        '$m月',
        block.topCenter + const Offset(0, 14.2),
        13.7 * grid.scale,
        (active ? ink.blue : ink.text).withValues(alpha: labelAlpha),
        width: block.width - 8,
        weight: strong,
      );
      final data = active ? selected : month(jan + i);
      if (!active || z <= .004) {
        for (int j = 0; j < data.days.length; j++) {
          final tile = data.days[j];
          final dot = grid.dot(data.date, data.base + j);
          final selectedDay = data.base + j == day;
          final dense = !ink.hidden && tile.posted;
          final due = !ink.hidden && tile.pendingDay;
          final magnitude = tile.intensity(peak);
          final r = math.min(dot.height * .39, dot.width * .34);
          pen
            ..strokeWidth = 1.2
            ..style = due && !dense && !selectedDay
                ? PaintingStyle.stroke
                : PaintingStyle.fill;
          final pigment = selectedDay
              ? ink.coral
              : dense
              ? tile.paid > 0
                    ? mix(ink.blue, ink.end, magnitude)
                    : ink.green
              : due
              ? ink.coral
              : ink.muted;
          final a = selectedDay || due
              ? 1.0
              : dense
              ? .5 + .5 * magnitude
              : .135;
          if (dense && !selectedDay && tile.paid <= 0) {
            // Match the legend without relying on the green tint alone.
            c.drawLine(
              dot.center - Offset(r * .84, 0),
              dot.center + Offset(r * .84, 0),
              pen
                ..strokeWidth = r * .7
                ..strokeCap = StrokeCap.round
                ..color = pigment.withValues(alpha: alpha * a),
            );
            continue;
          }
          c.drawCircle(
            dot.center,
            r *
                (selectedDay
                    ? 1.24
                    : dense
                    ? .81 + .25 * magnitude
                    : .72),
            pen..color = pigment.withValues(alpha: alpha * a),
          );
        }
      }
      pen.style = PaintingStyle.fill;
      final paid = numbers.total(
        data.base,
        data.base + data.days.length - 1,
        0,
      );
      final span = DaySpan(data.base, data.base + data.days.length - 1);
      final prices = numbers.coverage(span, flow: Flow.expense);
      final caption = ink.hidden
          ? '••••'
          : prices.missing > 0
          ? '待折合'
          : paid == 0
          ? '—'
          : prices.describe(ink._brief(paid));
      ink.label(
        c,
        caption,
        block.bottomCenter - const Offset(0, 14.5),
        11.35 * grid.scale,
        (active ? ink.blue : ink.muted).withValues(alpha: labelAlpha),
        width: block.width - 11,
        weight: semibold,
      );
      c.restore();
    }
  }

  void monthly(
    Canvas c,
    DateTime first,
    _MonthLedger data,
    int focused,
    double z,
    bool activePage,
  ) {
    final opening = unit(z);
    final deep = unit(z - 1);
    final skip = (first.weekday - grid.weekStart) % 7;
    final mid = grid.cellAt(skip + focused - data.base);
    final focus = Rect.lerp(mid, grid.detail, deep)!;
    // The surrounding dates stay legible when the gesture pauses. Their
    // group expands gently while the selected tile comes to the foreground.
    final reveal =
        unit((opening - .235) * 2.76) * unit(1 - deep * (1.43 - holding * .83));
    // From this point the selected date is painted entirely by detail().
    // Hidden neighbours no longer need geometry or glyphs as the spring settles.
    if (z > 1 && reveal < .04) return;
    final n = data.days.length;
    if (reveal > .01) {
      ink.weekdays(
        c,
        grid,
        alpha:
            (reveal * unit((opening - .61) * 3.2) * unit(1 - deep * 4) * 10)
                .round() /
            10,
      );
    }
    final dotInk = Paint();
    if (range != null && z == 1) {
      for (int i = 0; i < n; i++) {
        final d = data.base + i;
        ink.band(c, grid.cell(first, d), d, range);
      }
    }
    if (activePage &&
        z == 1 &&
        !selecting &&
        halo < .996 &&
        previous != null &&
        previous! >= data.base &&
        previous! < data.base + n) {
      final prev = grid.cell(first, previous!);
      final rect = Rect.lerp(prev, mid, halo)!;
      c.drawRRect(
        RRect.fromRectAndRadius(rect.deflate(2), const Radius.circular(15)),
        Paint()..color = ink.end.withValues(alpha: .29 * (1 - halo)),
      );
    }
    // Both pages share the clip. Skip tiles that are completely outside it
    // before shaping text or applying a water transform. Leave a guard for
    // the strongest wave and for a selected tile's underline.
    final translation = activePage
        ? offset + Offset(shift * grid.width, 0)
        : Offset((shift - shift.sign) * grid.width, 0);
    final visible = Rect.fromLTWH(
      -translation.dx,
      -translation.dy,
      grid.width,
      paintHeight,
    ).inflate(8);
    final poolSize = Size(
      grid.width + _waterInset.horizontal,
      paintHeight + _waterInset.vertical,
    );
    final water = surface;
    final refract = water != null && water.rings.isNotEmpty && range == null;
    for (var i = 0; i < n; i++) {
      final d = data.base + i;
      final cell = grid.cellAt(skip + i);
      if (z == 1 && !cell.overlaps(visible)) continue;
      final values = data.days[i];
      Rect box = cell;
      if (z < 1) {
        final tiny = grid.dot(first, d);
        box = Rect.lerp(tiny, cell, opening)!;
        if (opening < .303) {
          final marked = values.posted && !ink.hidden;
          dotInk.color =
              (focused == d
                      ? ink.coral
                      : marked
                      ? ink.blue
                      : ink.muted)
                  .withValues(
                    alpha: focused == d
                        ? .95
                        : marked
                        ? .66
                        : .27,
                  );
          c.drawCircle(box.center, math.min(box.height * .27, 3.9), dotInk);
          continue;
        }
      } else if (z > 1) {
        if (d == focused) continue;
        final factor = 1 + deep * (2.26 - holding * 1.25);
        box = Rect.fromCenter(
          center: focus.center + (cell.center - mid.center) * factor,
          width: cell.width,
          height: cell.height,
        );
        if (box.left + offset.dx >= grid.width ||
            box.right + offset.dx <= 0 ||
            box.bottom + offset.dy <= 0 ||
            box.top + offset.dy > paintHeight) {
          continue;
        }
      }
      var transformed = false;
      if (refract) {
        final center = box.center;
        final delta = water.refraction(
          center + _waterInset.topLeft + translation,
          poolSize,
        );
        // Keep small displacements as ordinary translations. Rotating
        // nearly still text loses the engine's reusable glyph positions.
        if (delta.distanceSquared < .25) {
          box = box.shift(delta);
        } else {
          transformed = true;
          c.save();
          c.translate(center.dx + delta.dx, center.dy + delta.dy);
          final strength = unit((delta.distanceSquared - .25) * .8);
          c.rotate(delta.dx * .013 * strength);
          c.scale(
            1 + .013 * delta.dx * strength,
            1 + .011 * delta.dy * strength,
          );
          c.translate(-center.dx, -center.dy);
        }
      }
      ink.date(
        c,
        grid,
        box,
        d,
        i + 1,
        focused: d == focused && !selecting,
        span: range,
        data: values,
        reveal: z < 1 ? unit(reveal * 2.25) : reveal,
        grow: z < 1 ? .38 + .62 * reveal : .87 + .13 * reveal,
      );
      if (transformed) c.restore();
    }
  }

  void detail(Canvas c, int d, double v) {
    final date = dateAt(d);
    final home = grid.cell(monthOf(d), d).deflate(2.1);
    final geometry = Rect.lerp(home, grid.detail, v)!;
    final tile = month(_monthNumber(date)).days[date.day - 1];
    final release = 1 - holding;
    final v1 = v * release;
    final touched = unit(v / .46) * holding;
    final local = Rect.fromCenter(
      center: geometry.center,
      width: math.min(geometry.width, home.width + v * 128),
      height: math.min(geometry.height, home.height + v * 59),
    );
    // Protect the focus at the first and last row. Move the paper at
    // the margin, never move the entire timeline to the screen centre.
    final area = Rect.lerp(geometry, local, holding)!;
    final dx = area.left + offset.dx, dy = area.top + offset.dy;
    final box = area.shift(
      Offset(
        holding *
            (dx.clamp(2.0, math.max(2.0, grid.width - area.width - 2)) - dx),
        holding *
            (dy.clamp(2.0, math.max(2.0, paintHeight - area.height - 2)) - dy),
      ),
    );
    final radius = 14.0 + v * 7;
    final shape = RRect.fromRectAndRadius(box, Radius.circular(radius));
    if (touched > .1) {
      c.drawShadow(
        Path()..addRRect(shape),
        ink.end.withValues(alpha: .37 * touched),
        5 * touched,
        false,
      );
    }
    c.drawRRect(
      shape,
      Paint()
        ..color = ink.onWater
            ? ink.wash.withValues(alpha: 1 - .78 * v1)
            : ink.wash,
    );
    final resting = box.topLeft + const Offset(37, 34);
    final hero = Offset.lerp(box.center, resting, v1)!;
    final x = hero - Offset(0, (ink.hidden ? 0 : 7.0) * (1 - v1) + 6 * touched);
    final tileWidth = math.min(box.width, 46.0);
    final tileHeight = math.min(box.height, 46.0);
    final patch = Rect.lerp(
      box,
      Rect.fromCenter(center: x, width: tileWidth, height: tileHeight),
      Curves.easeInOutCubic.transform(unit(v1)),
    )!;
    c.drawRRect(
      RRect.fromRectAndRadius(patch, Radius.circular(radius - 5 * v1)),
      Paint()..color = ink.end,
    );
    ink.label(
      c,
      '${date.day}',
      x,
      32,
      Colors.white,
      zoom: .48 + .34 * v + .23 * touched,
      weight: strong,
      width: patch.width - 4,
    );
    if (!ink.hidden && v1 < .44) {
      final paid = tile.paid, earned = tile.earned;
      final brief = tile.showExpense
          ? ink._brief(paid)
          : earned > 0
          ? '+${ink._brief(earned)}'
          : '';
      final full = touched > .62 && box.width > 104;
      final code = !full
          ? brief
          : brief.isEmpty
          ? week(date)
          : '${tile.showExpense ? tile.expenseLabel : '收入'} ${cash(tile.showExpense ? paid : earned, ink.unitCode)}';
      ink.label(
        c,
        code,
        hero + Offset(0, 10 + touched * 12),
        13,
        Colors.white.withValues(alpha: (unit(1 - v1 * 3) * 8).round() / 8),
        zoom: .81 + .23 * touched,
        width: patch.width - 8,
        weight: semibold,
      );
    }
    if (v1 < .57) return;
    final appear = (unit((v1 - .57) / .38) * 8).round() / 8;
    final label = week(date) + (d == 0 ? ' · 今天' : '');
    ink.label(
      c,
      label,
      Offset(x.dx + 31, x.dy),
      14,
      ink.text.withValues(alpha: appear),
      width: grid.width * .32,
      align: Alignment.centerLeft,
      weight: strong,
    );
    final note = tile.pending.isNotEmpty
        ? '${tile.pending.values.fold(0, (a, b) => a + b)} 笔待办'
        : tile.terms.isNotEmpty
        ? '还款日'
        : tile.transfer
        ? '有转账'
        : '${date.month} 月';
    if (!ink.hidden) {
      ink.label(
        c,
        note,
        Offset(box.right - 18, x.dy),
        13,
        ink.muted.withValues(alpha: appear),
        width: grid.width * .25,
        align: Alignment.centerRight,
      );
    }
    if (v1 <= .74) return;
    final ribbon = (unit((v1 - .74) / .26) * 8).round() / 8;
    if (ribbon == 0) return;
    final start = d - (date.weekday - grid.weekStart) % 7;
    final bottom = box.bottom;
    // The ribbon is small, but an offscreen layer still forces a render
    // pass on mobile GPUs. Draw at the same opacity stops as the captions.
    Color fade(Color color) =>
        ribbon == 1 ? color : color.withValues(alpha: color.a * ribbon);
    for (int i = 0; i < 7; i++) {
      final pos = Offset((i + .5) * grid.column, bottom - 23);
      final chosen = d == start + i;
      if (start + i < firstDay || start + i > lastDay) continue;
      final k = dateAt(start + i);
      if (chosen) {
        c.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: pos - const Offset(0, 8),
              width: math.min(42.0, grid.column - 4),
              height: 49,
            ),
            const Radius.circular(15),
          ),
          Paint()..color = fade(ink.dark ? ink.quiet : Colors.white),
        );
      }
      ink.label(
        c,
        '${k.day}',
        pos + const Offset(0, 2.7),
        15,
        fade(chosen ? ink.blue : ink.text),
        weight: strong,
      );
      final isToday = start + i == 0;
      ink.label(
        c,
        isToday ? '今' : '一二三四五六日'[k.weekday - 1],
        pos - const Offset(0, 18),
        11.6,
        fade(
          isToday
              ? ink.coral
              : chosen
              ? ink.blue
              : ink.muted,
        ),
      );
    }
  }

  @override
  SemanticsBuilderCallback get semanticsBuilder => (size) {
    final first = monthOf(day);
    final list = <CustomPainterSemantics>[];
    void button(Rect hit, String label, bool selected, VoidCallback action) {
      if (hit.width < 1 || hit.height < 1) return;
      list.add(
        CustomPainterSemantics(
          rect: hit,
          properties: SemanticsProperties(
            textDirection: TextDirection.ltr,
            label: label,
            button: true,
            selected: selected,
            onTap: action,
          ),
        ),
      );
    }

    if (level.round() == 0) {
      for (var i = 1; i <= 12; i++) {
        final firstDay = DateTime(first.year, i);
        final d = dayOffset(firstDay);
        final chosen = dayOffset(
          DateTime(
            first.year,
            i,
            math.min(dateAt(day).day, DateTime(first.year, i + 1, 0).day),
          ),
        );
        final paid = numbers.total(
          d,
          dayOffset(DateTime(first.year, i + 1, 0)),
          0,
        );
        final price = numbers.coverage(
          DaySpan(d, dayOffset(DateTime(first.year, i + 1, 0))),
          flow: Flow.expense,
        );
        button(
          grid.miniMonth(i),
          '${first.year}年$i月${ink.hidden ? '' : '，支出 ${price.describe(cash(paid, ink.unitCode))}'}',
          i == first.month,
          () => open(chosen, 1),
        );
      }
    } else if (level.round() == 1) {
      final data = month(_monthNumber(first));
      for (var i = 0; i < data.days.length; i++) {
        final d = data.base + i, b = data.days[i];
        final summary = ink.hidden
            ? ''
            : '${b.showExpense ? '，${b.expenseLabel} ${cash(b.paid, ink.unitCode)}' : ''}${b.earned > 0 ? '，收入 ${cash(b.earned, ink.unitCode)}' : ''}${b.transfer ? '，有转账' : ''}${b.pending.isNotEmpty ? '，有待办' : ''}${b.terms.isNotEmpty ? '，还款日' : ''}';
        button(
          grid.cell(first, d),
          '${shortDate(dateAt(d))}${d == 0 ? '，今天' : ''}$summary',
          range?.contains(d) ?? (day == d),
          () => press(d),
        );
      }
    } else {
      final start = day - (dateAt(day).weekday - grid.weekStart) % 7;
      for (var i = 0; i < 7; i++) {
        final d = start + i;
        if (d < firstDay || d > lastDay) continue;
        button(
          Rect.fromLTWH(
            i * grid.column,
            grid.detailHeight - 67,
            grid.column,
            59,
          ),
          '${shortDate(dateAt(d))} ${week(dateAt(d))}${d == 0 ? '，今天' : ''}',
          d == day,
          () => open(d, 2),
        );
      }
    }
    return list;
  };
  @override
  bool shouldRepaint(_DateAtlasPaint old) => true;
  @override
  bool shouldRebuildSemantics(_DateAtlasPaint old) =>
      old.day != day ||
      level.round() != old.level.round() ||
      old.range != range ||
      old.numbers != numbers ||
      old.ink.hidden != ink.hidden ||
      old.grid.width != grid.width ||
      old.grid.weekStart != grid.weekStart ||
      old.grid.scale != grid.scale ||
      old.selecting != selecting;
}
