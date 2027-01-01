part of 'main.dart';

void _disposeTextures<K>(Map<K, ui.Image> cache) {
  for (final image in cache.values) {
    image.dispose();
  }
  cache.clear();
}

// One tile of uncoated stock, generated once. Its period is in logical pixels
// so repeated fibres don't become bands when the card lifts or rotates.
ui.Image? _stock;
Future<ui.Image> _grain() async {
  const w = 192;
  final bytes = Uint8List(w * w * 4);
  final rng = math.Random(382);
  for (int i = 0; i < bytes.length; i += 4) {
    final v = rng.nextInt(256);
    bytes[i] = v;
    bytes[i + 1] = v;
    bytes[i + 2] = v;
    bytes[i + 3] = 255;
  }
  final b = await ui.ImmutableBuffer.fromUint8List(bytes);
  final d = ui.ImageDescriptor.raw(
    b,
    width: w,
    height: w,
    pixelFormat: ui.PixelFormat.rgba8888,
  );
  final codec = await d.instantiateCodec();
  final frame = await codec.getNextFrame();
  codec.dispose();
  d.dispose();
  b.dispose();
  return frame.image;
}

void fibre(Canvas c, Path path, {double strength = .05}) {
  if (_stock == null) return;
  final shader = ui.ImageShader(
    _stock!,
    TileMode.repeated,
    TileMode.repeated,
    Matrix4.diagonal3Values(.56, .56, 1).storage,
    filterQuality: FilterQuality.low,
  );
  c.drawPath(
    path,
    Paint()
      ..shader = shader
      ..color = Colors.white.withValues(alpha: strength),
  );
  shader.dispose();
}

void shade(
  Canvas c,
  Path p,
  double blur,
  double dy,
  Color color, {
  double dx = 0,
}) {
  c.save();
  c.translate(dx, dy);
  c.drawPath(
    p,
    Paint()
      ..color = color
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur),
  );
  c.restore();
}

Path ticketShape(Size size) {
  final w = size.width, h = size.height, y = h * .626;
  final r = w * .139, n = w * .045;
  return Path()
    ..moveTo(r, 0)
    ..lineTo(w - r, 0)
    ..arcToPoint(Offset(w, r), radius: Radius.circular(r))
    ..lineTo(w, y - n)
    ..arcToPoint(Offset(w, y + n), radius: Radius.circular(n), clockwise: false)
    ..lineTo(w, h - r)
    ..arcToPoint(Offset(w - r, h), radius: Radius.circular(r))
    ..lineTo(r, h)
    ..arcToPoint(Offset(0, h - r), radius: Radius.circular(r))
    ..lineTo(0, y + n)
    ..arcToPoint(Offset(0, y - n), radius: Radius.circular(n), clockwise: false)
    ..lineTo(0, r)
    ..arcToPoint(Offset(r, 0), radius: Radius.circular(r))
    ..close();
}

void perforate(
  Canvas canvas,
  Offset a,
  Offset b,
  Color color, {
  double step = 10,
  double stroke = 1,
}) {
  final line = Paint()
    ..strokeWidth = stroke
    ..color = color
    ..strokeCap = StrokeCap.round;
  final count = math.max(1, ((b - a).distance / step).round());
  for (int i = 0; i < count; i++) {
    canvas.drawLine(
      Offset.lerp(a, b, (i + .18) / count)!,
      Offset.lerp(a, b, (i + .8) / count)!,
      line,
    );
  }
}

class _StockPainter extends CustomPainter {
  _StockPainter(this.tone, {this.front = false}) : tile = _stock;
  final ui.Image? tile;
  final Color tone;
  final bool front;
  static final _faces = <(Color, bool), ui.Image>{};
  static void clear() => _disposeTextures(_faces);
  @override
  void paint(Canvas c, Size size) {
    if (!front) {
      _print(c, size);
      return;
    }
    face(c, size);
  }

  // Fade ink by painting the same blank paper back over the print area.
  // Single-image blending avoids rasterising the entire typeset card to
  // an intermediate surface for every change of finger position.
  void face(Canvas c, Size size, {double? wash}) {
    final card = _faces.putIfAbsent((tone, tile != null), () {
      final rec = ui.PictureRecorder();
      final out = Canvas(rec)
        ..scale(3.25)
        ..translate(28, 28);
      _print(out, const Size(176, 256));
      final source = rec.endRecording();
      final img = source.toImageSync(754, 1014);
      source.dispose();
      return img;
    });
    final paint = Paint()..filterQuality = FilterQuality.low;
    final full = (Offset.zero & size).inflate(28 * size.width / 176);
    const source = Rect.fromLTWH(0, 0, 754, 1014);
    if (wash == null) {
      c.drawImageRect(card, source, full, paint);
      return;
    }
    final ink = Rect.fromLTRB(
      size.width * .046,
      size.height * .038,
      size.width * .954,
      size.height * .944,
    );
    final dx = source.width / full.width, dy = source.height / full.height;
    final crop = Rect.fromLTRB(
      (ink.left - full.left) * dx,
      (ink.top - full.top) * dy,
      (ink.right - full.left) * dx,
      (ink.bottom - full.top) * dy,
    );
    paint.color = Colors.white.withValues(alpha: wash);
    c.drawImageRect(card, crop, ink, paint);
  }

