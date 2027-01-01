part of 'main.dart';

extension _PoolPreference on _OverviewState {
  // Older releases cleared this key. Its absence cannot be taken as consent
  // to restart an effect; only a persisted boolean true opts the calendar in.
  bool get calendarPool => prefs['pool'] == true;
  void toggleCalendarPool() {
    tick();
    setPreference('pool', !calendarPool);
  }
}

const _waterInset = EdgeInsets.fromLTRB(7, 7, 7, 10);

/// The water and calendar share local geometry. Repaint listeners never
/// participate in gesture recognition, hit testing, layout or bookkeeping.
class _WaterScope extends InheritedWidget {
  const _WaterScope({required this.surface, required super.child});
  final _WaterSurface surface;
  @override
  bool updateShouldNotify(_WaterScope old) => old.surface != surface;
}

// The caustic texture is purely geometric. Generate it once on the GPU
// for each active pool, never from the user's content. Per-frame work then
// only needs two filtered lookups instead of two 3×3 neighbourhood searches.
typedef _WaterPrograms = ({ui.FragmentProgram field, ui.FragmentProgram wave});
_WaterPrograms? _poolPrograms;
Future<_WaterPrograms> _loadLight() async => _poolPrograms ??= (
  field: await ui.FragmentProgram.fromAsset('shaders/water_field.frag'),
  wave: await ui.FragmentProgram.fromAsset('shaders/calendar_pool.frag'),
);

ui.Image _caustics(ui.FragmentProgram program) {
  const edge = 832.0;
  final shader = program.fragmentShader()..setFloat(0, edge);
  final recorder = ui.PictureRecorder();
  ui.Canvas(
    recorder,
  ).drawRect(const Rect.fromLTWH(0, 0, edge, edge), Paint()..shader = shader);
  final picture = recorder.endRecording();
  try {
    return picture.toImageSync(edge.toInt(), edge.toInt());
  } finally {
    picture.dispose();
    shader.dispose();
  }
}

/// The lens retains all gesture recognizers and its own repaint boundary.
/// Water listens passively to the same contacts, never claiming a pointer.
class _CalendarPool extends StatefulWidget {
  const _CalendarPool({super.key, required this.still, required this.child});
  final bool still;
  final Widget child;

  @override
  State<_CalendarPool> createState() => _CalendarPoolState();
}

