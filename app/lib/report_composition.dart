part of 'main.dart';

/// The first five categories are stable across both periods. The muted end
/// segment includes the entire long tail, even categories absent this period.
class _ReportMixData {
  _ReportMixData(this.report) {
    final current = report.categories;
    final previous = report.book.groupSpending(
      report.before,
      report.book.rootLabel,
      posted: true,
    );
    final head = current.take(5).map((g) => g.label).toList();
    final groups = {for (final g in previous) g.label: g.sum};
    labels = [
      ...head,
      if (current.length > head.length ||
          groups.keys.any((l) => !head.contains(l)))
        '其余分类',
    ];
    now = [for (final g in current.take(5)) g.sum];
    prior = [for (final l in head) groups[l] ?? 0];
    if (labels.length > head.length) {
      now.add(current.skip(5).fold<int>(0, (a, g) => a + g.sum));
      prior.add(
        previous
            .where((g) => !head.contains(g.label))
            .fold<int>(0, (a, g) => a + g.sum),
      );
    }
    showComparison =
        report.total > 0 &&
        report.prior > 0 &&
        report.previous != null &&
        previous.every((g) => g.sum >= 0) &&
        report.stats.coverage(report.span, flow: report.flow).missing == 0 &&
        report.stats.coverage(report.previous!, flow: report.flow).missing == 0;
    shares = fractions(now);
    before = showComparison ? fractions(prior) : [];
  }

  final ClassicStatement report;
  late final List<int> now, prior;
  late final List<double> shares, before;
  late final List<String> labels;
  late final bool showComparison;

  static List<double> fractions(List<int> amounts) {
    final sum = amounts.fold<int>(0, (a, b) => a + b);
    return [for (final n in amounts) sum == 0 ? 0 : n / sum];
  }

  bool tail(int i) => i >= 5 || i >= report.categories.length;

  int? locate(double fraction, {bool old = false}) {
    final series = old ? before : shares;
    for (var i = 0; i < series.length; i++) {
      if (series[i] > 0 && fraction <= series[i]) return i;
      fraction -= series[i];
    }
    return null;
  }
}

/// A bar unrolls into a true circular arc. Its end angles, icon anchors,
/// and hit coordinates all refer to the same centerline fraction.
class _MixCurve {
  _MixCurve(this.bend, this.width, this.height, this.thickness, this.radius);
  factory _MixCurve.layout(
    double bend,
    double maxWidth,
    double diameter,
    double height,
  ) {
    if (bend < .00035) return _MixCurve(0, maxWidth, height, 21, 0);
    final remaining = 1 - bend;
    final halfAngle = math.pi * bend;
    final thickness = 21 + 6 * bend;
    final extent = bend >= .5 ? 1.0 : math.sin(halfAngle);
    // Ease the open ends together while keeping the middle of the band
    // anchored. Constrain both dimensions on tablets and in landscape.
    final natural =
        (diameter - 33) / 2 +
        (maxWidth - 6) /
            (2 * math.pi) *
            remaining *
            math.sqrt(remaining) /
            bend;
    final maxX = (maxWidth - 6) / (2 * extent) - thickness / 2;
    final maxY =
        (height - 6 - thickness - 42 * remaining * remaining) /
        (1 - math.cos(halfAngle));
    final radius = math.min(natural, math.min(maxX, maxY));
    final width = (2 * radius + thickness) * extent + 6;
    return _MixCurve(bend, width, height, thickness, radius);
  }
  final double bend, width, height, thickness, radius;
  double get halfAngle => math.pi * bend;
  double get length => bend == 0 ? width - 6 : radius * 2 * halfAngle;
  Offset get center =>
      Offset(width / 2, height / 2 - radius * (1 + math.cos(halfAngle)) / 2);
  double angle(double x) => math.pi / 2 + (1 - 2 * x) * halfAngle;
  // The first category grows counterclockwise from twelve o'clock.
  static double fraction(Offset vector) =>
      ((1.5 * math.pi - vector.direction) % (2 * math.pi)) / (2 * math.pi);
  Offset point(double x) => bend == 0
      ? Offset(3 + (width - 6) * x, height / 2)
      : center + Offset.fromDirection(angle(x), radius);
}