  void _print(Canvas c, Size size) {
    final outline = ticketShape(size), rect = Offset.zero & size;
    final dark = tone.computeLuminance() < .25;
    final y = size.height * .626;
    if (front) shade(c, outline, 11, 9, const Color(0x30211726));
    shade(c, outline, front ? 2.5 : 3, front ? 2 : 3, const Color(0x2420151a));
    c.drawPath(
      outline.shift(const Offset(0, 1.4)),
      Paint()..color = mix(tone, Colors.black, .18),
    );
    c.drawPath(
      outline,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            mix(tone, Colors.white, dark ? 0.04 : .45),
            tone,
            mix(tone, const Color(0xff745a51), front ? 0.047 : .115),
          ],
          stops: const [0, .6, 1],
        ).createShader(rect),
    );
    c.drawPath(
      outline,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .82
        ..color = Colors.white.withValues(alpha: dark ? 0.12 : .65),
    );
    if (!front) return;
    fibre(c, outline, strength: dark ? .024 : .014);
    c.save();
    c.clipPath(outline);
    // A shallow fold leaves the white gaps in the perforation visible.
    // Fading to transparent black on white paper creates a grey seam.
    c.drawLine(
      Offset(14, y + .84),
      Offset(size.width - 14, y + .84),
      Paint()
        ..strokeWidth = .7
        ..color = Colors.white.withValues(alpha: dark ? .08 : .72),
    );
    perforate(
      c,
      Offset(14, y),
      Offset(size.width - 14, y),
      dark ? Colors.white38 : const Color(0xffbdbec2),
      step: 12.9,
      stroke: 1.10,
    );
    c.restore();
  }

  @override
  bool shouldRepaint(_StockPainter old) =>
      old.tone != tone || old.front != front || old.tile != tile;
}

extension InkPlate on Kind {
  Color get tone => switch (this) {
    Kind.food => const Color(0xffe76934),
    Kind.coffee => const Color(0xff996247),
    Kind.train => const Color(0xff447ab4),
    Kind.market => const Color(0xff9176aa),
    Kind.home => const Color(0xff337f83),
    Kind.music => const Color(0xffc2506c),
    Kind.cloud => const Color(0xff617fc7),
    Kind.pay => const Color(0xff128370),
  };
}

class Medallion extends StatelessWidget {
  const Medallion(this.kind, {super.key, this.size = 50});
  final Kind kind;
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _Stamp(kind)),
  );
}

class _Stamp extends CustomPainter {
  _Stamp(this.kind);
  final Kind kind;
  // Each of the eight fixed designs is baked at 4x once. A fast date
  // scrub should not re-run two blurred shadow passes per stamp per frame.
  static final _plates = <Kind, ui.Image>{};
  static void clear() => _disposeTextures(_plates);
  static const edge = 384;
  ui.Image _bake() {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..scale(4)
      ..translate(18, 18);
    _draw(canvas);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(edge, edge);
    picture.dispose();
    return image;
  }

