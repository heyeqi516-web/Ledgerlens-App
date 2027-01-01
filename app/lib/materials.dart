part of 'main.dart';

/// The dock samples the background once. Its rim and the smaller sliding
/// selectors use only bounded gradient strokes, never a second backdrop.
class _GlassRim extends CustomPainter {
  const _GlassRim(
    this.dark, {
    this.lift = 0,
    this.direction = 0,
    this.radius = 45,
  });
  final bool dark;
  final double lift, direction, radius;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.shortestSide < 6) return;
    final bounds = Offset.zero & size;
    final lens = RRect.fromRectAndRadius(bounds, Radius.circular(radius));
    final light = Colors.white;
    final ink = dark ? Colors.black : const Color(0xff4c6d91);
    final line = Paint()..style = PaintingStyle.stroke;
    // Inset light on the shoulder and a much narrower reflected bottom lip.
    final peak = (dark ? .19 : .42) + lift * .22;
    final hi = light.withValues(alpha: peak);
    canvas.drawRRect(
      lens.deflate(1.85),
      line
        ..strokeWidth = 2.9
        ..shader = ui.Gradient.linear(
          bounds.topCenter,
          bounds.bottomCenter,
          [
            hi,
            hi.withValues(alpha: 0),
            ink.withValues(alpha: 0),
            ink.withValues(alpha: .075),
            hi.withValues(alpha: peak * .6),
          ],
          const [0, .21, .74, .94, 1],
        ),
    );
    // Moving the highlight along the curved rim gives a directional cue on
    // reversal without reflowing the labels or blurring the underlying text.
    final shift = direction * size.width * .24;
    canvas.drawRRect(
      lens.deflate(.6),
      line
        ..strokeWidth = 1.1
        ..shader = ui.Gradient.linear(
          Offset(size.width * .18 + shift, 0),
          Offset(size.width * .82 + shift, size.height),
          [
            light.withValues(alpha: dark ? .46 + lift * .22 : .97),
            light.withValues(alpha: dark ? .13 : .60),
            ink.withValues(alpha: dark ? .33 : .18),
            light.withValues(alpha: dark ? .27 + lift * .23 : .92),
          ],
          const [0, .38, .68, 1],
        ),
    );
  }

  @override
  bool shouldRepaint(_GlassRim old) =>
      old.dark != dark ||
      old.lift != lift ||
      old.direction != direction ||
      old.radius != radius;
}

/// A translated highlight can swell on press and extend while travelling.
/// The target bounds, layout and text always stay in place.
class _GlassSelection extends StatelessWidget {
  const _GlassSelection({
    required this.fill,
    required this.dark,
    required this.direction,
    this.lift = 0,
    this.radius = 45,
    this.dockKey,
  });
  final Color fill;
  final bool dark;
  final double direction, lift, radius;
  final Key? dockKey;

  @override
  Widget build(BuildContext context) {
    final high = MediaQuery.highContrastOf(context);
    final dock = dockKey != null;
    final stretch = lensScale(lift, direction, dock: dock);
    final wash = mix(fill, Colors.white, dark ? .14 : .45);
    final shade = mix(fill, const Color(0xff1b528e), dark ? .07 : .045);
    return Transform.scale(
      scaleX: stretch.width,
      scaleY: stretch.height,
      child: DecoratedBox(
        key: dockKey,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          gradient: LinearGradient(
            begin: Alignment(-.38 + .6 * direction, -1),
            end: Alignment(.38 + .6 * direction, 1),
            colors: high
                ? [fill, fill]
                : dock
                ? [
                    (dark ? const Color(0xff91bcf7) : Colors.white).withValues(
                      alpha: .38 - lift * .12,
                    ),
                    (dark ? const Color(0xff235192) : const Color(0xffadd2ff))
                        .withValues(alpha: .36 - lift * .20),
                    (dark ? const Color(0xff648dca) : const Color(0xffcfe6ff))
                        .withValues(alpha: .48 - lift * .14),
                  ]
                : [
                    wash.withValues(alpha: .91),
                    fill.withValues(alpha: .74),
                    shade.withValues(alpha: .88),
                  ],
          ),
          border: high
              ? Border.all(
                  color: dark ? Colors.white : Colors.black,
                  width: 1.5,
                )
              : null,
          boxShadow: high
              ? null
              : dock
              ? const [
                  BoxShadow(
                    color: Color(0x17112747),
                    offset: Offset(0, 2),
                    blurRadius: 4,
                  ),
                ]
              : const [
                  BoxShadow(
                    color: Color(0x1c132638),
                    offset: Offset(0, 2),
                    blurRadius: 4,
                  ),
                  BoxShadow(color: Color(0x16132638), blurRadius: 1),
                ],
        ),
        child: high
            ? null
            : CustomPaint(
                foregroundPainter: _GlassRim(
                  dark,
                  lift: lift,
                  direction: direction,
                  radius: radius,
                ),
              ),
      ),
    );
  }
}

