part of 'main.dart';

/// The navigation layer and its controls share one appearance choice.
/// Changing styles preserves the selected tab, actions and any open draft.
class _ControlStyle extends InheritedWidget {
  const _ControlStyle({
    required this.glass,
    required this.reduce,
    required this.power,
    required super.child,
  });

  final bool glass, reduce;
  final ValueNotifier<bool?> power;

  static _ControlStyle? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ControlStyle>();

  @override
  bool updateShouldNotify(_ControlStyle old) =>
      glass != old.glass || reduce != old.reduce || power != old.power;
}

/// A passive contact sensor. The actual gesture detector stays outside the
/// transform, so a long press, finger slide and a cancelled tap keep the
/// same geometry. No backdrop read for these small controls.
class _ButtonMotion extends StatefulWidget {
  const _ButtonMotion({
    required this.child,
    this.glass = false,
    this.add = false,
    this.reduce = false,
  });

  final Widget child;
  final bool glass, add, reduce;

  @override
  State<_ButtonMotion> createState() => _ButtonMotionState();
}

class _ButtonMotionState extends State<_ButtonMotion>
    with SingleTickerProviderStateMixin {
  // First compress against the fingertip, then lift the shoulder. The
  // release uses the same trajectory from any intermediate position.
  late final touch = AnimationController.unbounded(vsync: this);
  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 535,
    ratio: .68,
  );
  int? active;
  bool quietTouch = false;
  Offset hotspot = Offset.zero;

  void follow(PointerEvent e, bool first) {
    final size = context.size!;
    if (size.isEmpty) return;
    final v =
        (e.localPosition - size.center(Offset.zero)) * (2 / size.shortestSide);
    final p = v.distanceSquared > 1 ? v / v.distance : v;
    if (first) {
      hotspot = p;
    } else if ((p - hotspot).distanceSquared > .003) {
      setState(() => hotspot = Offset.lerp(hotspot, p, .58)!);
    }
  }

  void release(int pointer) {
    if (pointer != active) return;
    active = null;
    if (quietTouch || widget.reduce) {
      touch.value = 0;
    } else {
      touch.animateWith(
        SpringSimulation(
          _spring,
          math.max(touch.value, .18),
          0,
          0,
          snapToEnd: true,
        ),
      );
    }
  }

  @override
  void dispose() {
    touch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final high = MediaQuery.highContrastOf(context);
    final style = _ControlStyle.of(context);
    final fixed =
        high ||
        widget.reduce ||
        style?.reduce == true ||
        MediaQuery.disableAnimationsOf(context);
    bool still() => fixed || style?.power.value == true;
    final glass = widget.glass;
    if (still() && !glass) return widget.child;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) {
        if (active != null) return;
        active = e.pointer;
        follow(e, true);
        quietTouch = still();
        if (quietTouch) {
          touch.value = 1;
        } else {
          touch.animateTo(
            1,
            duration: const Duration(milliseconds: 136),
            curve: Curves.easeOutCubic,
          );
        }
      },
      onPointerMove: (e) {
        if (active == e.pointer && glass && !still()) follow(e, false);
      },
      onPointerUp: (e) => release(e.pointer),
      onPointerCancel: (e) => release(e.pointer),
      child: AnimatedBuilder(
        animation: touch,
        child: widget.child,
        builder: (_, icon) {
          final wave = touch.value.clamp(-.12, 1.0);
          final t = unit(wave);
          final squash = math.sin(t * math.pi);
          final quiet = still();
          final scale = quiet
              ? 1.0
              : glass
              ? 1 + .087 * wave - .068 * squash
              : 1 - .068 * wave;
          final follow = quiet || !glass
              ? Offset.zero
              : hotspot * (1.55 * t) - Offset(0, 1.65 * t);
          final face = glass
              ? _GlassButtonFace(t, hotspot, add: widget.add)
              : icon!;
          final surface = Transform.scale(
            transformHitTests: false,
            scale: scale,
            child: Transform.translate(
              offset: follow,
              transformHitTests: false,
              child: face,
            ),
          );
          if (!glass) return surface;
          return Stack(
            alignment: Alignment.center,
            children: [
              RepaintBoundary(child: surface),
              icon!,
            ],
          );
        },
      ),
    );
  }
}

class _GlassButtonFace extends StatelessWidget {
  const _GlassButtonFace(this.t, this.spot, {required this.add});
  final double t;
  final Offset spot;
  final bool add;
  @override
  Widget build(BuildContext context) {
    final high = MediaQuery.highContrastOf(context);
    final dark = context.dark;
    final size = add ? 48.0 : 46.0;
    final hue = add
        ? const Color(0xff1354bb)
        : dark
        ? Colors.black
        : Colors.white;
    final colors = add
        ? (dark
              ? const [Color(0xf65aafff), Color(0xe42b74c8), Color(0xd91e579d)]
              : const [Color(0xed4c9efa), Color(0xdf1971d8), Color(0xdc1046a7)])
        : dark
        ? const [Color(0x35ffffff), Color(0x10ffffff), Color(0x28daf3ff)]
        : const [Color(0xc0ffffff), Color(0x59ffffff), Color(0x8fe4f1ff)];
    final glow = (dark || add ? Colors.white : const Color(0xff76b4ff))
        .withValues(alpha: t * (dark || add ? .28 : .39));
    return CustomPaint(
      painter: high
          ? null
          : const _PaperShadows(
              23,
              hollow: true,
              BoxShadow(
                color: Color(0x260e243e),
                offset: Offset(0, 5),
                blurRadius: 9,
              ),
              BoxShadow(
                color: Color(0x100e1724),
                offset: Offset(0, 1),
                blurRadius: 2,
              ),
            ),
      foregroundPainter: high
          ? null
          : _GlassRim(
              dark || add,
              lift: t,
              direction: spot.dx * t,
              radius: size * .5,
            ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: high ? hue : null,
          border: high
              ? Border.all(
                  width: 1.5,
                  color: dark || add ? Colors.white : Colors.black,
                )
              : null,
          gradient: high
              ? null
              : LinearGradient(
                  begin: Alignment(-.42 + t * spot.dx, -1),
                  end: Alignment(.42, 1),
                  colors: colors,
                ),
        ),
        child: SizedBox.square(
          dimension: size,
          child: t == 0 || high
              ? null
              : DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      center: Alignment(spot.dx * .76, spot.dy * .76),
                      radius: .82,
                      colors: [glow, Colors.transparent],
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

class _AddButton extends StatelessWidget {
  const _AddButton({
    required this.size,
    required this.centered,
    required this.glass,
    required this.reduced,
    required this.fill,
  });
  final double size;
  final bool centered, glass, reduced;
  final Color fill;

  @override
  Widget build(BuildContext context) {
    final icon = Icon(
      Icons.add_rounded,
      size: 29,
      color: centered ? Colors.white : fill,
    );
    final dark = context.dark;
    return SizedBox.square(
      dimension: size,
      child: _ButtonMotion(
        glass: glass,
        add: true,
        reduce: reduced,
        child: glass
            ? Center(child: icon)
            : DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: centered
                        ? (dark
                              ? const [Color(0xff4098ee), Color(0xff2670c9)]
                              : const [Color(0xff2378d9), Color(0xff1453bc)])
                        : dark
                        ? const [Color(0xfffffefa), Color(0xffe6e1d8)]
                        : const [Color(0xff403f45), Color(0xff19191f)],
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x29000000),
                      offset: Offset(0, 3),
                      blurRadius: 6,
                    ),
                  ],
                ),
                child: icon,
              ),
      ),
    );
  }
}