class _CalendarPoolState extends State<_CalendarPool>
    with SingleTickerProviderStateMixin {
  final surface = _WaterSurface();
  late final Ticker clock;
  bool loading = false;
  ui.Image? _field;

  void _releaseLight() {
    surface.light?.dispose();
    surface.light = null;
    _field?.dispose();
    _field = null;
    surface.sheen = 0;
  }

  @override
  void initState() {
    super.initState();
    clock = createTicker(_frame);
  }

  Future<void> _prepareLight() async {
    if (!moving || loading || surface.light != null) return;
    loading = true;
    try {
      final program = _poolPrograms ?? await _loadLight();
      if (!mounted || !moving) return;
      _field = _caustics(program.field);
      surface.light = program.wave.fragmentShader();
      surface.light!.setImageSampler(
        0,
        _field!,
        filterQuality: ui.FilterQuality.low,
      );
      _play();
    } catch (_) {
      _releaseLight();
      // The gradient and touch simulation also work without runtime shaders.
    } finally {
      loading = false;
    }
  }

  Duration last = Duration.zero;
  bool visible = false;
  bool get moving => visible && !widget.still;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    visible = TickerMode.valuesOf(context).enabled;
    if (!moving) {
      _rest();
    } else {
      unawaited(_prepareLight());
    }
  }

  @override
  void didUpdateWidget(_CalendarPool old) {
    super.didUpdateWidget(old);
    if (!moving) {
      _rest();
    } else if (old.still) {
      unawaited(_prepareLight());
    }
  }

  void _rest() {
    final release = widget.still && surface.light != null;
    if (!release && !clock.isActive) return;
    clock.stop();
    if (release) _releaseLight();
    surface.reset();
  }

  void _play() {
    if (clock.isActive) return;
    last = Duration.zero;
    clock.start();
  }

  void _frame(Duration time) {
    final dt = (time - last).inMicroseconds / Duration.microsecondsPerSecond;
    last = time;
    if (!surface.advance(dt)) clock.stop();
  }

  final calendar = GlobalKey();

  void _touch(PointerEvent event) {
    if (!moving) return;
    final size = calendar.currentContext?.size;
    if (size == null || size.isEmpty) return;
    final p = event.localPosition;
    surface.touch(
      Offset(unit(p.dx / size.width), unit(p.dy / size.height)),
      event.localDelta,
      event is PointerDownEvent,
    );
    _play();
  }

  @override
  void dispose() {
    clock.dispose();
    _releaseLight();
    surface.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = context.dark;
    return Listener(
      key: calendar,
      onPointerDown: _touch,
      onPointerMove: _touch,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(_poolRadius),
          boxShadow: [
            BoxShadow(
              color: Color(dark ? 0x2906111e : 0x1c526d85),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(_poolRadius),
          child: Stack(
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(painter: _PoolFloor(dark)),
                  ),
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      key: const Key('calendar-water'),
                      painter: _PoolPaint(surface, dark),
                    ),
                  ),
                ),
              ),
              _WaterScope(surface: surface, child: widget.child),
              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(painter: _RippleLight(surface, dark)),
                  ),
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(painter: _PoolGlassRim(dark)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// A broad, directional swell follows a swipe. Each contact also emits a
// travelling circular wave. The shader and dates use the same wavefront.
class _WaterSurface extends ChangeNotifier {
  static const n = 36;
  final height = List.filled(n + 1, 0.0);
  final speed = List.filled(n + 1, 0.0);
  final rings = <({Offset point, double birth})>[];
  double elapsed = 0, sheen = 0, drift = 0;
  ui.FragmentShader? light;

  void reset() {
    if (light != null) sheen = 1;
    height.fillRange(0, n + 1, 0);
    speed.fillRange(0, n + 1, 0);
    rings.clear();
    notifyListeners();
  }

  void touch(Offset point, Offset delta, bool down) {
    final x = point.dx * n;
    if (down ||
        rings.isEmpty ||
        elapsed - rings.last.birth > .105 &&
            (point - rings.last.point).distance > .065) {
      if (rings.length == 4) rings.removeAt(0);
      rings.add((point: point, birth: elapsed));
    }
    final impulse = down ? 175.0 : delta.dy.clamp(-20, 20) * 2.2;
    final push = delta.dx.clamp(-32, 32) * 1.6;
    for (int i = 0; i <= n; i++) {
      final dist = ((i - x) * .55).abs();
      final dip = dist >= 3
          ? 0
          : (1 - dist * dist) * math.exp(-.5 * dist * dist);
      speed[i] = (speed[i] + impulse * dip + push * (1 - 2 * i / n)).clamp(
        -280.0,
        280.0,
      );
    }
  }

  bool advance(double dt) {
    if (dt > .36) {
      reset();
      return false;
    }
    elapsed += dt;
    if (light != null) sheen = unit(sheen + dt * 4);
    rings.removeWhere((r) => elapsed - r.birth >= _rippleLife);
    // Keep the last refraction once the water settles. No idle frame loop.
    if (rings.isNotEmpty) {
      final left = unit(1 - (elapsed - rings.last.birth) / _rippleLife);
      drift += dt * .79 * left * left;
    }
    // Substeps keep the wave speed independent of 60/90/120 Hz displays.
    final steps = math.max(1, (dt * 120).ceil());
    final h = dt / steps;
    for (int step = 0; step < steps; step++) {
      for (int i = 0; i <= n; i++) {
        final y = height[i];
        final lap =
            (i == 0 ? y : height[i - 1]) + (i == n ? y : height[i + 1]) - 2 * y;
        speed[i] += h * (4700 * lap - 6.8 * speed[i] - 35 * y);
      }
      for (int i = 0; i <= n; i++) {
        height[i] += speed[i] * h;
      }
    }
    if ((light == null || sheen >= 1) &&
        rings.isEmpty &&
        height.every((y) => y.abs() < .06) &&
        speed.every((v) => v.abs() < 3)) {
      reset();
      return false;
    }
    notifyListeners();
    return true;
  }

  // Describes the change in the apparent position of a submerged date.
  // Sampling the front once per tile keeps text sharp at every pixel ratio.
  Offset refraction(Offset local, Size size) {
    if (size.isEmpty) return Offset.zero;
    final x = (unit(local.dx / size.width) * n).round();
    var dx = height[x] * .34, dy = height[x] * .25;
    for (final r in rings) {
      final age = unit((elapsed - r.birth) / _rippleLife);
      final ray =
          local - Offset(r.point.dx * size.width, r.point.dy * size.height);
      final length = ray.distance;
      final band = (length - _front(age)) / 12;
      if (band.abs() > 4) continue;
      final slope = math.cos(2.25 * band) * math.exp(-band * band * .38);
      final bend = 3.9 * slope * (1 - age) * (1 - age) / (2 + length);
      dx += ray.dx * bend;
      dy += ray.dy * bend;
    }
    return Offset(dx.clamp(-3.7, 3.7), dy.clamp(-3.7, 3.7));
  }
}

const _rippleLife = 1.06;
const _poolRadius = 34.0;
double _front(double t) => 5 + 210 * t * (1.35 - .35 * t);

class _PoolFloor extends CustomPainter {
  const _PoolFloor(this.dark);
  final bool dark;
  @override
  void paint(Canvas c, Size s) {
    final rect = Offset.zero & s;
    c.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(s.width * .28, 0),
          Offset(s.width * .38, s.height),
          dark
              ? const [Color(0xff202c3d), Color(0xff153751), Color(0xff174a6d)]
              : const [Color(0xff9cabb9), Color(0xffc4d7e1), Color(0xffddecf4)],
          const [0, .53, 1],
        ),
    );
    c.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(s.width * .25, s.height * .82),
          s.width * .62,
          dark
              ? const [Color(0x244481ab), Color(0x004481ab)]
              : const [Color(0x23ffffff), Color(0x00ffffff)],
        ),
    );
  }

  @override
  bool shouldRepaint(_PoolFloor old) => dark != old.dark;
}