/// The darker fibrous finishes are painted once, independently of the
/// sliding selection and each icon. All shapes are generated at view size.
class _DockSurface extends StatelessWidget {
  const _DockSurface(
    this.style, {
    this.backdrop,
    this.visuals,
    this.inset = 6,
    required this.child,
  });
  final _DockVisuals? visuals;
  final double inset;
  final _Finish style;
  final BackdropKey? backdrop;
  final Widget child;
  static final _glassBlur = ui.ImageFilter.blur(sigmaX: 3.6, sigmaY: 3.6);
  @override
  Widget build(BuildContext context) {
    final dark = context.dark;
    final glass = style == _Finish.glass;
    final organic = style.textured;
    final highContrast = MediaQuery.highContrastOf(context);
    final allowBlur =
        !highContrast &&
        visuals?.reduce != true &&
        !MediaQuery.disableAnimationsOf(context);
    final clear = glass && allowBlur;
    final fill = context.studio
        ? (dark ? const Color(0xff202c3e) : const Color(0xfffdfefe))
        : dark
        ? const Color(0xff302f34)
        : const Color(0xfffffdf9);
    const edge = BorderRadius.all(Radius.circular(45));
    final refract =
        clear && visuals?.count == 5 && ui.ImageFilter.isShaderFilterSupported;
    Widget layers(Widget foreground) {
      if (refract) {
        return _DockBackdrop(visuals!, inset, dark, child: foreground);
      }
      return BackdropFilter(
        enabled: allowBlur,
        backdropGroupKey: backdrop,
        filter: _glassBlur,
        child: foreground,
      );
    }

    final body = organic
        ? Stack(
            fit: StackFit.passthrough,
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _Fabric(
                      style,
                      context.classic,
                      MediaQuery.devicePixelRatioOf(context),
                    ),
                    isComplex: true,
                  ),
                ),
              ),
              if (context.classic && visuals != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        key: const Key('dock-plants'),
                        painter: _FieldTips(style, visuals!, inset),
                      ),
                    ),
                  ),
                ),
              child,
            ],
          )
        : !glass
        ? DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: edge,
              color: fill,
              border: Border.all(
                color: dark ? const Color(0xff3a485a) : const Color(0xffebeff5),
                width: .8,
              ),
            ),
            child: child,
          )
        : ClipRRect(
            borderRadius: edge,
            child: layers(
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: edge,
                  border: clear
                      ? null
                      : Border.all(
                          color: Colors.white.withValues(
                            alpha: dark ? .19 : .9,
                          ),
                          width: .85,
                        ),
                  gradient: LinearGradient(
                    begin: clear ? Alignment.topCenter : Alignment.topLeft,
                    end: clear ? Alignment.bottomCenter : Alignment.bottomRight,
                    stops: clear ? const [0, .20, 1] : null,
                    colors: clear
                        ? [
                            Colors.white.withValues(alpha: dark ? .105 : .37),
                            (dark
                                    ? const Color(0xff141c28)
                                    : const Color(0xfff6faff))
                                .withValues(
                                  alpha: refract
                                      ? .15
                                      : dark
                                      ? .37
                                      : .38,
                                ),
                            (dark ? const Color(0xff2e394b) : Colors.white)
                                .withValues(
                                  alpha: refract
                                      ? .21
                                      : dark
                                      ? .40
                                      : .45,
                                ),
                          ]
                        : [fill, fill],
                  ),
                ),
                child: clear && !refract && visuals != null
                    ? CustomPaint(
                        painter: _DockInkContrast(dark, visuals!.count, inset),
                        child: child,
                      )
                    : child,
              ),
            ),
          );
    // Cache only the two stationary outlines. The lens moves and stretches
    // independently and never creates a size-dependent mask during a drag.
    return CustomPaint(
      key: const Key('dock-shadow-surface'),
      foregroundPainter: clear ? _GlassRim(dark) : null,
      painter: _PaperShadows(
        45,
        hollow: clear,
        BoxShadow(
          color: Colors.black.withValues(
            alpha: dark
                ? .33
                : organic
                ? .19
                : .12,
          ),
          offset: const Offset(0, 7),
          blurRadius: organic ? 12 : 21,
        ),
        const BoxShadow(
          color: Color(0x15161110),
          blurRadius: 3,
          offset: Offset(0, 2),
        ),
      ),
      child: body,
    );
  }
}

