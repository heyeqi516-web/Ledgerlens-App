part of 'main.dart';

/// The centre slot is a command. It can be tapped but never selected by
/// a drag, including a gesture starting or ending directly over the plus.
class _Dock extends StatefulWidget {
  const _Dock({
    super.key,
    required this.index,
    required this.style,
    required this.labels,
    required this.onHold,
    this.voice,
    required this.onSearch,
    this.press,
    this.preview = false,
    this.centered = false,
    required this.reduce,
    required this.tick,
    required this.choose,
  });
  final int index;
  final _Finish style;
  final bool labels, preview, centered;
  final VoidCallback onHold, onSearch;
  final _OverviewState? voice;
  final bool reduce;
  final VoidCallback tick;
  final VoidCallback? press;
  final ValueChanged<int> choose;
  @override
  State<_Dock> createState() => _DockState();
}

class _DockState extends State<_Dock> with TickerProviderStateMixin {
  late final cursor = AnimationController.unbounded(
    vsync: this,
    value: slot(widget.index).toDouble(),
  );
  late final touch = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 155),
  );
  late final motion = Listenable.merge([cursor, touch]);
  late final pulses = {
    for (final i in tabs)
      i: AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 420),
        value: 1,
      ),
  };
  void animateGlyph(int i) {
    if (widget.reduce || !widget.centered || widget.preview || i == 2) return;
    pulses[i]?.forward(from: 0);
  }

  // Only the two separate glass capsules share a backdrop. The settings
  // preview and other docks always have their own sampling group.
  late final glassBackdrop = BackdropKey();
  static const tabs = [0, 1, 3, 4];
  static const names = ['概览', '日历', '记一笔', '报告', '钱包'];
  bool get split => !widget.centered && widget.style != _Finish.plain;
  int slot(int i) => split ? tabs.indexOf(i) : i;
  int? hover;
  int? destination;
  int? _pressed;
  double origin = 0, shift = 0, _dragLight = 0;

  void _release(PointerEvent event) {
    if (_pressed != event.pointer) return;
    _pressed = null;
    if (hover == null) touch.reverse();
  }

  @override
  void dispose() {
    for (final p in pulses.values) {
      p.dispose();
    }
    cursor.dispose();
    touch.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_Dock old) {
    super.didUpdateWidget(old);
    if (widget.reduce && !old.reduce) {
      for (final p in pulses.values) {
        if (p.isAnimating) p.value = 1;
      }
    }
    if (widget.style != old.style || widget.centered != old.centered) {
      hover = null;
      destination = null;
      _pressed = null;
      cursor.value = slot(widget.index).toDouble();
      touch.value = 0;
    } else if (widget.index != old.index || widget.reduce != old.reduce) {
      settle(widget.index);
      if (old.index != widget.index) animateGlyph(widget.index);
    }
  }

  void settle(int i, [double speed = 0]) {
    hover = null;
    if (widget.reduce) {
      destination = null;
      touch.value = 0;
      cursor.value = slot(i).toDouble();
      return;
    }
    // A drag commits the tab before the parent's next build. Don't start a
    // second, zero-velocity spring when the same selection comes back down.
    if (destination == i && cursor.isAnimating) return;
    touch.reverse();
    destination = i;
    if (cursor.value == slot(i)) {
      cursor.stop();
      return;
    }
    cursor.animateWith(
      SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 415, damping: 34),
        cursor.value,
        slot(i).toDouble(),
        speed.clamp(-7, 7),
        snapToEnd: true,
      ),
    );
  }

  int nearest(double x) {
    if (split) return tabs[x.round().clamp(0, 3)];
    if ((x - 2).abs() < .03) return shift < 0 ? 1 : 3;
    return tabs.reduce((a, b) => (x - a).abs() <= (x - b).abs() ? a : b);
  }

  void move(double x) {
    destination = null;
    cursor.value = x.clamp(0.0, split ? 3.0 : 4.0);
    final value = nearest(cursor.value);
    if (value != hover) {
      if (hover != null) {
        final old = slot(hover!).toDouble(), target = slot(value).toDouble();
        if ((cursor.value - (old + target) / 2).abs() < .055) return;
      }
      hover = value;
      widget.tick();
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = context.dark, fiber = widget.style.textured;
    final grass = context.classic && widget.style == _Finish.meadow;
    final fill = dark ? const Color(0xff302f34) : const Color(0xfffffdf9);
    final active = widget.centered
        ? (dark ? const Color(0xffacd7ff) : const Color(0xff004fae))
        : fiber
        ? const Color(0xffffe595)
        : split
        ? (dark ? const Color(0xff99c7ff) : const Color(0xff125eb6))
        : (dark ? const Color(0xffff997f) : const Color(0xffc33e29));
    final inactive = widget.centered
        ? (dark ? const Color(0xfff1f5fa) : const Color(0xff223045))
        : fiber
        ? const Color(0xfff8f8ef)
        : dark
        ? const Color(0xffd5d1cf)
        : const Color(0xff514e53);
    final slots = split ? tabs : const [0, 1, 2, 3, 4];
    final height = widget.centered && !widget.labels && !widget.preview
        ? 63.0
        : widget.preview
        ? 56.0
        : context.classic
        ? 64.0
        : 65.0;
    final inset = widget.preview
        ? 7.0
        : split
        ? context.classic
              ? 21.0
              : 17.0
        : 20.0;
    final parent = widget.preview ? 'sample' : 'tab';
    final backdrop = widget.style == _Finish.glass ? glassBackdrop : null;
    double direction() => widget.reduce
        ? 0.0
        : hover != null
        ? _dragLight * ease(touch.value)
        : (cursor.velocity / 22).clamp(-1.0, 1.0);
    final visuals = (
      direction: direction,
      labels: widget.labels,
      cursor: cursor,
      touch: touch,
      motion: motion,
      count: slots.length,
      grass: grass,
      classic: context.classic && !widget.centered,
      reduce: widget.reduce,
      active: active,
      inactive: inactive,
    );
    return SafeArea(
      top: false,
      minimum: EdgeInsets.only(
        bottom: widget.preview
            ? 6
            : context.classic
            ? 5
            : 10,
      ),
      child: Center(
        child: Container(
          height: height,
          constraints: const BoxConstraints(maxWidth: 388),
          margin: EdgeInsets.fromLTRB(inset, 12, inset, 5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _DockSurface(
                  widget.style,
                  backdrop: backdrop,
                  visuals: visuals,
                  inset: widget.preview ? 4 : 6,
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: widget.preview ? 4 : 6,
                    ),
                    child: RepaintBoundary(
                      child: LayoutBuilder(
                        builder: (ctx, box) {
                          final step = box.maxWidth / slots.length;
                          Widget icon(int i) {
                            final position = slot(i);
                            final voice = i == 2 && !widget.preview
                                ? widget.voice
                                : null;
                            Widget bind(Widget child) => voice == null
                                ? child
                                : _PressToSpeak(
                                    owner: voice,
                                    onText: (text) =>
                                        voice.quickVoice(transcript: text),
                                    onAccessible: () => voice.quickVoice(),
                                    child: child,
                                  );
                            Widget label() => fitText(
                              ctx.uiLabel(names[i]),
                              type(
                                11.5,
                                weight: strong,
                                color: visuals.color(visuals.amount(position)),
                              ),
                            );
                            return Expanded(
                              child: Semantics(
                                label: widget.labels && i != 2
                                    ? null
                                    : ctx.uiLabel(names[i]),
                                button: true,
                                selected: i == widget.index,
                                child: bind(
                                  GestureDetector(
                                    key: Key('$parent-$i'),
                                    behavior: HitTestBehavior.opaque,
                                    onLongPress:
                                        i == 2 &&
                                            voice == null &&
                                            widget.centered &&
                                            !widget.preview
                                        ? () {
                                            widget.press?.call();
                                            widget.onHold();
                                          }
                                        : null,
                                    onTap: () {
                                      widget.press?.call();
                                      if (i == widget.index) animateGlyph(i);
                                      widget.choose(i);
                                    },
                                    child: i == 2
                                        ? Center(
                                            child: _AddButton(
                                              size: math.min(48, step - 3),
                                              centered: widget.centered,
                                              glass:
                                                  widget.style ==
                                                      _Finish.glass &&
                                                  widget.centered,
                                              reduced: widget.reduce,
                                              fill: fill,
                                            ),
                                          )
                                        : CustomPaint(
                                            painter: _GlyphPaint(
                                              i,
                                              position,
                                              widget.labels,
                                              visuals,
                                              pulses[i]!,
                                            ),
                                            child: Center(
                                              child: Column(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  const SizedBox.square(
                                                    dimension: 25,
                                                  ),
                                                  if (widget.labels) ...[
                                                    const SizedBox(height: 2),
                                                    SizedBox(
                                                      height: 13,
                                                      child: grass
                                                          ? label()
                                                          : AnimatedBuilder(
                                                              animation: cursor,
                                                              builder: (_, _) =>
                                                                  label(),
                                                            ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                            ),
                                          ),
                                  ),
                                ),
                              ),
                            );
                          }

                          Widget light(double lift, double speed) {
                            final key = Key(
                              widget.preview ? 'sample-lens' : 'dock-lens',
                            );
                            if (widget.style == _Finish.glass) {
                              return SizedBox(
                                width: step - 2,
                                height: height - (widget.labels ? 11 : 16),
                                child: _GlassSelection(
                                  dockKey: key,
                                  dark: dark,
                                  fill: mix(fill, active, dark ? .18 : .135),
                                  lift: lift,
                                  direction: visuals.direction(),
                                ),
                              );
                            }
                            final stretch = speed.abs();
                            final lens = grass
                                ? math.max(step, height) + 4 * lift
                                : step - 2 + 6 * lift + step * .21 * stretch;
                            return SizedBox(
                              width: lens,
                              height: grass
                                  ? height
                                  : height -
                                        (widget.labels ? 11 : 16) +
                                        4 * lift -
                                        3 * stretch,
                              child: DecoratedBox(
                                key: key,
                                decoration: grass
                                    ? _sunlight(lift)
                                    : BoxDecoration(
                                        borderRadius: BorderRadius.circular(34),
                                        border: Border.all(
                                          width: .8,
                                          color: Colors.white.withValues(
                                            alpha: fiber
                                                ? .02 + lift * .22
                                                : dark
                                                ? .1 + lift * .15
                                                : .65,
                                          ),
                                        ),
                                        gradient: LinearGradient(
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                          colors: fiber
                                              ? [
                                                  Colors.black.withValues(
                                                    alpha: .06 + lift * .16,
                                                  ),
                                                  Colors.white.withValues(
                                                    alpha: .015 + lift * .13,
                                                  ),
                                                ]
                                              : split && !widget.centered
                                              ? [
                                                  Colors.white.withValues(
                                                    alpha: dark ? .07 : .46,
                                                  ),
                                                  active.withValues(
                                                    alpha: .105 + lift * .08,
                                                  ),
                                                ]
                                              : [
                                                  mix(
                                                    fill,
                                                    active,
                                                    .115 + lift * .05,
                                                  ),
                                                  mix(
                                                    fill,
                                                    active,
                                                    .18 + lift * .08,
                                                  ),
                                                ],
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color:
                                                (fiber ? Colors.black : active)
                                                    .withValues(
                                                      alpha: .055 + lift * .11,
                                                    ),
                                            offset: const Offset(0, 2),
                                            blurRadius: 10,
                                          ),
                                        ],
                                      ),
                              ),
                            );
                          }

                          // Translation leaves the layout of the tab row intact. The
                          // radial light changes shape only when the finger lifts.
                          Widget place(BuildContext _, Widget? child) =>
                              Transform.translate(
                                offset: Offset(
                                  (visuals.x + .5 - slots.length / 2) * step,
                                  0,
                                ),
                                child: child,
                              );

                          return Listener(
                            onPointerDown: (event) {
                              if (widget.style != _Finish.glass ||
                                  widget.reduce ||
                                  _pressed != null) {
                                return;
                              }
                              final at = (event.localPosition.dx / step)
                                  .floor();
                              if (at != slot(widget.index)) return;
                              _pressed = event.pointer;
                              touch.forward();
                            },
                            onPointerUp: _release,
                            onPointerCancel: _release,
                            child: GestureDetector(
                              key: Key(widget.preview ? 'demo-dock' : 'dock'),
                              behavior: HitTestBehavior.opaque,
                              dragStartBehavior: DragStartBehavior.down,
                              onHorizontalDragStart: (d) {
                                widget.press?.call();
                                hover = widget.index;
                                origin = d.localPosition.dx;
                                shift = 0;
                                _dragLight = 0;
                                if (!widget.reduce) touch.forward();
                                move(origin / step - .5);
                              },
                              onHorizontalDragUpdate: (d) {
                                shift = d.localPosition.dx - origin;
                                if (widget.style == _Finish.glass &&
                                    !widget.reduce) {
                                  _dragLight =
                                      .55 * _dragLight +
                                      .45 *
                                          (d.delta.dx / (step * .105)).clamp(
                                            -1.0,
                                            1.0,
                                          );
                                }
                                move(d.localPosition.dx / step - .5);
                              },
                              onHorizontalDragEnd: (d) {
                                if (hover == null) return;
                                final v = d.velocity.pixelsPerSecond.dx / step;
                                var i = nearest(
                                  cursor.value + v.clamp(-6, 6) * .047,
                                );
                                // Only a short flick starting on the selected
                                // tab may advance implicitly. A long scrub that
                                // ends on the selected tab stays there.
                                if (i == widget.index &&
                                    (origin / step - .5 - slot(i)).abs() <=
                                        .5 &&
                                    (shift.abs() > step * .34 || v.abs() > 5)) {
                                  final at = tabs.indexOf(i);
                                  final sign = shift.abs() > step * .34
                                      ? shift.sign
                                      : v.sign;
                                  i = tabs[(at + sign.toInt()).clamp(0, 3)];
                                }
                                settle(i, v);
                                if (i != widget.index) widget.choose(i);
                              },
                              onHorizontalDragCancel: () {
                                if (hover != null) settle(widget.index);
                              },
                              child: Stack(
                                clipBehavior: Clip.none,
                                alignment: Alignment.center,
                                children: [
                                  Positioned.fill(
                                    child: Center(
                                      child: grass
                                          ? AnimatedBuilder(
                                              animation: touch,
                                              builder: (_, _) =>
                                                  AnimatedBuilder(
                                                    animation: cursor,
                                                    builder: place,
                                                    child: light(
                                                      visuals.lift,
                                                      0,
                                                    ),
                                                  ),
                                            )
                                          : AnimatedBuilder(
                                              animation: motion,
                                              builder: (context, _) => place(
                                                context,
                                                light(
                                                  visuals.lift,
                                                  widget.reduce
                                                      ? 0
                                                      : (cursor.velocity / 22)
                                                            .clamp(-1.0, 1.0),
                                                ),
                                              ),
                                            ),
                                    ),
                                  ),
                                  Row(
                                    children: [for (final i in slots) icon(i)],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
              if (split) ...[
                SizedBox(
                  width: widget.preview
                      ? 8
                      : context.classic
                      ? 9
                      : 12,
                ),
                SizedBox(
                  width: height,
                  child: _DockSurface(
                    widget.style,
                    backdrop: backdrop,
                    visuals: widget.style == _Finish.glass ? visuals : null,
                    child: Semantics(
                      button: true,
                      label: '搜索',
                      child: GestureDetector(
                        key: Key(
                          widget.preview ? 'sample-search' : 'dock-search',
                        ),
                        onTap: widget.onSearch,
                        onLongPress: widget.onHold,
                        behavior: HitTestBehavior.opaque,
                        child: Padding(
                          padding: EdgeInsets.only(left: grass ? 4 : 0),
                          child: Icon(
                            Icons.search_rounded,
                            size: grass
                                ? (widget.preview ? 33 : 38)
                                : (widget.preview ? 26 : 30),
                            color: fiber ? Colors.white : context.text,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // A pool of light follows the existing cursor. Keep the texture below it
  // intact and let the gradient fade before it reaches the button edge.
  BoxDecoration _sunlight(double lift) {
    const sun = Color(0xffc7ef50);
    return BoxDecoration(
      gradient: RadialGradient(
        radius: .50,
        colors: [
          sun.withValues(alpha: .405 + .09 * lift),
          sun.withValues(alpha: .302 + .08 * lift),
          sun.withValues(alpha: .128 + .04 * lift),
          sun.withValues(alpha: 0),
        ],
        stops: const [0, .36, .68, 1],
      ),
    );
  }
}

// Paint-time inputs shared by the lens and glyphs. A cursor tick does not
// rebuild any gestures or semantics. Only non-grass text changes colour.
typedef _DockVisuals = ({
  double Function() direction,
  bool labels,
  AnimationController cursor,
  AnimationController touch,
  Listenable motion,
  int count,
  bool grass,
  bool classic,
  bool reduce,
  Color active,
  Color inactive,
});

extension on _DockVisuals {
  double get x => cursor.value.clamp(-.045, count - .955);
  double get lift => reduce ? 0 : ease(touch.value);
  double amount(int position) => unit(1 - (x - position).abs());
  Color color(double amount) =>
      grass ? const Color(0xfffffff6) : mix(inactive, active, amount);
}

class _GlyphPaint extends CustomPainter {
  _GlyphPaint(this.slot, this.position, this.labels, this.visuals, this.pulse)
    : super(repaint: Listenable.merge([visuals.motion, pulse]));
  final Animation<double> pulse;
  final int slot, position;
  final bool labels;
  final _DockVisuals visuals;

  @override
  void paint(Canvas c, Size size) {
    final t = visuals.amount(position);
    final scale =
        (visuals.grass
            ? 1.17
            : visuals.classic
            ? 1.115
            : 1) +
        t * (.055 + visuals.lift * .086);
    // Same 25 dp glyph and scale origin as the centred icon. The caption
    // occupies 13 dp with a 2 dp gap, so it shifts the icon up by 7.5 dp.
    final origin = visuals.grass ? 7.0 : 0.0;
    c.save();
    c.translate(size.width / 2, size.height / 2 - (labels ? 7.5 : 0) + origin);
    c.scale(scale);
    c.translate(-12.5, -12.5 - origin);
    drawGlyph(c, visuals.color(t), t);
    c.restore();
  }

  void drawGlyph(Canvas c, Color color, double t) {
    final phase = visuals.reduce ? 1.0 : pulse.value;
    final bend = phase < .36
        ? Curves.easeOutCubic.transform(phase / .36)
        : 1 - Curves.easeInOutCubic.transform((phase - .36) / .64);
    final classic = visuals.classic;
    final grass = visuals.grass;
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color
      ..strokeWidth = 2.16;
    final ink = Paint()..color = color;
    final tint = Paint()..color = color.withValues(alpha: t * .15);
    void line(double x, double y, double a, double b) =>
        c.drawLine(Offset(x, y), Offset(a, b), pen);
    void box(double x, double y, double w, double h, double r) {
      final area = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, w, h),
        Radius.circular(r),
      );
      c.drawRRect(area, tint);
      c.drawRRect(area, pen);
    }

    if (classic) {
      pen.strokeWidth = 2.45;
      final accent = grass ? mix(color, const Color(0xffffda68), t) : color;
      switch (slot) {
        case 0:
          pen.color = accent;
          box(3, 3.35, 6.8, 6.8, 1.45);
          pen.color = color;
          box(3, 14.95, 6.8, 6.8, 1.45);
          line(14.2, 4.1, 22, 4.1);
          line(14.2, 9.6, 18.7, 9.6);
          line(14.2, 15.55, 22, 15.55);
          line(14.2, 20.95, 18.7, 20.95);
          return;
        case 1:
          box(2.8, 4.5, 19.4, 17.8, 3.5);
          line(8, 2.55, 8, 6.7);
          line(17, 2.55, 17, 6.7);
          line(3.4, 9.7, 21.7, 9.7);
          pen.color = accent;
          for (final x in [8.2, 12.5, 16.8]) {
            line(x, 13.28, x, 18.55);
          }
          return;
        case 3:
          box(2.6, 11.4, 6.62, 10.15, 1.8);
          pen.color = accent;
          box(9.22, 3.2, 6.61, 18.35, 1.8);
          pen.color = color;
          box(15.83, 8.1, 6.62, 13.45, 1.8);
          line(2.25, 21.55, 22.8, 21.55);
          return;
        case 4:
          c.drawPath(
            Path()
              ..moveTo(17.5, 7.65)
              ..lineTo(17.5, 5.1)
              ..quadraticBezierTo(17.5, 2.7, 15, 2.7)
              ..lineTo(5.6, 2.7)
              ..quadraticBezierTo(2.8, 2.7, 2.8, 5.6)
              ..lineTo(2.8, 18.8)
              ..quadraticBezierTo(2.8, 21.5, 5.65, 21.5)
              ..lineTo(18.3, 21.5)
              ..quadraticBezierTo(21.1, 21.5, 21.1, 18.6)
              ..lineTo(21.1, 10.35)
              ..quadraticBezierTo(21.1, 7.65, 18.2, 7.65)
              ..lineTo(5.6, 7.65)
              ..quadraticBezierTo(2.8, 7.65, 2.8, 5.1),
            pen,
          );
          pen.color = accent;
          box(14.6, 12, 7.65, 5.2, 2.4);
          return;
      }
    }
    switch (slot) {
      case 0:
        c.translate(0, -1.7 * bend);
        c.translate(12.5, 20);
        c.scale(1 - .065 * bend, 1 + .08 * bend);
        c.translate(-12.5, -20);
        final path = Path()
          ..moveTo(3.4, 11.8)
          ..quadraticBezierTo(3.4, 10.1, 4.7, 9)
          ..lineTo(10.6, 3.9)
          ..quadraticBezierTo(12.5, 2.3, 14.4, 3.9)
          ..lineTo(20.3, 9)
          ..quadraticBezierTo(21.6, 10.1, 21.6, 11.8)
          ..lineTo(21.25, 18.6)
          ..quadraticBezierTo(21.1, 21.65, 18.1, 21.65)
          ..lineTo(6.9, 21.65)
          ..quadraticBezierTo(3.9, 21.65, 3.75, 18.6)
          ..close();
        c.drawPath(path, tint);
        c.drawPath(path, pen);
        line(10, 17.2, 15, 17.2);
      case 1:
        box(3.3, 4.65, 18.4, 17, 4.5);
        line(8, 2.9, 8, 6.6);
        line(17, 2.9, 17, 6.6);
        line(3.8, 9.4, 21.2, 9.4);
        c.translate(0, -1.25 * bend);
        for (final p in [
          const Offset(8.45, 13.2),
          const Offset(12.5, 13.2),
          const Offset(16.55, 13.2),
          const Offset(8.45, 17.3),
          const Offset(12.5, 17.3),
        ]) {
          c.drawCircle(p, 1, ink);
        }
      case 3:
        final sector = Path()
          ..moveTo(14.5, 10.5)
          ..lineTo(14.5, 2.8)
          ..arcToPoint(
            const Offset(22.2, 10.5),
            radius: const Radius.circular(7.7),
          )
          ..close();
        c.save();
        c.translate(12.5 + 1.45 * bend, 12.5 - 1.6 * bend);
        c.rotate(.20 * bend);
        c.translate(-12.5, -12.5);
        c.drawPath(sector, ink);
        c.restore();
        c.translate(12.5, 12.5);
        c.rotate(-.14 * bend);
        c.translate(-12.5, -12.5);
        final disk = Path()
          ..moveTo(10.6, 5.1)
          ..arcToPoint(
            const Offset(19.9, 14.4),
            radius: const Radius.circular(8.41),
            largeArc: true,
            clockwise: false,
          )
          ..lineTo(10.6, 14.4)
          ..close();
        c.drawPath(disk, tint);
        c.drawPath(disk, pen);
      case 4:
        c.translate(0, 1.25 * bend);
        c.save();
        c.translate(3.8, 8.2);
        c.rotate(-.25 * bend);
        c.translate(-3.8, -8.2);
        c.drawPath(
          Path()
            ..moveTo(3.8, 8.2)
            ..quadraticBezierTo(4.6, 6.2, 7, 5.5)
            ..lineTo(15.8, 3)
            ..quadraticBezierTo(19, 2.2, 19.25, 6.7),
          pen,
        );
        c.restore();
        box(2.8, 6.7, 19.4, 14.3, 4);
        c.translate(1.9 * bend, 0);
        c.drawPath(
          Path()
            ..moveTo(21.8, 11.1)
            ..lineTo(16.9, 11.1)
            ..arcToPoint(
              const Offset(16.9, 16.7),
              radius: const Radius.circular(2.8),
              clockwise: false,
            )
            ..lineTo(21.8, 16.7),
          pen,
        );
        c.drawCircle(const Offset(17.5, 13.9), .9, ink);
    }
  }

  @override
  bool shouldRepaint(_GlyphPaint old) =>
      slot != old.slot ||
      position != old.position ||
      labels != old.labels ||
      visuals != old.visuals;
}
