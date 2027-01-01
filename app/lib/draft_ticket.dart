part of 'main.dart';

/// The loose slip alone owns the drag. The neighbouring stack of posted
/// receipts and its date ruler must stay put while the slip is being thrown.
class _DraftTicket extends StatefulWidget {
  const _DraftTicket(
    this.owner,
    this.draft, {
    required this.compact,
    required super.key,
  });
  final _OverviewState owner;
  final Json draft;
  final bool compact;
  @override
  State<_DraftTicket> createState() => _DraftTicketState();
}

class _DraftTicketState extends State<_DraftTicket>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final travel = AnimationController(vsync: this, value: 1);
  Offset delta = Offset.zero;
  Duration? downAt;
  double shortFlick = 0;
  bool flying = false, dragging = false;
  _OverviewState get host => widget.owner;
  bool get reduce => host.reduce;
  bool get current =>
      host.mounted && host.tab == 0 && identical(host.book.draft, widget.draft);
  double get threshold => widget.compact ? 46 : 54;
  double get fraction => unit(delta.distance / threshold);
  bool get ready => fraction >= 1;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    travel.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && (dragging || flying)) reset();
  }

  void reset() {
    travel.stop();
    setState(() {
      delta = Offset.zero;
      dragging = flying = false;
    });
  }

  void move(DragUpdateDetails details) {
    if (!dragging) return;
    if (!current || host.activePointers.length > 1) {
      reset();
      return;
    }
    final wasReady = ready;
    setState(() => delta += details.delta);
    if (!wasReady && ready) host.tick();
  }

  void release(DragEndDetails? details) {
    if (!dragging) return;
    final v = details?.velocity.pixelsPerSecond ?? Offset.zero;
    // Use only outward velocity. A quick reversal is an explicit cancellation.
    final outward =
        (v.dx * delta.dx + v.dy * delta.dy) / math.max(1, delta.distance);
    final send =
        details != null &&
        !host.interrupted &&
        current &&
        host.activePointers.length <= 1 &&
        ((ready && outward > -500) ||
            (delta.distance >= 28 &&
                (outward > 840 || (v == Offset.zero && shortFlick > 1000))));
    setState(() {
      dragging = false;
      flying = send;
    });
    travel.duration = Duration(
      milliseconds: reduce
          ? 0
          : send
          ? 148
          : 236,
    );
    travel.forward(from: 0).then((_) {
      if (!mounted) return;
      if (send && current) {
        host.discardDraft(widget.draft, swipe: true);
      } else {
        reset();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final compact = widget.compact;
    final ink = context.dark
        ? const Color(0xffd7dfff)
        : const Color(0xff374998);
    final paper = context.dark
        ? const Color(0xff363950)
        : const Color(0xffedf0ff);
    final slip = RepaintBoundary(
      child: ExcludeSemantics(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: reduce ? 1.0 : 0.0, end: 1.0),
          duration: Duration(milliseconds: reduce ? 0 : 245),
          curve: Curves.easeOutCubic,
          builder: (_, t, child) => Transform.translate(
            offset: Offset((1 - t) * 12, 0),
            child: Transform.rotate(
              angle: compact ? 0 : .09 + (1 - t) * .13,
              child: child,
            ),
          ),
          child: CustomPaint(
            painter: _DraftPaper(paper, ink, compact),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.edit_outlined,
                    size: compact ? 18 : 21,
                    color: ink,
                  ),
                  const SizedBox(height: 2),
                  SizedBox(
                    width: compact ? 38 : 45,
                    height: compact ? 14 : 18,
                    child: fitText(
                      context.english ? 'Draft' : '草稿',
                      type(compact ? 11 : 13, color: ink, weight: strong),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return Listener(
      // Flutter may deliver a drag end for a cancelled pointer. A system
      // takeover, second touch or app switch must never discard the draft.
      onPointerCancel: (_) {
        if (dragging || flying) reset();
      },
      onPointerDown: (e) {
        if (dragging) reset();
        downAt = e.timeStamp;
        shortFlick = 0;
      },
      onPointerUp: (e) {
        // The two-axis recognizer can omit velocity on a short, fast throw
        // near the screen edge. Only use a complete, short pointer sequence.
        final start = downAt;
        if (start == null || !dragging) return;
        final us = (e.timeStamp - start).inMicroseconds;
        if (us >= 12000 && us <= 90000) shortFlick = delta.distance * 1e6 / us;
      },
      child: Semantics(
        label: context.uiLabel('继续填写草稿'),
        button: true,
        hint: context.english ? 'Hold to discard' : '长按删除',
        child: GestureDetector(
          key: const Key('draft-ticket'),
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.down,
          onTap: () {
            if (flying || !current) return;
            host.dismissMessage();
            host.edit(resume: true);
          },
          onLongPress: () {
            if (!flying && current) host.discardDraft(widget.draft);
          },
          onPanStart: (_) {
            if (flying || !current || host.activePointers.length > 1) return;
            reset();
            host.dismissMessage();
            dragging = true;
          },
          onPanUpdate: move,
          onPanEnd: release,
          onPanCancel: () => release(null),
          child: AnimatedBuilder(
            animation: travel,
            child: slip,
            builder: (ctx, child) {
              if (delta == Offset.zero) return child!;
              final t = dragging ? 0.0 : travel.value;
              final p = flying
                  ? Curves.easeInCubic.transform(t)
                  : Curves.easeOutCubic.transform(t);
              final alpha = 1.0 - p;
              final distance = flying
                  ? delta * (1 + 110 * p / math.max(1, delta.distance))
                  : delta * alpha;
              final engaged = ready || flying;
              return Stack(
                clipBehavior: Clip.none,
                fit: StackFit.expand,
                alignment: Alignment.center,
                children: [
                  Center(
                    child: Opacity(
                      opacity: unit(alpha * (.22 + .78 * fraction)),
                      child: AnimatedContainer(
                        key: const Key('draft-bin'),
                        duration: Duration(milliseconds: reduce ? 0 : 110),
                        width: engaged ? 42 : 34,
                        height: engaged ? 42 : 34,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: engaged
                              ? const Color(0xffd43836)
                              : context.surface,
                        ),
                        child: Icon(
                          Icons.delete_outline_rounded,
                          size: 22,
                          color: engaged
                              ? Colors.white
                              : const Color(0xffd43836),
                        ),
                      ),
                    ),
                  ),
                  Transform.translate(
                    offset: distance,
                    child: Transform.rotate(
                      angle: reduce ? 0 : (distance.dx / 400).clamp(-.37, .37),
                      child: Opacity(
                        opacity: flying ? alpha : 1.0,
                        child: child,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

// A loose receipt remains recognisable when collapsed into the header.
// Its printed side never exposes an amount or a private merchant name.
class _DraftPaper extends CustomPainter {
  const _DraftPaper(this.paper, this.ink, this.compact);
  final Color paper, ink;
  final bool compact;
  @override
  void paint(Canvas c, Size s) {
    final r = (Offset.zero & s).deflate(compact ? 3 : 1);
    final path = Path()
      ..moveTo(r.left, r.bottom - 3)
      ..lineTo(r.left, r.top + 8)
      ..quadraticBezierTo(r.left, r.top, r.left + 8, r.top)
      ..lineTo(r.right - 8, r.top)
      ..quadraticBezierTo(r.right, r.top, r.right, r.top + 8)
      ..lineTo(r.right, r.bottom - 3);
    for (int i = 1; i <= 14; i++) {
      path.lineTo(r.right - r.width * i / 14, r.bottom - (i.isEven ? 3 : 0));
    }
    path.close();
    c.drawShadow(path, Colors.black.withValues(alpha: .24), 3, false);
    c.drawPath(path, Paint()..color = paper);
    c.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .75
        ..color = ink.withValues(alpha: .23),
    );
    if (!compact) {
      final dash = Paint()
        ..strokeWidth = 1
        ..color = ink.withValues(alpha: .38);
      for (double x = r.left + 6; x < r.right - 6; x += 5) {
        c.drawLine(
          Offset(x, r.bottom - 12),
          Offset(x + 2, r.bottom - 12),
          dash,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_DraftPaper old) =>
      paper != old.paper || ink != old.ink || compact != old.compact;
}