// Record static decoration at the current screen density. Caching a Picture
// alone would still submit every triangle or blur to the GPU during fades.
ui.Image _materialTexture(Size size, double ratio, void Function(Canvas) draw) {
  final recorder = ui.PictureRecorder();
  draw(Canvas(recorder)..scale(ratio));
  final picture = recorder.endRecording();
  try {
    return picture.toImageSync(
      (size.width * ratio).ceil(),
      (size.height * ratio).ceil(),
    );
  } finally {
    picture.dispose();
  }
}

class _Fabric extends CustomPainter {
  _Fabric(this.style, this.classic, this.ratio);
  final _Finish style;
  final bool classic;
  bool get grass => classic && style == _Finish.meadow;
  final double ratio;
  // The main dock, search disc and preview are independent of the cursor
  // and of the device theme. Reuse their meshes on page changes and resize
  // without retaining an unbounded collection of window sizes.
  static final _meadows = <(int, Size, double), ui.Image>{};
  static void clearMeadows() => _disposeTextures(_meadows);

  static const dyes = [
    [
      Color(0xff102900),
      Color(0xff387211),
      Color(0xff6f9c1e),
      Color(0xffd4f573),
    ],
    [
      Color(0xff193248),
      Color(0xff40627b),
      Color(0xff8ab4cf),
      Color(0xffd5f9ff),
    ],
    [
      Color(0xff3e220e),
      Color(0xff85521b),
      Color(0xffd5a347),
      Color(0xffffe995),
    ],
  ];
  @override
  void paint(Canvas c, Size size) {
    if (!classic) {
      _paint(c, size);
      return;
    }
    // Include the free blade tips beyond the rounded plate in the texture.
    final pad = (6 * ratio).ceil() / ratio;
    final bounds = (Offset.zero & size).inflate(pad);
    final meadow = _meadows.putIfAbsent(
      (style.id, size, ratio),
      () => _materialTexture(bounds.size, ratio, (canvas) {
        canvas.translate(pad, pad);
        if (size.width == size.height && size.width >= 48) {
          // Inset the disc only. The surrounding search target stays full size.
          canvas.translate(5, 3);
          _paint(canvas, Size.square(size.width - 6));
        } else {
          _paint(canvas, size);
        }
      }),
    );
    if (_meadows.length > 12) {
      _meadows.remove(_meadows.keys.first)?.dispose();
    }
    c.drawImageRect(
      meadow,
      Offset.zero & (bounds.size * ratio),
      bounds,
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  void _paint(Canvas c, Size size) {
    final col = switch (style) {
      _Finish.meadow => dyes[0],
      _Finish.frost => dyes[1],
      _Finish.wheat => dyes[2],
      _ => throw StateError('Solid buttons do not have a texture'),
    };
    final w = size.width, h = size.height, r = math.min(w, h) / 2;
    final rect = Offset.zero & size;
    final edge = RRect.fromRectAndRadius(rect, Radius.circular(r));
    final p = Paint();
    c.drawRRect(
      edge,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [col[2], col[1], col[0]],
        ).createShader(rect),
    );
    final rand = math.Random(592);
    // Short blades follow a slowly rotating nap. Vertex colours carry a
    // brighter tip, a desaturated base and a little perimeter falloff.
    final n = grass
        ? (w * h * .98).round().clamp(410, 18200)
        : (w * h * .48).round().clamp(410, 9300);
    // Build the engine's native vertex arrays directly. No growable lists
    // or intermediate arrays per blade on the first frame of a new size.
    final capacity = n.toInt() * 3;
    final data = Uint8List(capacity * 12).buffer;
    final points = data.asFloat32List(0, capacity * 2);
    final colors = data.asInt32List(capacity * 8);
    int used = 0;
    void vertex(double x, double y, int argb) {
      points[used * 2] = x;
      points[used * 2 + 1] = y;
      colors[used++] = argb;
    }

    for (int i = 0; i < n; i++) {
      final x = rand.nextDouble() * w, y = rand.nextDouble() * h;
      final pos = Offset(x, y);
      if (!edge.contains(pos)) continue;
      final out = pos - Offset(x.clamp(r, w - r), h / 2);
      final rim = out.distance / r;
      final crest = grass && rim > .876;
      // Wind combs the inner tufts together. Tips at the edge point
      // away from the roots, including at the bottom of the capsule.
      final angle = crest
          ? math.atan2(out.dx, -out.dy) + (rand.nextDouble() - .5) * 2.44
          : math.sin(x * .089 + y * .032) * (grass ? 1.45 : .74) +
                math.sin(y * .23 + x * .012) * (grass ? .76 : .38) +
                (rand.nextDouble() - .5) * (grass ? 1.95 : 1.5);
      final length =
          (grass
              ? 1.75 + rand.nextDouble() * 3.22
              : 2 + rand.nextDouble() * 4.6) *
          (r < 20 ? .57 : 1);
      final dx = math.sin(angle), dy = -math.cos(angle);
      final halfWidth = grass
          ? .142 + rand.nextDouble() * .35
          : .33 + rand.nextDouble() * .67;
      final ax = dy * halfWidth, ay = -dx * halfWidth;
      final intensity = unit(
        rand.nextDouble() * .76 +
            .32 * (1 - y / h) +
            (grass ? .17 : .11) * math.sin(x * .14 - y * .22) -
            rim * rim * .11,
      );
      final lower = mix(col[0], col[1], intensity).toARGB32();
      final upper = mix(
        col[1],
        col[3],
        intensity * (grass ? .48 + .52 * intensity : intensity),
      );
      vertex(x - ax, y - ay, lower);
      vertex(x + ax, y + ay, lower);
      vertex(x + dx * length, y + dy * length, upper.toARGB32());
    }
    if (used > 0) {
      final fibers = ui.Vertices.raw(
        ui.VertexMode.triangles,
        data.asFloat32List(0, used * 2),
        colors: data.asInt32List(capacity * 8, used),
      );
      c.drawVertices(fibers, BlendMode.dst, p..color = Colors.white);
      fibers.dispose();
    }
    c.drawRRect(
      edge,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0x18fffed2),
            Color(0x1503070b),
            Color(0x3103070b),
            Color(0x56020507),
          ],
        ).createShader(rect),
    );
    if (classic && style == _Finish.frost) {
      _frost(c, size, edge, rand);
      return;
    }
    if (classic && style == _Finish.wheat) {
      _wheat(c, size, edge, rand);
      return;
    }
    if (w < 44) return;
    void bloom(double x, double y, double scale) {
      c.save();
      c.translate(x, y);
      c.scale(scale);
      c.drawCircle(const Offset(.3, 1.3), 3.6, p..color = Colors.black26);
      for (int j = 0; j < 5; j++) {
        c.drawOval(
          const Rect.fromLTWH(-1.27, -3.86, 2.54, 3.45),
          p
            ..color = style == _Finish.frost
                ? const Color(0xffe8f5ff)
                : const Color(0xfffff7dc),
        );
        c.rotate(2 * math.pi / 5);
      }
      c.drawCircle(Offset.zero, 1.42, p..color = const Color(0xffeba43a));
      c.restore();
    }

    if (w > 108) {
      bloom(w * .074, h * .197, 1.22);
      bloom(w * .108, h * .087, .87);
      bloom(w * .14, h * .133, .51);
      bloom(w * .33, h * .871, .67);
      bloom(w * .782, h * .072, .66);
      bloom(w * .816, h * .14, .91);
      bloom(w * .948, h * .787, .77);
    } else {
      bloom(w * .525, h * .086, .64);
      bloom(w * .644, h * .142, .91);
    }
  }

  // The two long edges catch the light. The centre stays subdued behind
  // the captions. These paths only run when a new texture is created.
  void _frost(Canvas c, Size size, RRect edge, math.Random rng) {
    final w = size.width, h = size.height;
    c.save();
    c.clipRRect(edge);
    final snow = Paint();
    for (int i = 0; i < (w * h * .069).round(); i++) {
      final x = rng.nextDouble() * w, t = rng.nextDouble();
      final y =
          (i.isEven ? t * t : 1 - t * t) * h * .50 + (i.isOdd ? h * .50 : 0);
      final light = (y / h - .5).abs() * 2;
      snow.color = const Color(0xffe3f8ff)
          .withValues(alpha: .09 + .39 * light * rng.nextDouble());
      c.drawCircle(Offset(x, y), .19 + rng.nextDouble() * light * .98, snow);
    }
    final branches = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < w / 4; i++) {
      final t = rng.nextDouble();
      c.save();
      c.translate(t * w, i.isEven ? -2 : h + 2);
      c.rotate((i.isEven ? math.pi : 0) + (rng.nextDouble() - .5) * 1.5);
      final length = h * (.06 + rng.nextDouble() * .32);
      branches
        ..color = const Color(0xffdcf7ff)
            .withValues(alpha: .16 + rng.nextDouble() * .32)
        ..strokeWidth = .35 + rng.nextDouble() * .46;
      c.drawLine(Offset.zero, Offset(0, -length), branches);
      for (int j = 0; j < 4; j++) {
        final y = length * (.15 + j * .168);
        final half = (length - y) * .43;
        c.drawLine(Offset(0, -y), Offset(half, -y - half), branches);
        c.drawLine(Offset(0, -y), Offset(-half, -y - half), branches);
      }
      c.restore();
    }
    c.restore();
    for (final (x, y, scale)
        in w > 108
            ? const [
                (.056, .24, .95),
                (.092, .117, .58),
                (.387, .88, .53),
                (.68, .118, .63),
                (.949, .733, .82),
              ]
            : const [(.32, .18, .8), (.76, .762, .57)]) {
      _FieldTips.crystal(
        c,
        x * w,
        y * h,
        scale * (h < 40 ? .72 : 1.0),
        .13,
        .86,
      );
    }
  }

  void _wheat(Canvas c, Size size, RRect edge, math.Random rng) {
    final w = size.width, h = size.height;
    c.save();
    c.clipRRect(edge);
    final straw = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < w * .52; i++) {
      final x = rng.nextDouble() * w;
      final scale = .33 + rng.nextDouble() * .54;
      final length = h * (.21 + scale * .69);
      straw
        ..strokeWidth = .3 + rng.nextDouble() * .8
        ..color = (i.isEven ? const Color(0xfff7ce72) : const Color(0xff482408))
            .withValues(alpha: .1 + rng.nextDouble() * .21);
      c.drawLine(
        Offset(x, h),
        Offset(x + length * .31 + math.cos(x * .16) * 8, h - length),
        straw,
      );
    }
    for (int i = 0; i < w / 7; i++) {
      final x = rng.nextDouble() * w;
      final y = h * (.31 + rng.nextDouble() * .75);
      _FieldTips.ear(
        c,
        x,
        y,
        .6 + rng.nextDouble() * .92,
        .22 + .5 * math.sin(x * .11 + y * .056),
        .19 + rng.nextDouble() * .26,
      );
    }
    c.restore();
    if (w <= 108) {
      _FieldTips.ear(c, w * .61, h * .88, h / 43, .72, .8);
      _FieldTips.ear(c, w * .50, h * .98, h / 59, .86, .66);
    }
  }

  @override
  bool shouldRepaint(_Fabric old) =>
      old.style != style || old.classic != classic || old.ratio != ratio;
}