class _MixPainter extends CustomPainter {
  const _MixPainter(this.arc, this.shares, this.colors, this.weights);
  final _MixCurve arc;
  final List<double> shares, weights;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    var start = 0.0;
    final brush = Paint();
    for (var i = 0; i < shares.length; i++) {
      final amount = shares[i];
      if (amount <= 0) continue;
      final end = start + amount;
      final half = arc.thickness / 2 + 1.4 * weights[i];
      brush.color = colors[i];
      if (amount == 1 && arc.bend == 1) {
        canvas.drawCircle(
          arc.center,
          arc.radius,
          brush
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2 * half,
        );
        return;
      }
      final gap = amount == 1 ? 0.0 : math.min(1.0 / arc.length, amount * .12);
      final from = start + gap, to = end - gap;
      final nearClosed = Curves.easeInOut.transform(
        ((arc.bend - .89) / .11).clamp(0, 1),
      );
      // Use capsule ends on the exposed sides. Ease them into the same
      // fillet as the internal joints before they meet at twelve o'clock.
      final inner = half * .56;
      final tip = half + ((amount == 1 ? 0 : inner) - half) * nearClosed;
      final leading = from <= gap ? tip : inner;
      final trailing = 1 - end < 1e-8 ? tip : inner;
      if (arc.bend == 0) {
        final a = Radius.circular(leading), b = Radius.circular(trailing);
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTRB(
              arc.point(from).dx,
              size.height / 2 - half,
              arc.point(to).dx,
              size.height / 2 + half,
            ),
            topLeft: a,
            bottomLeft: a,
            topRight: b,
            bottomRight: b,
          ),
          brush,
        );
      } else {
        _sector(canvas, brush, from, to, half, leading, trailing);
      }
      start = end;
    }
  }

  // Each corner is a circle tangent to a radial cut and a concentric arc.
  // Scale only the fillets of small categories, never the category share.
  void _sector(
    Canvas canvas,
    Paint brush,
    double start,
    double end,
    double half,
    double leading,
    double trailing,
  ) {
    final a = arc.angle(start), b = arc.angle(end);
    final outer = arc.radius + half, inner = arc.radius - half;
    final limit = math.min(1.0, inner * (a - b) / (leading + trailing));
    final left = leading * limit, right = trailing * limit;
    final ol = math.asin(left / (outer - left)),
        or = math.asin(right / (outer - right));
    final il = math.asin(left / (inner + left)),
        ir = math.asin(right / (inner + right));
    final c = arc.center;
    final shape = Path();
    void curve(
      Offset center,
      double radius,
      double angle,
      double sweep, {
      bool first = false,
    }) {
      shape.arcTo(
        Rect.fromCircle(center: center, radius: radius),
        angle,
        sweep,
        first,
      );
    }

    const turn = math.pi / 2;
    curve(c, outer, a - ol, b + or - a + ol, first: true);
    curve(
      c + Offset.fromDirection(b + or, outer - right),
      right,
      b + or,
      -turn - or,
    );
    curve(
      c + Offset.fromDirection(b + ir, inner + right),
      right,
      b - turn,
      -turn + ir,
    );
    curve(c, inner, b + ir, a - il - b - ir);
    curve(
      c + Offset.fromDirection(a - il, inner + left),
      left,
      a - il + math.pi,
      -turn + il,
    );
    curve(
      c + Offset.fromDirection(a - ol, outer - left),
      left,
      a + turn,
      -turn - ol,
    );
    canvas.drawPath(shape..close(), brush);
  }

  // The band can be scrubbed vertically without stealing a page scroll
  // that starts in the center of the ring or at a transparent corner.
  @override
  bool? hitTest(Offset position) =>
      arc.bend != 1 ||
      ((position - arc.center).distance - arc.radius).abs() <=
          arc.thickness / 2 + 7;

  @override
  bool shouldRepaint(_MixPainter previous) =>
      previous.arc.bend != arc.bend ||
      previous.arc.width != arc.width ||
      previous.shares != shares ||
      !listEquals(previous.weights, weights) ||
      !listEquals(previous.colors, colors);
}

