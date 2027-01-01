part of 'main.dart';

// A low-frequency colour field is less expensive to blend than full-screen
// blur filters. The field never samples the user's screen or any other app.
class _Backdrop extends StatefulWidget {
  const _Backdrop(this.position, this.book, {required this.fade});
  final double position;
  final SampleBook book;
  final bool fade;
  Kind? kind(int day) => book.on(day).firstOrNull?.kind;
  @override
  State<_Backdrop> createState() => _BackdropState();
}

class _BackdropState extends State<_Backdrop>
    with SingleTickerProviderStateMixin {
  late final fade = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 245),
  );
  Kind? from;
  @override
  void didUpdateWidget(_Backdrop old) {
    super.didUpdateWidget(old);
    if (widget.fade && widget.position != old.position) {
      from = old.kind(old.position.round());
      fade.forward(from: 0);
    } else if (!widget.fade && fade.isAnimating) {
      fade.value = 1;
    }
  }

  @override
  void dispose() {
    fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final i = widget.position.floor(), frac = widget.position - i;
    final dark = context.dark;
    return AnimatedBuilder(
      animation: fade,
      builder: (context, _) {
        final blend = widget.fade
            ? ease(fade.value)
            : frac * frac * (3 - 2 * frac);
        final a = widget.fade ? from : widget.kind(i);
        final b = widget.kind(widget.fade ? i : i + 1);
        return CustomPaint(painter: _DayLight(a, b, blend, dark));
      },
    );
  }
}

class _DayLight extends CustomPainter {
  _DayLight(this.a, this.b, this.t, this.night);
  final Kind? a, b;
  final double t;
  final bool night;
  static final _cache = <(Kind?, bool), ui.Image>{};
  static void clear() => _disposeTextures(_cache);
  static const size = Size(300, 404);
  static (Color, Color, Color) pigments(Kind? k) => switch (k) {
    Kind.food => (
      const Color(0xfffd7146),
      const Color(0xffffb376),
      const Color(0xff7762af),
    ),
    Kind.coffee => (
      const Color(0xffbd6d45),
      const Color(0xfff3bf84),
      const Color(0xff547689),
    ),
    Kind.train => (
      const Color(0xff4482ea),
      const Color(0xff7ce3ec),
      const Color(0xff645997),
    ),
    Kind.market => (
      const Color(0xffa66dcc),
      const Color(0xffefa7ae),
      const Color(0xff526bb8),
    ),
    Kind.home => (
      const Color(0xff269792),
      const Color(0xff7dd6c1),
      const Color(0xff617bb9),
    ),
    Kind.music => (
      const Color(0xffd34070),
      const Color(0xffff976b),
      const Color(0xff7656cb),
    ),
    Kind.cloud => (
      const Color(0xff5673d3),
      const Color(0xff86c9fb),
      const Color(0xff9963af),
    ),
    Kind.pay => (
      const Color(0xff2aa479),
      const Color(0xffb6d97b),
      const Color(0xff218598),
    ),
    null => (
      const Color(0xff787791),
      const Color(0xffc2bacc),
      const Color(0xff536781),
    ),
  };
  ui.Image field(Kind? kind) => _cache.putIfAbsent((kind, night), () {
    final (main, warm, cool) = pigments(kind);
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    final box = Offset.zero & size;
    final sky = night ? const Color(0xff0e0f16) : const Color(0xfffffcf6);
    final base = night ? const Color(0xff100e1b) : const Color(0xff241e2d);
    c.drawRect(
      box,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            sky,
            mix(sky, cool, night ? 0.044 : .064),
            mix(sky, main, night ? 0.19 : .32),
            mix(base, main, night ? 0.12 : .36),
            base,
          ],
          stops: const [0, .21, .48, .72, 1],
        ).createShader(box),
    );
    void light(
      double x,
      double y,
      double rx,
      double ry,
      double angle,
      Color color,
      double alpha,
    ) {
      c.save();
      c.translate(x * size.width, y * size.height);
      c.rotate(angle);
      c.scale(rx * size.width, ry * size.height);
      final pigment = color.withValues(alpha: alpha);
      c.drawCircle(
        Offset.zero,
        1,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset.zero,
            1,
            [
              pigment,
              color.withValues(alpha: alpha * .66),
              color.withValues(alpha: alpha * .22),
              color.withValues(alpha: 0),
            ],
            [0, .31, .63, 1],
          ),
      );
      c.restore();
    }

    final flip = kind == Kind.cloud || kind == Kind.home || kind == Kind.market;
    final side = flip ? -1.0 : 1.0;
    light(
      flip ? 0.07 : .96,
      night ? 0.56 : .42,
      .62,
      .51,
      side * .61,
      cool,
      night ? 0.59 : .48,
    );
    light(
      flip ? 0.93 : .03,
      night ? 0.72 : .56,
      .67,
      .32,
      side * .23,
      main,
      night ? 0.78 : .80,
    );
    light(
      flip ? 0.86 : .08,
      night ? 0.744 : .47,
      .53,
      .156,
      side * .25,
      warm,
      night ? 0.32 : .48,
    );
    light(.54, .66, .43, .36, 0, mix(main, cool, .35), night ? 0.48 : .5);
    light(.5, .67, .45, .18, 0, base, .54);
    if (!night) light(.11, .13, .71, .31, -.23, Colors.white, .68);
    c.drawRect(
      box,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            base.withValues(alpha: 0),
            base.withValues(alpha: night ? 0.15 : .41),
            base.withValues(alpha: night ? 0.38 : .8),
            base.withValues(alpha: .66),
          ],
          stops: const [.62, .73, .85, 1],
        ).createShader(box),
    );
    final picture = rec.endRecording();
    final result = picture.toImageSync(size.width.toInt(), size.height.toInt());
    picture.dispose();
    return result;
  });
  @override
  void paint(Canvas canvas, Size s) {
    final dst = Offset.zero & s;
    final src = Offset.zero & size;
    final pen = Paint()..filterQuality = FilterQuality.low;
    if (a == b || t >= .999 || t <= .001) {
      canvas.drawImageRect(field(t <= .001 ? a : b), src, dst, pen);
    } else {
      canvas.drawImageRect(field(a), src, dst, pen);
      canvas.drawImageRect(
        field(b),
        src,
        dst,
        pen..color = Colors.white.withValues(alpha: t),
      );
    }
  }

  @override
  bool shouldRepaint(_DayLight old) =>
      old.a != a || old.b != b || old.t != t || old.night != night;
}