/// Small silhouettes on the rim belong to the moving layer. Hundreds of
/// strands, crystals and stems behind them are baked by [_Fabric]. The
/// gesture's own progress drives the bend, so holding still costs no frames.
class _FieldTips extends CustomPainter {
  _FieldTips(this.style, this.visuals, this.inset)
    : super(repaint: visuals.motion);
  final _Finish style;
  final _DockVisuals visuals;
  final double inset;
  static final _flake = _branches();
  static Path _branches() {
    final p = Path();
    for (int ray = 0; ray < 6; ray++) {
      final a = math.pi * ray / 3;
      Offset turn(double x, double y) => Offset(
        x * math.cos(a) - y * math.sin(a),
        x * math.sin(a) + y * math.cos(a),
      );
      void spoke(double y, double u, double v) {
        final start = turn(0, y), end = turn(u, v);
        p
          ..moveTo(start.dx, start.dy)
          ..lineTo(end.dx, end.dy);
      }

      spoke(0, 0, -5.6);
      spoke(-2.9, -1.74, -4.33);
      spoke(-2.9, 1.74, -4.33);
    }
    return p;
  }

  static void crystal(
    Canvas c,
    double x,
    double y,
    double scale,
    double angle,
    double light,
  ) {
    c.save();
    c.translate(x, y);
    c.rotate(angle);
    c.scale(scale);
    c.drawPath(
      _flake,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.05
        ..color = const Color(0xffeefeff).withValues(alpha: light),
    );
    c.restore();
  }