class _PoolGlassRim extends CustomPainter {
  const _PoolGlassRim(this.dark);
  final bool dark;
  @override
  void paint(Canvas c, Size s) {
    final shape = RRect.fromRectAndRadius(
      Offset.zero & s,
      const Radius.circular(_poolRadius),
    );
    final p = Paint()..style = PaintingStyle.stroke;
    final foot = Offset(0, s.height);
    // The bright lip and its internal reflection sit at different depths.
    void stroke(double inset, double width, List<Color> tones) {
      p
        ..strokeWidth = width
        ..shader = ui.Gradient.linear(Offset.zero, foot, tones, const [
          0,
          .52,
          1,
        ]);
      c.drawRRect(shape.deflate(inset), p);
    }

    p
      ..strokeWidth = 7
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.5)
      ..shader = ui.Gradient.linear(
        Offset.zero,
        foot,
        dark
            ? const [Color(0x54111e33), Color(0x38358bbc), Color(0x967bb9ef)]
            : const [Color(0x4a526674), Color(0x7bffffff), Color(0xf8ffffff)],
        const [0, .52, 1],
      );
    c.drawRRect(shape.deflate(5.3), p);
    p
      ..strokeWidth = 9
      ..shader = ui.Gradient.linear(Offset(0, s.height * .45), foot, [
        Colors.transparent,
        Color(dark ? 0x4598dcff : 0xc3ffffff),
      ]);
    c.drawRRect(shape.deflate(6.8), p);
    p.maskFilter = null;
    stroke(
      2.9,
      5.8,
      dark
          ? const [Color(0x479ac2e5), Color(0x208bafc7), Color(0x788fb7da)]
          : const [Color(0x85ffffff), Color(0x59ffffff), Color(0xeeffffff)],
    );
    stroke(1.85, 1.7, const [
      Color(0x5cffffff),
      Color(0x10ffffff),
      Color(0x42ffffff),
    ]);
    stroke(
      .65,
      1.3,
      dark
          ? const [Color(0xa3eef9ff), Color(0x637f9ebd), Color(0xe3cdeeff)]
          : const [Color(0xffffffff), Color(0xa1ffffff), Color(0xfcffffff)],
    );
    stroke(5.4, 1.5, const [
      Color(0xa2ffffff),
      Color(0x32ffffff),
      Color(0x50ffffff),
    ]);
    stroke(6.45, .85, const [
      Color(0x2a3e5f77),
      Color(0x015c86a5),
      Color(0x02ffffff),
    ]);
    stroke(4.6, .85, const [
      Color(0x3496b2c6),
      Color(0x1b97b5d2),
      Color(0x01ffffff),
    ]);
  }

  @override
  bool shouldRepaint(_PoolGlassRim old) => old.dark != dark;
}

