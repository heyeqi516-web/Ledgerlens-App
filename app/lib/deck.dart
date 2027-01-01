part of 'main.dart';

class _Face extends StatelessWidget {
  const _Face({
    required this.day,
    required this.items,
    this.book,
    this.inkOnly = false,
    required this.hidden,
    super.key,
  });
  final int day;
  final Entries items;
  final LedgerBook? book;
  final bool inkOnly;
  final bool hidden;
  @override
  Widget build(BuildContext context) {
    if (context.classic && book != null) {
      return _ClassicFace(book!, day, items, hidden, inkOnly);
    }
    final actual = items.actual;
    final pending = items.isNotEmpty && actual.isEmpty;
    final rows = pending ? items : actual;
    final empty = rows.isEmpty;
    final expense = actual.sum(Flow.expense), income = actual.sum(Flow.income);
    final plus = income > 0 && expense == 0;
    final caption = empty
        ? '暂无记录'
        : rows.length == 1
        ? rows.first.title
        : '${rows.first.title} 等 ${rows.length} 笔';
    final date = dateAt(day);
    final subtitle =
        '${shortDate(date)}   ${rows.length == 1 ? rows.first.time : week(date)}';
    final single = rows.length == 1 ? rows.first : null;
    final neutral = !empty && !pending && rows.every((e) => !e.counts);
    final amount = single != null
        ? (single.isRefund ? single.raw : single.raw.abs())
        : neutral
        ? rows.fold<int>(0, (n, e) => n + e.fen.abs())
        : pending
        ? rows.sum(Flow.planned)
        : plus
        ? income
        : expense;
    final label = neutral
        ? (single?.category ?? '账户变动')
        : pending
        ? single?.category ?? '计划金额'
        : plus
        ? '收入'
        : income > 0 && !hidden
        ? '支出  ·  收入 +${book?.showTotal(income, compact: true) ?? cash(income, "CNY")}'
        : '支出';
    return RepaintBoundary(
      child: CustomPaint(
        painter: inkOnly ? null : _StockPainter(context.surface, front: true),
        child: FittedBox(
          fit: BoxFit.contain,
          child: SizedBox(
            width: 176,
            height: 256,
            child: Stack(
              alignment: Alignment.topCenter,
              children: [
                Positioned(
                  top: 20,
                  left: 24,
                  right: 24,
                  height: 75,
                  child: Center(
                    child: empty
                        ? Icon(
                            Icons.receipt_long_outlined,
                            size: 43,
                            color: context.secondary,
                          )
                        : SizedBox(
                            width: 104,
                            height: 74,
                            child: Stack(
                              alignment: Alignment.center,
                              clipBehavior: Clip.none,
                              children: [
                                for (
                                  int i = math.min(3, rows.length) - 1;
                                  i >= 0;
                                  i--
                                )
                                  Transform.translate(
                                    offset: Offset(3.5 - i * 7, 4 - i * 3.5),
                                    child: Transform.rotate(
                                      angle: i == 0 ? 0 : -.14 * i,
                                      child: book == null
                                          ? Medallion(rows[i].kind, size: 62)
                                          : _EntryIcon(
                                              book!,
                                              rows[i],
                                              medallion: true,
                                              stacked: true,
                                              behind: i > 0,
                                              size: 62,
                                            ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                  ),
                ),
                Positioned(
                  top: 102,
                  height: 25,
                  left: 11,
                  right: 11,
                  child: fitText(
                    caption,
                    type(17, weight: semibold, spacing: .08),
                  ),
                ),
                Positioned(
                  top: 129,
                  height: 19,
                  left: 12,
                  right: 12,
                  child: fitText(subtitle, type(13, color: context.secondary)),
                ),
                if (empty)
                  Positioned(
                    top: 190,
                    left: 30,
                    right: 30,
                    height: 37,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: context.text,
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: Center(
                        child: fitText(
                          '＋ 记一笔',
                          type(15, color: context.surface, weight: strong),
                        ),
                      ),
                    ),
                  )
                else ...[
                  Positioned(
                    top: 174,
                    height: 49,
                    left: 13,
                    right: 13,
                    child: Amount(
                      single != null ? amount : book?.inBase(amount) ?? amount,
                      unit: single?.unit ?? book?.base ?? "CNY",
                      size: 40,
                      color: plus ? context.positive : null,
                      sign: neutral && single?.correction == true
                          ? single!.sign
                          : plus
                          ? '+'
                          : '',
                      hidden: hidden,
                    ),
                  ),
                  Positioned(
                    top: 225,
                    height: 18,
                    left: 11,
                    right: 11,
                    child: fitText(label, type(13, color: context.secondary)),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Fan extends StatelessWidget {
  const _Fan({
    required this.position,
    required this.origin,
    required this.cache,
    required this.scrubbing,
    required this.book,
    required this.hidden,
    required this.reduce,
  });
  final double position;
  final int origin;
  final bool scrubbing;
  final Map<int, Widget> cache;
  final SampleBook book;
  final bool hidden, reduce;
  static const _parchment = [
    Color(0xffebdfe0),
    Color(0xfff6e4e0),
    Color(0xfff3dbd2),
    Color(0xffd8b9b4),
    Color(0xffebdcd8),
    Color(0xfff3dfd8),
    Color(0xffedd6cc),
    Color(0xffdcbfb7),
  ];
  static const _layers = [
    Color(0xffd7e2e7),
    Color(0xfff0d8cf),
    Color(0xffe7e0d4),
    Color(0xffd6c8c4),
    Color(0xffe8ded3),
    Color(0xffdae2da),
    Color(0xffd5dbea),
    Color(0xffe3c8bf),
  ];
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final h = constraints.maxHeight,
          w = h * (context.classic ? 148 / 226 : 176 / 256);
      final diff = position - origin;
      final step = diff.sign.toInt();
      final a = origin + step * diff.abs().floor(), b = a + step;
      final t = reduce ? 0.0 : diff.abs() % 1;
      final lift = math.sin(math.pi * t);
      final angle = step * lift * .013;
      Widget card(
        Widget content, {
        double dx = 0,
        double dy = 0,
        double turn = 0,
        double scale = 1,
        double pitch = 0,
      }) {
        return Transform.translate(
          offset: Offset(dx * w, dy * h),
          child: Transform(
            alignment: const Alignment(0, .87),
            transform: Matrix4.identity()
              ..setEntry(3, 2, .00135)
              ..rotateZ(turn)
              ..rotateY(pitch)
              ..scaleByDouble(scale, scale, 1, 1),
            child: SizedBox(width: w, height: h, child: content),
          ),
        );
      }

      Widget face(int index) {
        if (cache.length > 7) {
          cache.removeWhere((i, _) => (i - index).abs() > 2);
        }
        return cache.putIfAbsent(
          index,
          () => _Face(
            key: ValueKey('face-$index'),
            day: index,
            items: book.on(index),
            book: book,
            hidden: hidden,
          ),
        );
      }

      // All days sit on one arc. The signed distance from the red needle
      // sets depth, angle, offset and tint. At a half step the two nearest
      // sheets meet at the same height and exchange paint order.
      final cursor = position;
      final here = cursor.round();
      final focus = here;
      final offset = scrubbing && !reduce ? here - cursor : 0.0;
      final back = CustomPaint(
        size: Size(w, h),
        painter: _FanBack(offset, context.dark, _layers, before: 5, after: 5),
      );
      if (scrubbing) {
        if (cache.length > 9) {
          cache.removeWhere((i, _) => (i - 2000 - focus).abs() > 2);
        }
        final ink = cache.putIfAbsent(
          focus + 2000,
          () => _Face(
            day: focus,
            items: book.on(focus),
            book: book,
            hidden: hidden,
            inkOnly: true,
          ),
        );
        final depth = offset.abs();
        final blend = unit((depth - .055) / .445);
        final contrast = 1 - .82 * blend * blend * (3 - 2 * blend);
        return Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            RepaintBoundary(child: back),
            card(
              Stack(
                fit: StackFit.expand,
                clipBehavior: Clip.none,
                children: [
                  RepaintBoundary(
                    child: CustomPaint(
                      painter: _StockPainter(context.surface, front: true),
                    ),
                  ),
                  Opacity(opacity: contrast, child: ink),
                ],
              ),
              dx: _FanBack.shift(offset),
              dy: depth * (_FanBack.dy + .013),
              turn: _FanBack.tilt(offset),
              scale: 1 - depth * _FanBack.shrink,
            ),
          ],
        );
      }
      // Rotate edge-on outside the fan, change depth there, then slip the
      // sheet beneath the stack. Reversing the drag retraces the same path.
      const crossover = .72;
      final returning = t >= crossover;
      final phase = unit((t - .37) / .35);
      final curl = phase * phase * (3 - 2 * phase);
      final tuck = 1 - ease((t - crossover) / (1 - crossover));
      final rise = 1 - ease(t);
      final flyer = card(
        face(reduce ? position.round() : a),
        dx: -step * (returning ? 1.52 * tuck : 1.12 * t + .714 * curl),
        dy: returning ? 0.036 + .014 * tuck : -.043 * lift + .082 * curl,
        turn: -step * (returning ? 0.20 * tuck : .24 * lift + .015 * curl),
        scale: returning ? 0.88 + .065 * tuck : 1 + .024 * lift - .074 * curl,
        pitch: step * (returning ? 1.14 * tuck : .178 * lift + curl),
      );
      return Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          if (returning) ExcludeSemantics(child: flyer),
          Transform.rotate(
            angle: angle,
            alignment: Alignment.bottomCenter,
            child: RepaintBoundary(child: back),
          ),
          if (t > 0)
            ExcludeSemantics(
              excluding: t < .5,
              child: card(
                face(b),
                dx: step * .018 * rise,
                dy: .021 * rise - .014 * lift,
                turn: step * .078 * rise,
                scale: 1 - .042 * rise,
                pitch: -step * .06 * rise,
              ),
            ),
          if (!returning) ExcludeSemantics(excluding: t >= .5, child: flyer),
        ],
      );
    },
  );
}

class _FanBack extends CustomPainter {
  _FanBack(
    this.offset,
    this.night,
    this.colors, {
    required this.before,
    required this.after,
    this.motion,
  }) : super(repaint: motion?.repaint);
  final _TicketGeometry? motion;
  final int before, after;
  final double offset;
  final bool night;
  final List<Color> colors;
  static const angle = .092, dx = .013, dy = .011, shrink = .019;
  // Keep the resting fan compact. The active sheet pivots more freely
  // near the centre, then meets its neighbour at the same depth.
  static double _lift(double slot) {
    final x = unit((slot.abs() - .5) * 2);
    return slot * (1 - x * x * (3 - 2 * x));
  }

  static double tilt(double slot) => slot * angle + .031 * _lift(slot);
  static double shift(double slot) => slot * dx + .035 * _lift(slot);
  // Only two stock textures are needed. Rotate and tint their output,
  // avoiding multiple full-resolution shadow blurs on every finger move.
  static final _stocks = <bool, ui.Image>{};
  static void clear() => _disposeTextures(_stocks);
  ui.Image bake() {
    final recorder = ui.PictureRecorder();
    final c = Canvas(recorder)
      ..scale(2.5)
      ..translate(16, 16);
    _StockPainter(night ? const Color(0xff888888) : Colors.white)
        .paint(c, const Size(176, 256));
    final pic = recorder.endRecording();
    final result = pic.toImageSync(520, 720);
    pic.dispose();
    return result;
  }

  Color shadeAt(int side, double d) {
    if (d <= 0) return night ? const Color(0xff888888) : paper;
    final color = colors[(side > 0 ? 0 : 4) + (d.toInt() - 1).clamp(0, 3)];
    if (!night) return color;
    final ink = mix(color, charcoal, .65);
    return Color.fromARGB(
      255,
      (ink.r * 475).round().clamp(0, 255),
      (ink.g * 475).round().clamp(0, 255),
      (ink.b * 475).round().clamp(0, 255),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final offset = motion?.offset ?? this.offset;
    final stock = _stocks.putIfAbsent(night, bake);
    final src = Rect.fromLTWH(
      0,
      0,
      stock.width.toDouble(),
      stock.height.toDouble(),
    );
    final transforms = <RSTransform>[];
    final tiles = <Rect>[];
    final tints = <Color>[];
    canvas.save();
    canvas.scale(size.width / 176, size.height / 256);
    for (int i = 5; i > 0; i--) {
      for (final side in const [-1, 1]) {
        if (i > (side < 0 ? before : after)) continue;
        final slot = side * i + offset;
        final d = slot.abs();
        if (d >= 4.55) continue;
        final fade = unit((4.55 - d) / .55);
        final base = d.floorToDouble();
        final tone = mix(
          shadeAt(side, base),
          shadeAt(side, base + 1),
          d - base,
        );
        void draw(Rect tile) {
          tiles.add(tile);
          transforms.add(
            RSTransform.fromComponents(
              rotation: tilt(slot),
              scale: (1 - shrink * d) / 2.5,
              anchorX: 260 - tile.left,
              anchorY: 638.4 - tile.top,
              translateX: 88 + 176 * shift(slot),
              translateY: 239.36 + 256 * dy * d,
            ),
          );
          tints.add(tone.withValues(alpha: fade));
        }

        // Only the outer edge and the lower fold of deeper sheets show.
        // Keep the inner pair whole, including the paper behind the notches.
        if (i == 1) {
          draw(src);
        } else {
          draw(Rect.fromLTWH(side < 0 ? 0 : 367, 0, 153, 615));
          draw(const Rect.fromLTWH(0, 615, 520, 105));
        }
      }
    }
    canvas.drawAtlas(
      stock,
      transforms,
      tiles,
      tints,
      BlendMode.modulate,
      null,
      Paint()..filterQuality = FilterQuality.low,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FanBack old) =>
      old.offset != offset ||
      old.motion != motion ||
      old.night != night ||
      old.colors != colors ||
      old.before != before ||
      old.after != after;
}

class _Scale extends CustomPainter {
  _Scale(
    this.motion,
    this.gap,
    this.book,
    this.hide,
    this.color,
    this.labels, {
    this.classic = false,
    this.needleStart,
    this.roll,
  }) : super(repaint: motion);
  final ReceiptRoll? roll;
  final double? needleStart;
  final Animation<double> motion;
  final bool classic;
  final Map<int, TextPainter> labels;
  final double gap;
  final SampleBook book;
  final bool hide;
  final Color color;
  @override
  void paint(Canvas c, Size s) {
    final position = motion.value;
    final centre = s.width * .5;
    final reach = (centre / gap).ceil() + 1;
    final pen = Paint()..strokeCap = StrokeCap.round;
    final dot = Paint()..strokeWidth = 1.2;
    for (var i = position.floor() - reach; i <= position.ceil() + reach; i++) {
      final x = centre + (i - position) * gap;
      final alpha = unit(
        (centre - (x - centre).abs() + (classic ? gap * .38 : 0)) /
            (gap * (classic ? .68 : 1.15)),
      );
      for (int tick = 0; tick < 5; tick++) {
        final at = x + gap * tick / 5;
        final a = unit(
          (centre - (at - centre).abs() + (classic ? gap * .63 : 0)) / gap,
        );
        if (a == 0) continue;
        pen
          ..color = Colors.white.withValues(alpha: (tick == 0 ? 0.74 : .39) * a)
          ..strokeWidth = tick == 0 ? 1.5 : .78;
        c.drawLine(
          Offset(at, 9),
          Offset(
            at,
            tick == 0
                ? 26
                : tick == 2
                ? 20
                : 17,
          ),
          pen,
        );
      }
      if (alpha <= 0) continue;
      final focus = unit(1 - (position - i).abs());
      final d = dateAt(i);
      // Reuse paragraph layout across frames. Month starts and regular
      // numerals have separate keys. Only the centre scales.
      final label = d.day == 1 ? 32 + d.month : d.day;
      final level = (alpha * 12).round();
      final index = label + (focus > .5 ? 50 : 0) + 100 * level;
      final text = labels.putIfAbsent(
        index,
        () => TextPainter(
          textDirection: TextDirection.ltr,
          text: TextSpan(
            text: d.day == 1 ? '${d.month}月' : '${d.day}',
            style: type(
              15,
              weight: focus > .5 ? strong : FontWeight.w500,
              color: focus > .5
                  ? Colors.white
                  : Colors.white.withValues(alpha: .84 * level / 12),
            ),
          ),
        )..layout(),
      );
      c.save();
      c.translate(x, 42);
      // Seven increments keep label growth below a third of a logical
      // pixel a step without creating new glyph sizes on every move.
      c.scale(1 + .13 * (focus * 7).round() / 7);
      text.paint(c, Offset(-text.width / 2, -text.height / 2));

      c.restore();
      if (!hide && (roll?.hasDot(i) ?? book.on(i).isNotEmpty)) {
        final hollow =
            roll?.pendingOnly.contains(i) ?? book.on(i).every((e) => e.planned);
        c.drawCircle(
          Offset(x, 58),
          hollow ? 2.7 : 2.2,
          dot
            ..color = Colors.white.withValues(alpha: .82 * alpha)
            ..style = hollow ? PaintingStyle.stroke : PaintingStyle.fill,
        );
      }
    }
    c.drawLine(
      Offset(centre, needleStart ?? (classic ? -22 : -39)),
      Offset(centre, classic ? 30 : 26),
      pen
        ..strokeWidth = 3
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_Scale old) =>
      old.motion != motion ||
      old.gap != gap ||
      old.hide != hide ||
      old.color != color ||
      old.classic != classic ||
      old.roll != roll ||
      old.needleStart != needleStart ||
      !classic;
}

class _Tag extends StatefulWidget {
  const _Tag({
    super.key,
    this.onFlip,
    required this.hidden,
    required this.reduce,
    required this.edit,
    required this.limit,
    required this.book,
    this.weekly = false,
    required this.spent,
    this.prices = const (estimated: 0, missing: 0),
    required this.daily,
  });
  final LedgerBook book;
  final bool weekly;
  final int limit, spent;
  final PriceCoverage prices;
  final bool daily;
  final bool hidden, reduce;
  final VoidCallback edit;
  final VoidCallback? onFlip;
  @override
  State<_Tag> createState() => _TagState();
}

class _TagState extends State<_Tag> with TickerProviderStateMixin {
  // Impulses come from actual displacement. Retain velocity across pointer
  // events so a quick reversal can cancel or amplify the previous swing.
  final swing = ValueNotifier(0.0);
  final pendulum = TagMotion();
  late final clock = createTicker(advance);
  double speed = 0;
  Duration last = Duration.zero;
  void nudge(double days) {
    if (widget.reduce || days.abs() < .00001) return;
    pendulum.nudge(days);
    if (!clock.isActive) {
      last = Duration.zero;
      clock.start();
    }
  }

  void push(double dx) {
    if (widget.reduce || dx == 0) return;
    final drive = -dx * .098;
    speed = (speed + drive).clamp(-22.0, 22.0);
    if (!clock.isActive) {
      last = Duration.zero;
      clock.start();
    }
  }

  void rest() {
    clock.stop();
    pendulum.reset();
    speed = 0;
    swing.value = 0;
  }

  void advance(Duration elapsed) {
    var dt = ((elapsed - last).inMicroseconds / 1e6).clamp(0.0, .05);
    last = elapsed;
    if (dt == 0) return;
    if (context.classic) {
      if (!pendulum.step(dt)) {
        rest();
      } else {
        swing.value = pendulum.angle;
      }
      return;
    }
    var a = swing.value;
    while (dt > 0) {
      final h = math.min(dt, 1 / 240);
      final stop = math.max(0.0, a.abs() - .97);
      speed -= h * (147 * math.sin(a) + 5.15 * speed + stop * 530 * a.sign);
      a += h * speed;
      if (a.abs() > 1.19) {
        a = 1.19 * a.sign;
        speed *= .12;
      }
      dt -= h;
    }
    if (a.abs() < .0025 && speed.abs() < .045) {
      rest();
      return;
    }
    swing.value = a;
  }

  late final flip = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 370),
  );
  bool back = false;
  @override
  void didUpdateWidget(_Tag old) {
    super.didUpdateWidget(old);
    final changed = widget.limit != old.limit;
    if (changed) back = false;
    if (widget.reduce) {
      rest();
      flip.value = back ? 1 : 0;
    } else if (changed) {
      flip.reverse();
    }
  }

  @override
  void dispose() {
    clock.dispose();
    swing.dispose();
    flip.dispose();
    super.dispose();
  }

  void onTap() {
    if (context.studio && back) {
      back = false;
      if (widget.reduce) {
        flip.value = 0;
      } else {
        flip.reverse();
      }
      widget.edit();
      return;
    }
    if (context.classic && widget.limit != 0) {
      widget.onFlip?.call();
      back = !back;
      if (widget.reduce) {
        flip.value = back ? 1 : 0;
      } else {
        // The paper is hanging by a pin. A flip adds a short impulse to
        // its existing angular velocity, including a mid-flight reversal.
        nudge(back ? 1.34 : -1.34);
        if (back) {
          flip.forward();
        } else {
          flip.reverse();
        }
      }
      return;
    }
    if (back || widget.limit == 0) {
      back = false;
      if (widget.reduce) {
        flip.value = 0;
      } else {
        flip.reverse();
      }
      widget.edit();
      return;
    }
    back = true;
    if (widget.reduce) {
      flip.value = 1;
    } else {
      flip.forward();
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: swing,
    builder: (context, child) => Transform.rotate(
      key: const Key('budget-angle'),
      alignment: Alignment(0, context.classic ? -.80 : -.925),
      angle: (context.classic ? .030 : -.026) + swing.value,
      child: child,
    ),
    child: RepaintBoundary(
      child: GestureDetector(
        onTap: onTap,
        onLongPress: widget.edit,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: context.classic
              ? const EdgeInsets.fromLTRB(13, 8, 13, 12)
              : EdgeInsets.zero,
          child: AnimatedBuilder(
            animation: flip,
            builder: (context, child) {
              final angle =
                  Curves.easeInOutCubic.transform(flip.value) * math.pi;
              final rear = angle > math.pi * .5;
              final reversePaper = context.classic && rear;
              final ink = reversePaper ? const Color(0xff413931) : Colors.white;
              final showLimit = (context.studio || !context.classic) && rear;
              final classic = context.classic;
              final limit = classic
                  ? widget.book.inBase(widget.limit)
                  : widget.limit;
              final diff = limit - widget.spent;
              final off = widget.limit == 0;
              final days = widget.weekly
                  ? widget.book.rangeFor(Period.week).end + 1
                  : DateTime(today.year, today.month + 1, 0).day -
                        today.day +
                        1;
              final perDay = widget.daily && !showLimit && diff >= 0;
              final neutral =
                  !showLimit && (widget.hidden || widget.prices.missing > 0);
              final desc = neutral
                  ? (off
                        ? '今日支出'
                        : widget.weekly
                        ? '本周预算'
                        : '本月预算')
                  : off
                  ? context.classic
                        ? '今天花了'
                        : '每月预算'
                  : showLimit
                  ? '预算上限'
                  : diff < 0
                  ? context.classic
                        ? widget.weekly
                              ? '本周超了'
                              : '本月超了'
                        : '本月超出'
                  : perDay
                  ? '每天可用'
                  : '预算剩余';
              final value = off
                  ? context.classic
                        ? (widget.hidden
                              ? '••••'
                              : widget.book.displayUnits(
                                  widget.book.postedTotal(
                                    widget.book
                                        .on(0)
                                        .where((e) => e.flow == Flow.expense),
                                  ),
                                  compact: true,
                                ))
                        : '设置'
                  : widget.hidden
                  ? '••••'
                  : (classic
                        ? widget.book.displayUnits
                        : widget.book.showTotal)(
                      showLimit
                          ? limit
                          : perDay
                          ? (diff / days).round()
                          : diff.abs(),
                      compact: true,
                    );
              return Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, .0019)
                  ..rotateY(rear ? angle - math.pi : angle),
                child: CustomPaint(
                  painter: _TagPaint(reversePaper),
                  child: Stack(
                    children: [
                      Positioned(
                        top: classic ? 32 : 37,
                        left: 5,
                        right: 5,
                        height: 15,
                        child: fitText(
                          desc,
                          type(
                            classic ? 9.7 : 10.6,
                            weight: semibold,
                            color: ink,
                          ),
                        ),
                      ),
                      Positioned(
                        top: classic ? 45 : 51,
                        left: 4,
                        right: 4,
                        height: 20,
                        child: fitText(
                          widget.hidden || showLimit
                              ? value
                              : widget.prices.describe(value),
                          type(15, weight: strong, spacing: -.32, color: ink),
                        ),
                      ),
                      Positioned(
                        top: classic ? 74 : 81,
                        left: 8,
                        right: 8,
                        height: 17,
                        child: fitText(
                          reversePaper && !context.studio
                              ? (widget.hidden
                                    ? '预算 ••••'
                                    : '预算 ${widget.book.showTotal(widget.limit, compact: true)}')
                              : rear
                              ? '编辑'
                              : off
                              ? context.classic
                                    ? shortDate(today)
                                    : '＋'
                              : '剩 $days 天',
                          type(
                            classic ? 9.8 : 10.6,
                            color: ink,
                            weight: semibold,
                            spacing: .55,
                          ),
                        ),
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
  );
}

class _TagPaint extends CustomPainter {
  _TagPaint(this.reverse) : image = _stock;
  final bool reverse;
  final ui.Image? image;

  // Only the two blank sides, never a balance or a date. A swinging tag
  // otherwise resubmits its shadow and both metal fittings every frame.
  static final _sides = <(bool, bool), ui.Image>{};
  static void clear() => _disposeTextures(_sides);

  @override
  void paint(Canvas c, Size size) {
    const bleed = 24.0;
    const tile = Size(66 + bleed * 2, 105 + bleed * 2);
    final texture = _sides.putIfAbsent(
      (reverse, image != null),
      () => _materialTexture(tile, 3.5, (canvas) {
        canvas.translate(bleed, bleed);
        _draw(canvas);
      }),
    );
    final src = Rect.fromLTWH(
      0,
      0,
      texture.width.toDouble(),
      texture.height.toDouble(),
    );
    c.save();
    c.scale(size.width / 66, size.height / 105);
    c.drawImageRect(
      texture,
      src,
      const Offset(-bleed, -bleed) & tile,
      Paint()..filterQuality = FilterQuality.low,
    );
    c.restore();
  }

  void _draw(Canvas c) {
    final tag = Path()
      ..moveTo(17, 15)
      ..lineTo(49, 15)
      ..quadraticBezierTo(51, 15, 53, 17)
      ..lineTo(65, 31)
      ..quadraticBezierTo(66, 32, 66, 35)
      ..lineTo(66, 73)
      ..arcToPoint(
        const Offset(66, 79),
        radius: const Radius.circular(3),
        clockwise: false,
      )
      ..lineTo(66, 99)
      ..quadraticBezierTo(66, 105, 60, 105)
      ..lineTo(6, 105)
      ..quadraticBezierTo(0, 105, 0, 99)
      ..lineTo(0, 79)
      ..arcToPoint(
        const Offset(0, 73),
        radius: const Radius.circular(3),
        clockwise: false,
      )
      ..lineTo(0, 35)
      ..quadraticBezierTo(0, 32, 1, 31)
      ..lineTo(13, 17)
      ..quadraticBezierTo(15, 15, 17, 15)
      ..close();
    shade(c, tag, 6, 7, const Color(0x442f1713), dx: 2);
    shade(c, tag, 1.2, 1, const Color(0x442f1713));
    c.drawPath(
      tag.shift(const Offset(0, .9)),
      Paint()
        ..color = reverse ? const Color(0xffb5aca0) : const Color(0xff892318),
    );
    c.drawPath(
      tag,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: reverse
              ? const [Color(0xffefe8db), Color(0xffe2dacb), Color(0xffcfc6b6)]
              : const [Color(0xffdc5047), Color(0xffc34239), Color(0xffa6352c)],
        ).createShader(const Rect.fromLTWH(0, 15, 66, 90)),
    );
    c.drawPath(
      tag,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .6
        ..color = const Color(0x66fff4c0),
    );
    fibre(c, tag, strength: .045);
    perforate(
      c,
      const Offset(4, 76),
      const Offset(62, 76),
      reverse ? const Color(0x67675b4c) : const Color(0x34ffdbce),
      step: 5,
      stroke: .65,
    );
    void metal(Offset point, double r) {
      shade(
        c,
        Path()..addOval(Rect.fromCircle(center: point, radius: r)),
        1.5,
        1.6,
        Colors.black38,
      );
      c.drawCircle(
        point,
        r,
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(-.35, -.48),
            radius: .83,
            colors: [
              Colors.white,
              Color(0xffe5dac7),
              Color(0xff746355),
              Color(0xffc6b6a0),
            ],
            stops: [0, .3, .69, 1],
          ).createShader(Rect.fromCircle(center: point, radius: r)),
      );
    }

    const hole = Offset(33, 26);
    metal(hole, 5.8);
    c.drawCircle(hole, 3.65, Paint()..color = const Color(0xff57271a));
    final wire = Path()
      ..moveTo(32, 26)
      ..cubicTo(37, 18, 38, 11, 33, 4)
      ..cubicTo(31, 8, 29, 14, 32, 26);
    c.drawPath(
      wire.shift(const Offset(.6, 1)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.black38,
    );
    c.drawPath(
      wire,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25
        ..color = const Color(0xffb59b7a),
    );
    c.drawPath(
      wire.shift(const Offset(-.3, -.25)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .65
        ..color = const Color(0xfffff4d7),
    );
    metal(const Offset(33, 4), 3.7);
  }

  @override
  bool shouldRepaint(_TagPaint old) =>
      image != old.image || reverse != old.reverse;
}
