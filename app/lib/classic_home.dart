part of 'main.dart';

// The tag hangs outside the scrolling receipt. Put its tap and long press
// first in the gesture arena, then let the stack test the paper below as
// well. That keeps a swipe continuous even when it starts on the string.
class _HangingTagHitRegion extends SingleChildRenderObjectWidget {
  const _HangingTagHitRegion({required super.child});
  @override
  RenderProxyBox createRenderObject(BuildContext context) =>
      _RenderHangingTag();
}

class _RenderHangingTag extends RenderProxyBox {
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    super.hitTest(result, position: position);
    return false;
  }
}

extension _ClassicOverview on _OverviewState {
  Widget classicOverview(
    BoxConstraints box,
    double top,
    double bottom,
    Entries monthRows,
  ) {
    final width = box.maxWidth;
    final h = (box.maxHeight - top - bottom);
    // The two Android viewports share the same 440 dp run below the
    // status bar. A taller phone shows more of the drawer, not bigger paper.
    final head = studio
        ? (h * .14).clamp(90.0, 105.0)
        : (h * .16).clamp(87.0, 104.0);
    // Keep the privacy toggle clear of the floating dock on short screens.
    // The upper part of a receipt scales as a unit around its centre.
    final runway = studio
        ? (h * .142).clamp(87.0, 110.0)
        : (h - 393).clamp(92.0, 110.0);
    // Keep the primary total and its eye above the dock on short phones.
    // On taller ones leave one more row for the progress line.
    final space = studio
        ? ((book.demo ? 251.0 : 205.0) + (h >= 656 ? 52 : 0))
        : (book.demo ? 212.0 : 169.0);
    final available = h - head - runway - space;
    final face = math
        .min(width * .629, math.min(h / 3, available))
        .clamp(126.0, 226.0);
    final stride = studio
        ? (face * .84).clamp(126.0, 209.0)
        : (face * .457).clamp(83.0, 134.0);
    hero = top + head + face + runway;
    // The exposed fan accepts taps above the printed sheet. Leave the
    // heading controls clear, even on a short screen.
    final margin = (head - 60).clamp(9.0, 40.0);
    final extension = margin - 8;
    final pinned = head - 8;
    final reach = hero - top - pinned;
    drawerDistance = reach;
    final shelf = (h - reach).clamp(0, h);
    // Follow the overview's visible limit without replacing the stored one.
    final tagLimit = book.inBase(focusLimit) > 0 ? focusLimit : 0;
    final paperLight = _ReceiptLight(
      position,
      book,
      context.dark,
      reduce,
      roll,
      studio,
    );
    return Stack(
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: hero + 42,
          child: RepaintBoundary(
            child: CustomPaint(
              key: const Key('day-light'),
              painter: _Swatch(paperLight),
            ),
          ),
        ),
        Positioned(
          top: top + 12,
          left: 22,
          right: 14,
          height: 62,
          child: classicHeading(),
        ),
        Positioned.fill(
          top: top + pinned - extension,
          child: ClipRRect(
            clipper: _DrawerClip(scroll, extension),
            child: SingleChildScrollView(
              controller: scroll,
              key: const PageStorageKey('classic-drawer'),
              physics: reduce
                  ? const ClampingScrollPhysics()
                  : _DrawerSnap(reach),
              // The scroll offset is a translation. Keep the display list for
              // the print and the receipts while the viewport moves over it.
              child: RepaintBoundary(
                child: Column(
                  children: [
                    SizedBox(
                      height: reach + extension,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            height: face + margin,
                            child: Semantics(
                              label: '日票',
                              button: true,
                              onTap: inspect,
                              onIncrease: () =>
                                  settle(stepTicket(1), byTicket: true),
                              onDecrease: () =>
                                  settle(stepTicket(-1), byTicket: true),
                              child: GestureDetector(
                                key: const Key('deck'),
                                behavior: HitTestBehavior.opaque,
                                onTap: inspect,
                                dragStartBehavior: DragStartBehavior.down,
                                onHorizontalDragStart: (_) => begin(),
                                onHorizontalDragUpdate: (d) =>
                                    drag(d.delta.dx, stride),
                                onHorizontalDragCancel: () => settle(committed),
                                onHorizontalDragEnd: (d) => finish(
                                  d.velocity.pixelsPerSecond.dx,
                                  stride,
                                ),
                                child: Padding(
                                  padding: EdgeInsets.only(top: margin),
                                  child: Center(
                                    child: SizedBox(
                                      width: face * (148 / 226),
                                      height: face,
                                      child: _RollingTicket(
                                        roll,
                                        position,
                                        hidden,
                                        reduce,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            bottom: 14,
                            left: 0,
                            right: 0,
                            height: 62,
                            child: ValueListenableBuilder(
                              valueListenable: currentDay,
                              builder: (_, _, _) => ruler(
                                width,
                                needleStart: studio ? 87 - runway : null,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      constraints: BoxConstraints(minHeight: shelf + reach),
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: context.sheet,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(32),
                        ),
                      ),
                      child: Stack(
                        children: [
                          Positioned(
                            left: 0,
                            right: 0,
                            top: 0,
                            height: math.min(780, h + 46),
                            child: RepaintBoundary(
                              child: CustomPaint(
                                painter: _SummaryLight(
                                  paperLight,
                                  scroll,
                                  reach,
                                ),
                              ),
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                key: const Key('drawer-grip'),
                                onTap: () {
                                  meter.mark('展开汇总');
                                  reveal(
                                    scroll.offset > reach * .5 ? 0 : reach,
                                  );
                                },
                                child: Semantics(
                                  label: '拉开或收起汇总',
                                  button: true,
                                  child: const SizedBox(
                                    height: 26,
                                    child: Center(child: _Grip()),
                                  ),
                                ),
                              ),
                              ...classicSummary(monthRows),
                              SizedBox(height: bottom + 105),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (book.draft case final draft?)
          AnimatedBuilder(
            animation: Listenable.merge([scroll, currentDay]),
            builder: (_, _) {
              final y = scroll.hasClients ? scroll.offset : 0.0;
              final progress = unit(y / (head + 24));
              final t = reduce ? (progress >= .5 ? 1.0 : 0.0) : progress;
              final away = currentDay.value != 0;
              final gap = studio
                  ? (away ? 58.0 : 0.0)
                  : _referenceSurface
                  ? 0.0
                  : (away ? 56.0 : 8.0);
              // Clear the two utility buttons before docking beside them.
              final x = Curves.easeOutCubic.transform(t);
              final rise = Curves.easeInCubic.transform(t);
              final docked = t > .73;
              return Positioned(
                right: 17 + (14 + 110 + gap + 6 - 17) * x,
                top: top + 12 + (head - 3) * (1 - rise),
                width: 55 - 7 * t,
                height: 74 - 26 * t,
                child: _DraftTicket(
                  this,
                  draft,
                  compact: docked,
                  key: ObjectKey(draft),
                ),
              );
            },
          ),
        if (prefs['tag'] != false)
          Positioned(
            top:
                top +
                (studio ? math.max(head - 31, 73) : math.max(head - 40, 57)),
            left: 12,
            width: 84,
            height: 116,
            child: AnimatedBuilder(
              animation: scroll,
              builder: (_, child) {
                final v = scroll.hasClients
                    ? unit((reach - scroll.offset) / 103)
                    : 1.0;
                return IgnorePointer(
                  ignoring: v < .9,
                  child: Opacity(opacity: v, child: child),
                );
              },
              child: _HangingTagHitRegion(
                child: _Tag(
                  key: tag,
                  onFlip: () {
                    press();
                    meter.mark('翻预算牌');
                  },
                  daily: prefs['tagDaily'] as bool? ?? !studio,
                  book: book,
                  hidden: hidden,
                  reduce: reduce,
                  edit: () => _classicBudget(weekly: weeklyFocus),
                  weekly: weeklyFocus,
                  limit: tagLimit,
                  spent: budgetIndex.sum(budgetSpan, 0),
                  prices: tagLimit == 0
                      ? stats
                            .forBook(book)
                            .coverage(const DaySpan(0, 0), flow: Flow.expense)
                      : budgetIndex.coverage(budgetSpan, flow: Flow.expense),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _printedDay(int index) {
    final date = dateAt(index);
    final label = context.english && index.abs() >= 2
        ? MaterialLocalizations.of(context).formatShortMonthDay(date)
        : index.abs() < 2
        ? dayName(index)
        : studio
        ? shortDate(date)
        : '${index.abs()} 天${index < 0 ? '前' : '后'}';
    final title = Column(
      key: ValueKey('ticket-heading-$index'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 39,
          child: fitText(
            context.uiLabel(label),
            type(
              index.abs() < 2
                  ? 34
                  : studio
                  ? 31
                  : 37,
              weight: studio ? strong : FontWeight.w900,
              height: 1.08,
            ),
            alignment: Alignment.centerLeft,
          ),
        ),
        const SizedBox(height: 2),
        SizedBox(
          height: 21,
          child: fitText(
            context.english
                ? context.ticketDate(date)
                : studio && index.abs() >= 2
                ? '${date.year} 年  ·  ${week(date)}'
                : '${week(date)}  ·  ${shortDate(date)}',
            type(15.3, height: 1.1, color: context.text.withValues(alpha: .79)),
            alignment: Alignment.centerLeft,
          ),
        ),
      ],
    );
    return reduce
        ? title
        : AnimatedSwitcher(
            duration: const Duration(milliseconds: 94),
            reverseDuration: const Duration(milliseconds: 78),
            switchInCurve: Curves.easeOutQuad,
            switchOutCurve: Curves.easeInQuad,
            // A flick can cross several ticks in 90 ms. Keep only
            // the last outgoing caption visible and accessible
            // text tied to the active day.
            layoutBuilder: (current, old) => Stack(
              alignment: Alignment.centerLeft,
              fit: StackFit.expand,
              children: [
                if (old.isNotEmpty) ExcludeSemantics(child: old.last),
                ?current,
              ],
            ),
            child: title,
          );
  }

  Widget classicHeading() {
    final surface = context.dark
        ? Colors.white.withValues(alpha: .08)
        : Colors.white.withValues(alpha: .86);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: RepaintBoundary(
            child: ValueListenableBuilder(
              valueListenable: currentDay,
              builder: (_, d, _) => studio
                  ? Semantics(
                      button: true,
                      child: GestureDetector(
                        key: const Key('ticket-date'),
                        behavior: HitTestBehavior.opaque,
                        onTap: pickDay,
                        onLongPress: () => settle(0),
                        child: _printedDay(d),
                      ),
                    )
                  : _printedDay(d),
            ),
          ),
        ),
        if (book.draft != null) const SizedBox(width: 54),
        if (!studio && !_referenceSurface) ...[
          if (book.draft == null)
            todayShortcut()
          else
            ValueListenableBuilder<int>(
              valueListenable: currentDay,
              builder: (_, day, _) =>
                  day == 0 ? const SizedBox.shrink() : todayShortcut(),
            ),
          const SizedBox(width: 8),
        ],
        if (studio)
          ValueListenableBuilder(
            valueListenable: currentDay,
            builder: (_, d, _) => d == 0
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ActionIcon(
                      Icons.today_outlined,
                      '回到今天',
                      () => settle(0, tactile: true),
                      key: const Key('today-ticket'),
                      extent: 50,
                      fill: surface,
                      size: 21,
                      raised: true,
                    ),
                  ),
          ),
        ActionIcon(
          Icons.smart_toy_outlined,
          '问助手',
          assistantPage,
          spokenLabel: '助手',
          glyph: Center(
            child: CustomPaint(
              size: const Size.square(22),
              painter: _DeskAssistant(context.text),
            ),
          ),
          extent: 50,
          raised: true,
          fill: surface,
          size: 21,
        ),
        const SizedBox(width: 10),
        KeyedSubtree(
          key: _referenceSurface ? null : const Key('dock-search'),
          child: ActionIcon(
            Icons.search_rounded,
            '搜索',
            searchPage,
            spokenLabel: '搜索，长按直达',
            extent: 50,
            raised: true,
            fill: surface,
            hold: favorite,
            size: 24,
          ),
        ),
      ],
    );
  }
}

// The extra hit area moves away with the first few pixels of a drag.
// Keep the expanded drawer below the heading without relaying out its list.
class _DrawerClip extends CustomClipper<RRect> {
  _DrawerClip(this.controller, this.margin) : super(reclip: controller);
  final ScrollController controller;
  final double margin;

  @override
  RRect getClip(Size size) {
    final y = controller.hasClients
        ? controller.offset.clamp(0.0, margin)
        : 0.0;
    final radius = Radius.circular(math.min(32.0, y));
    return RRect.fromRectAndCorners(
      Rect.fromLTRB(0, y, size.width, size.height),
      topLeft: radius,
      topRight: radius,
    );
  }

  @override
  bool shouldReclip(_DrawerClip old) =>
      controller != old.controller || margin != old.margin;
}

class _DrawerSnap extends ClampingScrollPhysics {
  const _DrawerSnap(this.reach, {super.parent});
  final double reach;
  @override
  _DrawerSnap applyTo(ScrollPhysics? ancestor) =>
      _DrawerSnap(reach, parent: buildParent(ancestor));
  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    final x = position.pixels;
    final end = math.min(reach, position.maxScrollExtent);
    if (x > .01 && x < end - .01) {
      final stop = velocity.abs() > 325
          ? (velocity > 0 ? end : 0.0)
          : (x >= end * .49 ? end : 0.0);
      return ScrollSpringSimulation(
        const SpringDescription(mass: 1, stiffness: 305, damping: 33),
        x,
        stop,
        velocity.clamp(-1600.0, 1600.0),
        tolerance: toleranceFor(position),
      );
    }
    return super.createBallisticSimulation(position, velocity);
  }
}

// The paper, the background and the date scale share the same frame clock.
// Cache the palette by day instead of resolving merchant styles every frame.
class _ReceiptLight {
  _ReceiptLight(
    this.motion,
    this.book,
    this.dark,
    this.reduce,
    this.roll,
    this.studio,
  );
  final bool studio;
  final ReceiptRoll roll;
  final Animation<double> motion;
  final LedgerBook book;
  final bool dark, reduce;
  final _palette = <int, _DayPigment>{};
  _DayPigment? _latest;
  double? _progress;

  _DayPigment _color(int day) {
    if (_palette.length > 38) {
      _palette.removeWhere((key, _) => (key - day).abs() > 10);
    }
    return _palette.putIfAbsent(day, () {
      final chosen = _featured(roll.items(day), book);
      if (studio) {
        final shade = chosen == null ? null : _entryStyle(book, chosen).$1;
        return _DayPigment.sky(shade, dark);
      }
      if (chosen == null) return _DayPigment.unprinted(dark);
      return _DayPigment.from(_entryStyle(book, chosen).$1, dark);
    });
  }

  _DayPigment get value {
    final cursor = roll.slotAt(motion.value);
    final t = reduce ? cursor.roundToDouble() : cursor;
    if (_progress == t) return _latest!;
    final start = t.floor();
    final x = t - start;
    _progress = t;
    final a = _color(roll.dayAt(start));
    if (x < .001) return _latest = a;
    final b = _color(roll.dayAt(start + 1));
    return _latest = _DayPigment.blend(a, b, x * x * (3 - 2 * x));
  }
}

class _DayPigment {
  const _DayPigment(
    this.top,
    this.middle,
    this.depth,
    this.bottom,
    this.side,
    this.wash,
    this.warmth, [
    this.blank = 0,
  ]);
  final Color top, middle, depth, bottom, side, wash;
  final double warmth, blank;

  // On a day with no ink there is no merchant colour to pick. Keep the
  // apricot reflection opposite the lavender corner as the page turns.
  // Ink colours reflect softly onto the sky, keeping the ruler on dark blue.
  factory _DayPigment.sky(Color? pigment, bool dark) {
    final ink = pigment ?? const Color(0xff70a5df);
    return _DayPigment(
      dark ? const Color(0xff101b2a) : const Color(0xfff2f7fc),
      mix(
        dark ? const Color(0xff284668) : const Color(0xffb8d6f1),
        ink,
        dark ? .105 : .14,
      ),
      mix(dark ? const Color(0xff163056) : const Color(0xff517ba9), ink, .095),
      dark ? const Color(0xff0f1e35) : const Color(0xff244064),
      mix(const Color(0xff78bbf3), ink, .42),
      mix(dark ? const Color(0xff426597) : const Color(0xffffe3cf), ink, .29),
      .43,
    );
  }

  factory _DayPigment.unprinted(bool dark) => dark
      ? const _DayPigment(
          Color(0xff121018),
          Color(0xff32273d),
          Color(0xff292239),
          Color(0xff0c0a12),
          Color(0xff483e68),
          Color(0xff8a473e),
          1,
          1,
        )
      : const _DayPigment(
          Color(0xfffff0e7),
          Color(0xff705c76),
          Color(0xff312740),
          Color(0xff1b1425),
          Color(0xff50416d),
          Color(0xffff986c),
          1,
          1,
        );

  factory _DayPigment.from(Color ink, bool dark) {
    final hsv = HSVColor.fromColor(ink);
    final muted = hsv.saturation < .27 || hsv.value < .16;
    if (muted && !dark) {
      return const _DayPigment(
        Color(0xffeff1f4),
        Color(0xff54565a),
        Color(0xff414245),
        Color(0xff171819),
        Color(0xffbac5d6),
        Color(0xff394355),
        0,
      );
    }
    final accent = muted ? const Color(0xff45474d) : ink;
    final warm = dark
        ? const Color(0xff0d0c10)
        : muted
        ? const Color(0xfff3f4f6)
        : mix(Colors.white, ink, .095);
    final shade = dark
        ? const Color(0xff060708)
        : mix(const Color(0xff101013), accent, muted ? .055 : .16);
    final side = muted ? const Color(0xffb1bed6) : accent;
    final wash = muted
        ? const Color(0xffa89ea2)
        : hsv
              .withHue((hsv.hue + 268) % 360)
              .withValue(.49)
              .withSaturation(.46)
              .toColor();
    return _DayPigment(
      warm,
      mix(warm, accent, dark ? .26 : .70),
      mix(shade, accent, .47),
      shade,
      side,
      wash,
      muted ? 0 : 1,
    );
  }

  factory _DayPigment.blend(_DayPigment a, _DayPigment b, double t) =>
      _DayPigment(
        mix(a.top, b.top, t),
        mix(a.middle, b.middle, t),
        mix(a.depth, b.depth, t),
        mix(a.bottom, b.bottom, t),
        mix(a.side, b.side, t),
        mix(a.wash, b.wash, t),
        a.warmth + (b.warmth - a.warmth) * t,
        a.blank + (b.blank - a.blank) * t,
      );
}

class _Swatch extends CustomPainter {
  _Swatch(this.light) : super(repaint: light.motion);
  final _ReceiptLight light;
  @override
  void paint(Canvas c, Size size) {
    final rect = Offset.zero & size;
    final tone = light.value;
    final dark = light.dark;
    final v = tone.warmth;
    final grey = dark ? 0.0 : 1 - v;
    final blank = dark ? 0.0 : tone.blank;
    final paint = Paint();
    paint.shader = ui.Gradient.linear(
      rect.topCenter,
      rect.bottomCenter,
      [tone.top, tone.top, tone.middle, tone.depth, tone.bottom, tone.bottom],
      [
        0,
        .24 - .015 * grey - .086 * blank,
        .53 - .06 * grey - .146 * blank,
        .68 - .04 * grey - .039 * blank,
        .895 - .078 * grey - .041 * blank,
        1,
      ],
    );
    c.drawRect(rect, paint);
    void glow(
      double x,
      double y,
      Color color,
      double alpha,
      double radius, {
      double spread = 0,
    }) {
      if (alpha < .001) return;
      final center = Offset(x * size.width, y * size.height);
      final reach = radius * size.width;
      paint.shader = ui.Gradient.radial(
        center,
        reach,
        [
          color.withValues(alpha: alpha),
          color.withValues(alpha: alpha * (.47 + .334 * spread)),
          color.withValues(alpha: 0),
        ],
        const [0, .47, 1],
      );
      // Neither large transparent corners nor the lower drawer need a
      // full-screen radial gradient on every pointer move.
      c.drawRect(
        rect.intersect(Rect.fromCircle(center: center, radius: reach)),
        paint,
      );
    }

    glow(
      .84 + .15 * v + .11 * grey,
      .46 + .02 * v + .08 * grey - .026 * blank,
      tone.side,
      dark ? .14 + .41 * v : .35 + .31 * v + .126 * blank,
      .55 + .08 * v - .055 * blank,
    );
    glow(
      .32 - .28 * v + .63 * grey + .046 * tone.blank,
      .625 + .025 * v - .36 * grey - .253 * tone.blank + .006 * blank,
      tone.wash,
      dark ? .12 + .70 * v : .19 + .63 * v + .17 * grey + .088 * blank,
      .56 + .06 * v - .12 * grey + .094 * tone.blank - .207 * blank,
      spread: blank,
    );
    glow(
      .03,
      .231 - .185 * tone.blank,
      dark ? Colors.black : const Color(0xffffebdc),
      .88 * v - .456 * blank,
      .66 - .286 * blank,
    );
    if (!dark && tone.blank > 0) {
      glow(.96, .09, const Color(0xffcfbfe4), .66 * tone.blank, .48);
    }
  }

  @override
  bool shouldRepaint(_Swatch old) => old.light != light;
}

class _SummaryLight extends CustomPainter {
  _SummaryLight(this.light, this.scroll, this.reach)
    : super(repaint: Listenable.merge([light.motion, scroll]));
  final _ReceiptLight light;
  final ScrollController scroll;
  final double reach;
  @override
  void paint(Canvas c, Size size) {
    final v = scroll.hasClients ? unit(scroll.offset / reach) : 0.0;
    final tone = light.value;
    final stamp = light.dark ? .0 : tone.blank * .115;
    final strength = v * (.022 + .053 * tone.warmth) + stamp;
    if (strength <= .001) return;
    final rect = Offset.zero & size;
    final shader = ui.Gradient.linear(
      rect.topLeft,
      Offset(rect.width * (1 - tone.blank), rect.height),
      [
        (tone.blank > 0
                ? mix(tone.side, const Color(0xffffae5d), tone.blank)
                : tone.side)
            .withValues(alpha: strength),
        (tone.blank > 0
                ? mix(tone.side, const Color(0xffffae5d), tone.blank)
                : tone.side)
            .withValues(alpha: strength * (.4 + .25 * tone.blank)),
        tone.side.withValues(alpha: 0),
      ],
      const [0, .31, .91],
    );
    c.drawRRect(
      const BorderRadius.vertical(top: Radius.circular(32)).toRRect(rect),
      Paint()..shader = shader,
    );
  }

  @override
  bool shouldRepaint(_SummaryLight old) =>
      old.light != light || old.reach != reach;
}

// A small ink line illustration remains legible beside the add control.
class _DeskAssistant extends CustomPainter {
  const _DeskAssistant(this.ink);
  final Color ink;
  @override
  void paint(Canvas c, Size size) {
    c.save();
    c.scale(size.width / 24, size.height / 24);
    final pen = Paint()
      ..isAntiAlias = true
      ..color = ink
      ..strokeWidth = 1.9
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    c.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(5, 4.7, 14, 9.7),
        const Radius.circular(3.2),
      ),
      pen,
    );
    final outline = Path()
      ..moveTo(12, 4.7)
      ..lineTo(12, 2.3)
      ..moveTo(8.5, 14.5)
      ..lineTo(8.5, 19.1)
      ..lineTo(15.5, 19.1)
      ..lineTo(15.5, 14.5)
      ..moveTo(5, 17.9)
      ..lineTo(8.5, 16.6)
      ..moveTo(15.5, 16.6)
      ..lineTo(19, 17.9)
      ..moveTo(9.5, 19.3)
      ..lineTo(9.5, 22)
      ..moveTo(14.5, 19.3)
      ..lineTo(14.5, 22);
    c.drawPath(outline, pen);
    pen.style = PaintingStyle.fill;
    c.drawCircle(const Offset(9.5, 9.5), 1.1, pen);
    c.drawCircle(const Offset(14.5, 9.5), 1.1, pen);
    c.drawCircle(const Offset(12, 2.2), 1.5, pen);
    c.restore();
  }

  @override
  bool shouldRepaint(_DeskAssistant old) => old.ink != ink;
}