  static final _grainLeft = _kernels(-1);
  static final _grainRight = _kernels(1);
  static Path _kernels(int side) {
    final p = Path();
    for (int j = 0; j < 4; j++) {
      final y = -4.4 - j * 2.54 + (side < 0 ? 0 : .96);
      final x = (2.92 - j * .29) * side;
      p
        ..moveTo(0, y)
        ..quadraticBezierTo(x * 1.03, y - .65, x, y - 3.96)
        ..quadraticBezierTo(0, y - 2.96, 0, y)
        ..close();
    }
    return p;
  }

  static final _straw = Path()
    ..moveTo(0, 0)
    ..quadraticBezierTo(-.24, -6, 0, -17.7)
    ..moveTo(-2.4, -13)
    ..lineTo(-3.6, -17.5)
    ..moveTo(2.3, -12.7)
    ..lineTo(3.5, -17.1);
  static void ear(
    Canvas c,
    double x,
    double y,
    double scale,
    double angle,
    double light,
  ) {
    c.save();
    c.translate(x, y);
    c.rotate(angle);
    c.scale(scale);
    final p = Paint()..color = const Color(0xffffedaa).withValues(alpha: light);
    c.drawPath(_grainLeft, p);
    p.color = const Color(0xffffbc44).withValues(alpha: light);
    c.drawPath(_grainRight, p);
    p
      ..color = const Color(0xffffdf8b).withValues(alpha: light)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = .6;
    c.drawPath(_straw, p);
    c.restore();
  }