class _PoolPaint extends CustomPainter {
  _PoolPaint(this.surface, this.dark) : super(repaint: surface);
  final _WaterSurface surface;
  final bool dark;
  @override
  void paint(Canvas c, Size size) {
    if (size.isEmpty) return;
    final light = surface.light;
    final base = dark ? .26 : 1.04;
    final fade = Curves.easeInOut.transform(surface.sheen);
    if (light != null && fade > 0) {
      light
        ..setFloat(0, size.width)
        ..setFloat(1, size.height)
        ..setFloat(2, fade * base)
        ..setFloat(3, surface.drift)
        ..setFloat(4, (surface.height.first - surface.height.last) * .007);
      for (var i = 0; i < 4; i++) {
        final r = i < surface.rings.length ? surface.rings[i] : null;
        final t = r == null
            ? 1.0
            : unit((surface.elapsed - r.birth) / _rippleLife);
        light
          ..setFloat(5 + i * 4, (r?.point.dx ?? 0) * size.width)
          ..setFloat(6 + i * 4, (r?.point.dy ?? 0) * size.height)
          ..setFloat(7 + i * 4, _front(t))
          ..setFloat(8 + i * 4, (1 - t) * (1 - t));
      }
      c.drawRect(Offset.zero & size, Paint()..shader = light);
      if (fade >= 1) return;
    }
    // No shader backend or saver mode. Static curved rays remain visible.
    final p = Paint()..style = PaintingStyle.stroke;
    final w = size.width / 7;
    final rnd = math.Random(559);
    final rows = (size.height / w).ceil() + 3;
    final grid = List.generate(
      rows,
      (y) => List.generate(
        11,
        (x) => Offset(
          (x - 1 + .48 * y.remainder(2) + (rnd.nextDouble() - .5) * .56) * w,
          (y - 1 + (rnd.nextDouble() - .5) * .55) * w,
        ),
      ),
    );
    final path = Path();
    for (var y = 1; y < rows; y++) {
      for (var x = 1; x < 10; x++) {
        final a = grid[y - 1][x], b = grid[y][x], d = grid[y][x - 1];
        void ray(Offset a, Offset b) {
          final axis = b - a;
          final mid =
              (a + b) * .5 +
              Offset(axis.dy, -axis.dx) * ((rnd.nextDouble() - .5) * .54);
          path.moveTo(a.dx, a.dy);
          path.quadraticBezierTo(mid.dx, mid.dy, b.dx, b.dy);
        }

        ray(a, b);
        ray(b, d);
      }
    }
    c.drawPath(
      path,
      p
        ..color = Colors.white.withValues(alpha: (1 - fade) * base * .094)
        ..strokeWidth = 4,
    );
    c.drawPath(
      path,
      p
        ..color = Colors.white.withValues(alpha: (1 - fade) * base * .138)
        ..strokeWidth = 1.4,
    );
  }

  @override
  bool shouldRepaint(_PoolPaint old) =>
      old.surface != surface || old.dark != dark;
}

// The crest reflects light above the submerged cards. Its bright and shaded
// edges travel with the refracted numbers, leaving a softer second wave.
class _RippleLight extends CustomPainter {
  _RippleLight(this.surface, this.dark) : super(repaint: surface);
  final _WaterSurface surface;
  final bool dark;

  // The sun catches the near and far slopes, but neither side is a
  // complete circle. Draw only these tapered crests over the dates.
  static final _crest = Path()
    ..moveTo(-.99, -.12)
    ..cubicTo(-.92, -.56, -.56, -1.03, -.065, -1.014)
    ..cubicTo(.22, -1.01, .45, -.91, .62, -.802)
    ..cubicTo(.39, -.90, .19, -.977, -.067, -.97)
    ..cubicTo(-.58, -.952, -.887, -.53, -.99, -.12)
    ..close();

  @override
  void paint(Canvas c, Size s) {
    if (surface.rings.isEmpty) return;
    final pen = Paint();
    final peak = Color(dark ? 0xffbceeff : 0xffffffff);
    for (final r in surface.rings) {
      final t = unit((surface.elapsed - r.birth) / _rippleLife);
      final focus = Offset(r.point.dx * s.width, r.point.dy * s.height);
      final radius = _front(t);
      final fade = (1 - t) * (1 - t);
      void crest(double radius, double opacity, double angle) {
        if (radius < 3 || opacity < .02) return;
        c.save();
        c.translate(focus.dx, focus.dy);
        c.rotate(angle);
        c.scale(radius);
        c.drawPath(
          _crest,
          pen..color = peak.withValues(alpha: opacity * (dark ? .42 : .8)),
        );
        c.restore();
      }

      final tilt = .17 * math.sin(r.point.dx * 6 + t * 4);
      crest(radius, fade, tilt);
      crest(radius * .986, fade * .78, math.pi + tilt * .6);
      crest(radius - 15 - 12 * t, fade * .52, tilt - .24);
      crest(radius - 14 - 14 * t, fade * .38, math.pi + tilt - .14);
    }
  }

  @override
  bool shouldRepaint(_RippleLight old) =>
      surface != old.surface || dark != old.dark;
}