  @override
  void paint(Canvas c, Size s) {
    final sprite = _plates.putIfAbsent(kind, _bake);
    c.drawImageRect(
      sprite,
      const Rect.fromLTWH(0, 0, 384, 384),
      (Offset.zero & s).inflate(s.width * .30),
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  void _draw(Canvas c) {
    final base = Path()
      ..addRRect(RRect.fromLTRBR(0, 0, 60, 60, const Radius.circular(16.5)));
    shade(c, base, 5.5, 4.5, const Color(0x30251410));
    shade(c, base, 1.2, 1.7, const Color(0x28251410));
    c.drawPath(base, Paint()..color = Colors.white);
    const rect = Rect.fromLTWH(4.2, 4.2, 51.6, 51.6);
    final die = RRect.fromRectAndRadius(rect, const Radius.circular(12.6));
    final tone = kind.tone;
    c.drawRRect(
      die,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            mix(tone, Colors.white, .24),
            tone,
            mix(tone, Colors.black, .09),
          ],
        ).createShader(rect),
    );
    c.drawRRect(
      die.deflate(.65),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .85
        ..color = Colors.white.withValues(alpha: .24),
    );
    final fill = Paint()..color = Colors.white;
    final line = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.55
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    void stroke(Path p) => c.drawPath(p, line);
    void bar(double x, double y, double u, double v) =>
        c.drawLine(Offset(x, y), Offset(u, v), line);
    void dot(double x, double y, double r) =>
        c.drawCircle(Offset(x, y), r, fill);
    void box(double x, double y, double u, double v, double radius) =>
        c.drawRRect(
          RRect.fromLTRBAndCorners(
            x,
            y,
            u,
            v,
            topLeft: Radius.circular(radius),
            topRight: Radius.circular(radius),
            bottomLeft: Radius.circular(radius),
            bottomRight: Radius.circular(radius),
          ),
          line,
        );
    switch (kind) {
      case Kind.food:
        c.drawPath(
          Path()
            ..moveTo(14, 30)
            ..lineTo(46, 30)
            ..quadraticBezierTo(43, 43, 30, 43)
            ..quadraticBezierTo(17, 43, 14, 30)
            ..close(),
          fill,
        );
        bar(25, 44, 35, 44);
        stroke(
          Path()
            ..moveTo(18, 26)
            ..quadraticBezierTo(20, 21, 24, 22)
            ..quadraticBezierTo(29, 15, 35, 22)
            ..quadraticBezierTo(40, 21, 42, 26),
        );
        bar(33, 25, 44, 14);
        bar(37, 27, 48, 20);
      case Kind.coffee:
        stroke(
          Path()
            ..moveTo(16, 26)
            ..lineTo(39, 26)
            ..lineTo(39, 31)
            ..cubicTo(39, 46, 16, 46, 16, 31)
            ..close(),
        );
        stroke(
          Path()
            ..moveTo(39, 28)
            ..cubicTo(49, 25, 49, 38, 39, 36),
        );
        for (final x in [24.0, 31.0]) {
          stroke(
            Path()
              ..moveTo(x, 21)
              ..cubicTo(x - 4, 17, x + 3, 17, x, 13),
          );
        }
        bar(16, 45, 43, 45);
      case Kind.train:
        box(18, 15, 42, 39, 6);
        bar(18, 29, 42, 29);
        bar(26, 20, 34, 20);
        dot(24, 34, 1.6);
        dot(36, 34, 1.6);
        bar(23, 39, 18, 46);
        bar(37, 39, 42, 46);
        bar(21, 44, 39, 44);
      case Kind.market:
        stroke(
          Path()
            ..moveTo(18, 24)
            ..lineTo(42, 24)
            ..lineTo(44, 44)
            ..lineTo(16, 44)
            ..close(),
        );
        stroke(
          Path()
            ..moveTo(24, 28)
            ..lineTo(24, 21)
            ..cubicTo(24, 12, 36, 12, 36, 21)
            ..lineTo(36, 28),
        );
      case Kind.home:
        stroke(
          Path()
            ..moveTo(30, 13)
            ..cubicTo(24, 22, 18, 27, 18, 34)
            ..cubicTo(18, 49, 42, 49, 42, 34)
            ..cubicTo(42, 27, 35, 20, 30, 13)
            ..close(),
        );
        stroke(
          Path()
            ..moveTo(24, 33)
            ..quadraticBezierTo(24, 38, 29, 39),
        );
      case Kind.pay:
        stroke(
          Path()
            ..moveTo(30, 15)
            ..lineTo(30, 36)
            ..moveTo(21, 27)
            ..lineTo(30, 36)
            ..lineTo(39, 27),
        );
        stroke(
          Path()
            ..moveTo(16, 37)
            ..lineTo(16, 44)
            ..lineTo(44, 44)
            ..lineTo(44, 37),
        );
      case Kind.music:
        dot(20, 41, 5);
        dot(37, 37, 5);
        stroke(
          Path()
            ..moveTo(24, 40)
            ..lineTo(24, 20)
            ..lineTo(41, 15)
            ..lineTo(41, 37),
        );
        bar(24, 25, 41, 20);
      case Kind.cloud:
        stroke(
          Path()
            ..moveTo(22, 40)
            ..cubicTo(10, 40, 10, 25, 20, 25)
            ..cubicTo(21, 12, 40, 12, 41, 25)
            ..cubicTo(51, 25, 51, 40, 40, 40)
            ..close(),
        );
    }
  }

  @override
  bool shouldRepaint(_Stamp old) => kind != old.kind;
}