  static final _blades = Path()
    ..moveTo(-1, 0)
    ..quadraticBezierTo(-1.8, -4, -5.8, -7)
    ..quadraticBezierTo(-2, -3, -.3, 0)
    ..moveTo(-.5, 0)
    ..quadraticBezierTo(-1, -6, -2.8, -10)
    ..quadraticBezierTo(.75, -5, .7, 0)
    ..moveTo(.2, 0)
    ..quadraticBezierTo(1, -6, 4.7, -8.8)
    ..quadraticBezierTo(2, -4, 1, 0)
    ..moveTo(.5, 0)
    ..quadraticBezierTo(2, -3, 6, -4.7)
    ..quadraticBezierTo(2, -2.1, 1, 0);
  @override
  void paint(Canvas c, Size size) {
    final w = size.width, h = size.height;
    if (w < h) return;
    final step = (w - inset * 2) / visuals.count;
    final center = inset + (visuals.x + .5) * step;
    final lift = visuals.reduce ? 0.0 : visuals.lift;
    final lower = math.min(w, h) * .5;
    // Positive to the right, negative to the left. Tips bend away from
    // the finger then return as the moving contact leaves their patch.
    double deflect(double x) {
      final d = (x - center) / step;
      if (d.abs() >= 1.3) return 0;
      final a = 1 - d.abs() / 1.3;
      return d * a * a * lift * 3.72;
    }

    if (style == _Finish.meadow) {
      final p = Paint();
      final count = ((w - lower * 2) / 10).round();
      for (int i = 0; i < count; i++) {
        final t = (i + .5) / count;
        final x = lower + (w - lower * 2) * t;
        final bend = deflect(x);
        final y = 4.8 + math.cos(i * 4.17) * 1.26;
        c.save();
        c.translate(x, y);
        c.rotate(.46 * math.sin(i * 2.1) + .93 * bend);
        c.scale(.84, (.67 + .19 * math.sin(i * 5.36)) * (1 - .15 * bend.abs()));
        p.color = i % 3 == 0
            ? const Color(0xcc528016)
            : const Color(0xbc91ae2b);
        c.drawPath(_blades, p);
        c.restore();
      }
      if (lift > 0) {
        // Inside the capsule, shorter blades peek out around the pressed
        // icon, without ever crossing the foreground text or gestures.
        for (int i = -5; i <= 5; i++) {
          final x = (center / 8).round() * 8 + i * 8.0;
          final d = (x - center) / 42;
          if (x < 14 || x > w - 14 || d.abs() >= 1) continue;
          final opacity = (1 - d * d) * lift;
          c.save();
          c.translate(x, h - 1 - ((x / 8).round() % 2) * 3);
          c.rotate(deflect(x) + math.sin(.17 * x) * .48);
          p.color = const Color(0xffd7f252).withValues(alpha: .72 * opacity);
          c.drawPath(_blades, p);
          c.restore();
        }
      }
    } else if (style == _Finish.frost) {
      if (lift <= 0) return;
      for (int i = 0; i < w / 8; i++) {
        final x = i * 8.0 + 4;
        final t = unit(1 - (x - center).abs() / (step * 1.05));
        if (t == 0 || x < 12 || x > w - 12) continue;
        final strength = ease(t) * lift;
        final rise = (5 + math.sin(i * 4.08) * 2.5) * strength;
        final y = i.isEven ? 9 - rise : h - 10 + rise;
        crystal(
          c,
          x + deflect(x) * 6,
          y,
          .34 + strength * .50,
          deflect(x) * 1.2 + i * .48,
          strength,
        );
      }
    } else {
      for (final (x, y, scale, angle) in const [
        (.049, .35, 1.01, .43),
        (.081, .25, .78, .42),
        (.222, .966, .69, .82),
        (.362, .205, .68, .58),
        (.488, .99, .90, .41),
        (.638, .2, .66, .7),
        (.748, .99, .59, .47),
        (.851, .28, .94, .56),
        (.939, .824, .76, .64),
      ]) {
        final bend = deflect(x * w);
        ear(
          c,
          x * w,
          y * h,
          scale * (1 + .15 * bend.abs()),
          angle + bend * .88,
          .88,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_FieldTips old) =>
      old.style != style || old.visuals != visuals || old.inset != inset;
}

// Backends without adaptive refraction need a soft contrast floor directly
// behind the glyphs. Keep the outer shoulder clear rather than frosting it.
class _DockInkContrast extends CustomPainter {
  const _DockInkContrast(this.dark, this.count, this.inset);
  final bool dark;
  final int count;
  final double inset;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 2 * size.height) return;
    final step = (size.width - 2 * inset) / count;
    final ink = dark ? const Color(0xff0e1521) : Colors.white;
    final r = size.height * .53;
    final paint = Paint();
    for (int i = 0; i < count; ++i) {
      if (count == 5 && i == 2) continue;
      final c = Offset(inset + (i + .5) * step, size.height * .535);
      paint.shader = ui.Gradient.radial(
        c,
        r,
        [
          ink.withValues(alpha: .46),
          ink.withValues(alpha: .36),
          ink.withValues(alpha: 0),
        ],
        const [0, .49, 1],
      );
      canvas.drawCircle(c, r, paint);
    }
  }

  @override
  bool shouldRepaint(_DockInkContrast old) =>
      dark != old.dark || count != old.count || inset != old.inset;
}

// Only the bounded, five-slot dock uses the refracting backdrop. Each visible
// instance owns its uniforms. The rest of the UI never needs a screen capture.
class _DockBackdrop extends StatefulWidget {
  const _DockBackdrop(
    this.visuals,
    this.inset,
    this.dark, {
    required this.child,
  });
  final _DockVisuals visuals;
  final double inset;
  final bool dark;
  final Widget child;