class _ReportMix extends StatefulWidget {
  const _ReportMix(this.page, this.data, this.comparing);
  final _StatementPageState page;
  final _ReportMixData data;
  final bool comparing;
  @override
  State<_ReportMix> createState() => _ReportMixState();
}

class _ReportMixState extends State<_ReportMix> with TickerProviderStateMixin {
  _StatementPageState get page => widget.page;
  _ReportMixData get data => widget.data;
  ClassicStatement get r => data.report;
  int get chosen => data.labels.indexWhere((l) => l == page.window.selected);
  bool get masked => page.hidden || r.total == 0;
  bool get flat => widget.comparing && !masked && data.showComparison;

  late final _form = AnimationController(
    vsync: this,
    value: flat ? 0 : 1,
    duration: const Duration(milliseconds: 460),
  );
  late final _focus = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 145),
  );
  late final _animation = Listenable.merge([_form, _focus]);
  List<double> _from = const [];

  @override
  void didUpdateWidget(_ReportMix old) {
    super.didUpdateWidget(old);
    if (old.data != data || page.still || masked) {
      _focus.value = 1;
      _from = const [];
      _form.value = flat ? 0 : 1;
    } else if (flat && !_form.isDismissed) {
      _form.reverse();
    } else if (!flat && !_form.isCompleted) {
      _form.forward();
    }
  }

  @override
  void dispose() {
    _form.dispose();
    _focus.dispose();
    super.dispose();
  }

  List<double> _weights() {
    final k = Curves.easeOutCubic.transform(_focus.value);
    final active = chosen;
    return [
      for (int i = 0; i < data.labels.length; i++)
        (i == active ? k : 0.0) + (i < _from.length ? _from[i] * (1 - k) : 0.0),
    ];
  }

  void select(int i) {
    if (i == chosen) return;
    page.host.tick();
    _from = _weights();
    setState(() => page.window.selected = data.labels[i]);
    if (!page.still) _focus.forward(from: 0);
  }

  void open(int i, {bool old = false}) {
    if (!old && !data.tail(i)) {
      page.groupSheet(r.categories[i]);
      return;
    }
    final span = old ? r.previous! : r.span;
    final heads = data.labels.take(math.min(5, r.categories.length)).toSet();
    page.detailSheet(
      '${data.labels[i]} · ${span.label}',
      () => page.host.stats.rows(span, flow: r.flow).where((e) {
        final name = page.book.rootLabel(e);
        return data.tail(i) ? !heads.contains(name) : name == data.labels[i];
      }).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = [
      for (var i = 0; i < data.labels.length; i++)
        data.tail(i) ? page.quiet : page.groupColor(r.categories[i]),
    ];
    final selected = chosen;
    final active = selected < 0 ? 0 : selected;
    IconData symbol(int index) {
      final c = data.tail(index)
          ? null
          : page.rootOf(r.categories[index].rows.first);
      return c == null ? Icons.more_horiz_rounded : _receiptLook(c).$2;
    }

    final symbols = [for (int i = 0; i < colors.length; i++) symbol(i)];
    final iconInk = [
      for (final color in colors)
        color.computeLuminance() > .21 ? const Color(0xff101a28) : Colors.white,
    ];
    final fullIcons = [
      for (int i = 0; i < symbols.length; i++)
        Icon(symbols[i], color: iconInk[i], size: 18),
    ];
    final settled = [
      for (int i = 0; i < colors.length; i++) i == selected ? 1.0 : 0.0,
    ];
    List<Color> shades(List<double> weights) {
      final sum = weights.fold<double>(0, (a, b) => a + b);
      if (sum == 0) return colors;
      return [
        for (int i = 0; i < colors.length; i++)
          mix(colors[i], context.surface, (sum - weights[i]) * .18),
      ];
    }

    final settledInk = shades(settled);
    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (ctx, box) {
          final diameter = math.min(160.0, box.maxWidth * .495);
          final rowHeight = math.max(
            50.0,
            MediaQuery.textScalerOf(ctx).scale(28) * 1.18 + 6,
          );
          final height = math.max(
            math.max(156.0, diameter),
            rowHeight * math.min(3, r.categories.length),
          );
          final half = height / 2;
          final captionHeight = half - 42;

          Widget caption(String title, int amount, {required bool old}) =>
              page.action(
                SizedBox(
                  height: captionHeight,
                  child: Row(
                    children: [
                      Expanded(
                        flex: 5,
                        child: page.text(title, 13, color: page.quiet),
                      ),
                      Expanded(
                        flex: 6,
                        child: page.text(
                          page.money(amount),
                          15,
                          end: true,
                          weight: semibold,
                        ),
                      ),
                      page.next(),
                    ],
                  ),
                ),
                () => open(active, old: old),
                key: old ? 'report-prior-category' : 'report-now-category',
              );
          Widget graph(
            _MixCurve arc,
            List<double> weights,
            List<Color> pigment, {
            bool old = false,
          }) {
            final values = old ? data.before : data.shares;
            final painter = _MixPainter(
              arc,
              masked ? const [1.0] : values,
              masked ? [page.outline] : pigment,
              masked ? const [0.0] : weights,
            );
            final icons = <Widget>[];
            if (!masked) {
              var start = 0.0;
              for (int i = 0; i < values.length; i++) {
                final amount = values[i];
                final point = arc.point(start + amount / 2);
                start += amount;
                final room = (amount * arc.length - 15) / 10;
                final visible = Curves.easeInOut.transform(
                  room.clamp(0.0, 1.0),
                );
                if (visible <= 0) continue;
                icons.add(
                  Positioned(
                    key: ValueKey((old, i)),
                    left: point.dx - 9,
                    top: point.dy - 9,
                    child: Transform.scale(
                      scale:
                          (.74 + .26 * visible) *
                          (.92 + .08 * arc.bend + .08 * weights[i]),
                      child: visible == 1
                          ? fullIcons[i]
                          : Icon(
                              symbols[i],
                              color: iconInk[i].withValues(alpha: visible),
                              size: 18,
                            ),
                    ),
                  ),
                );
              }
            }
            return RepaintBoundary(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CustomPaint(painter: painter),
                  ...icons,
                ],
              ),
            );
          }

          void point(Offset pos, {bool tap = false}) {
            if (_form.isAnimating) return;
            if (masked) {
              if (tap) open(active);
              return;
            }
            int? hit;
            final old = flat && pos.dy > height / 2;
            if (flat) {
              hit = data.locate(
                ((pos.dx - 3) / (box.maxWidth - 6)).clamp(0, 1),
                old: old,
              );
            } else {
              final d = pos - Offset(diameter / 2, height / 2);
              if (d.distance > diameter * .5 + 7) return;
              if (d.distance > diameter * .22) {
                hit = data.locate(_MixCurve.fraction(d));
              }
            }
            if (hit == null || hit == chosen) {
              if (tap) open(hit ?? active, old: old);
            } else {
              select(hit);
            }
          }

          // Retain static text and controls only for this selection, layout
          // and privacy state. Each frame updates geometry and opacity alone.
          late final centerLabel = SizedBox(
            width: diameter * .51,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                page.text(
                  data.labels[active],
                  13,
                  color: page.quiet,
                  middle: true,
                ),
                const SizedBox(height: 3),
                page.text(
                  masked ? '••••' : page.percent(data.now[active], r.total),
                  20,
                  weight: strong,
                  middle: true,
                ),
              ],
            ),
          );
          late final barLabels = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              caption(
                '本期 · ${data.labels[active]}',
                data.now[active],
                old: false,
              ),
              const SizedBox(height: 42),
              caption(
                '${r.comparisonName} · ${data.labels[active]}',
                data.prior[active],
                old: true,
              ),
            ],
          );
          late final legend = Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (int i = 0; i < math.min(3, r.categories.length); i++)
                page.action(
                  SizedBox(
                    height: rowHeight,
                    child: Row(
                      children: [
                        Icon(Icons.circle, size: 9, color: colors[i]),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              page.text(
                                data.labels[i],
                                13,
                                color: i == selected
                                    ? context.text
                                    : page.quiet,
                                weight: i == selected
                                    ? semibold
                                    : FontWeight.w500,
                              ),
                              const SizedBox(height: 2),
                              page.text(
                                page.money(data.now[i]),
                                15,
                                weight: semibold,
                              ),
                            ],
                          ),
                        ),
                        page.next(),
                      ],
                    ),
                  ),
                  () => open(i),
                  hold: () => select(i),
                  key: 'classic-category-$i',
                ),
            ],
          );
          return AnimatedBuilder(
            animation: _animation,
            builder: (ctx, _) {
              final t = Curves.easeInOutSine.transform(_form.value);
              final legendOpacity = Curves.easeInOut.transform(
                ((t - .62) / .38).clamp(0.0, 1.0),
              );
              // Keep the selected value readable as the two ends peel apart.
              // Its motion follows the band rather than fading out with the list.
              final centerOpacity = Curves.easeInOut.transform(
                ((t - .29) / .34).clamp(0.0, 1.0),
              );
              final barsOpacity = Curves.easeInOut.transform(
                (1 - t / .29).clamp(0.0, 1.0),
              );
              final arc = _MixCurve.layout(t, box.maxWidth, diameter, height);
              final width = arc.width;
              final y = 21 * (1 - t) * (1 - t);
              final emphasis = _focus.isAnimating ? _weights() : settled;
              final pigment = _focus.isAnimating
                  ? shades(emphasis)
                  : settledInk;
              return SizedBox(
                height: height,
                child: Stack(
                  children: [
                    Positioned(
                      left: 0,
                      top: 0,
                      width: width,
                      height: height,
                      child: Semantics(
                        button: true,
                        label: '${data.labels[active]}明细',
                        onTap: () => open(active),
                        child: GestureDetector(
                          key: const Key('classic-donut'),
                          behavior: HitTestBehavior.opaque,
                          excludeFromSemantics: true,
                          onTapUp: (d) => point(d.localPosition, tap: true),
                          onHorizontalDragStart: (d) => point(d.localPosition),
                          onHorizontalDragUpdate: (d) => point(d.localPosition),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Transform.translate(
                                offset: Offset(0, -y),
                                child: GestureDetector(
                                  excludeFromSemantics: true,
                                  onVerticalDragStart: flat || masked
                                      ? null
                                      : (d) => point(d.localPosition),
                                  onVerticalDragUpdate: flat || masked
                                      ? null
                                      : (d) => point(d.localPosition),
                                  child: graph(arc, emphasis, pigment),
                                ),
                              ),
                              if (barsOpacity > 0 &&
                                  data.showComparison &&
                                  !masked)
                                Opacity(
                                  opacity: barsOpacity,
                                  child: Transform.translate(
                                    offset: Offset(0, half - 21),
                                    child: graph(
                                      _MixCurve(0, width, height, 21, 0),
                                      emphasis,
                                      pigment,
                                      old: true,
                                    ),
                                  ),
                                ),
                              if (centerOpacity > 0)
                                Align(
                                  alignment: Alignment(0, -.35 * (1 - t)),
                                  child: Opacity(
                                    opacity: centerOpacity,
                                    child: centerLabel,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (data.showComparison && !masked && barsOpacity > 0)
                      IgnorePointer(
                        ignoring: !flat,
                        child: Opacity(opacity: barsOpacity, child: barLabels),
                      ),
                    if (legendOpacity > 0)
                      Positioned(
                        left: diameter + 14,
                        top: 0,
                        right: 0,
                        bottom: 0,
                        child: IgnorePointer(
                          ignoring: flat,
                          child: Opacity(opacity: legendOpacity, child: legend),
                        ),
                      ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