  @override
  State<_DockBackdrop> createState() => _DockBackdropState();
}

class _DockBackdropState extends State<_DockBackdrop> {
  static Future<ui.FragmentProgram>? _program;
  ui.FragmentShader? shader;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final program = await (_program ??= ui.FragmentProgram.fromAsset(
        DockRefraction.asset,
      ));
      if (mounted) setState(() => shader = program.fragmentShader());
    } on Exception {
      _program = null;
    }
  }

  @override
  void dispose() {
    shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final glass = shader;
    if (glass == null) {
      return BackdropFilter(
        filter: _DockSurface._glassBlur,
        child: widget.child,
      );
    }
    final view = widget.visuals;
    final dpr = View.of(context).devicePixelRatio;
    return AnimatedBuilder(
      animation: view.motion,
      child: widget.child,
      builder: (_, content) => BackdropFilter(
        filterConfig: DockRefraction(
          shader: glass,
          physicalBounds: () => DockRefraction.physicalRect(
            context.findRenderObject()! as RenderBox,
            dpr,
          ),
          inset: widget.inset,
          slots: view.count,
          position: view.x,
          travel: view.direction(),
          lift: view.lift,
          dark: widget.dark,
          labels: view.labels,
        ),
        child: content,
      ),
    );
  }
}
