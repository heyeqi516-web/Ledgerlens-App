part of 'main.dart';

double _voucherHeight(BuildContext context) =>
    80 +
    math.max(0.0, MediaQuery.textScalerOf(context).scale(16) / 16 - 1) * 36;

/// Reserve the final paper extent as a page or a long ledger opens. The
/// placeholder carries no action, text or price from the previous month.
/// Keying by day makes an immediate reversal cancel the old reveal.
class _IncomingSlip extends StatefulWidget {
  const _IncomingSlip({
    required super.key,
    required this.frames,
    this.extra = 0,
    required this.child,
  });
  final int frames;
  final double extra;
  final Widget child;
  @override
  State<_IncomingSlip> createState() => _IncomingSlipState();
}

class _IncomingSlipState extends State<_IncomingSlip> {
  late int steps;
  @override
  void initState() {
    super.initState();
    steps = widget.frames;
    if (steps > 0) WidgetsBinding.instance.scheduleFrameCallback(advance);
  }

  void advance(Duration time) {
    if (!mounted) return;
    if (--steps > 0) {
      WidgetsBinding.instance.scheduleFrameCallback(advance);
      return;
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (steps == 0) return widget.child;
    return SizedBox(height: _voucherHeight(context) + 16 + widget.extra);
  }
}

// A paid cycle does not detach the next projected occurrence.
String _slipStatus(Entry e) {
  if (e.planned) {
    if (e.paused) return '暂停';
    if (e.day < 0) return '逾期';
    return switch (e.intent) {
      Flow.income => '待收',
      Flow.transfer => '待转',
      _ => '待扣',
    };
  }
  if (e.correction) return '已调';
  if (e.transfer) return '已转';
  if (e.income) return '已收';
  return e.occurrence.isNotEmpty ? '已扣' : '已付';
}

class _Voucher extends StatefulWidget {
  const _Voucher({
    required this.item,
    required this.hide,
    required this.owner,
    required this.reduce,
    required this.open,
    required this.tick,
    this.page = 1,
    this.heading,
    this.trailing,
    this.accent,
    this.semanticLabel,
    this.spokenDate,
    this.subtitle,
    super.key,
  });
  final Entry item;
  final int page;
  final Widget? heading, trailing;
  final Color? accent;
  final String? semanticLabel, spokenDate, subtitle;
  final LedgerBook owner;
  final bool hide, reduce;
  final VoidCallback tick;
  final Future<void> Function() open;
  @override
  State<_Voucher> createState() => _VoucherState();
}

class _VoucherState extends State<_Voucher>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final pull = AnimationController.unbounded(vsync: this, value: 0);
  bool ready = false, busy = false, interrupted = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      interrupted = true;
      ready = false;
      pull.value = 0;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    pull.dispose();
    super.dispose();
  }

  void reset() {
    ready = false;
    if (!mounted) return;
    if (widget.reduce) {
      pull.value = 0;
      return;
    }
    pull.animateWith(
      SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 510, damping: 36),
        pull.value,
        0,
        -.9,
        snapToEnd: true,
      ),
    );
  }

  Future<void> show({bool tearing = false, bool fromSemantics = false}) async {
    if (busy) return;
    busy = true;
    try {
      if (tearing && !widget.reduce) {
        await pull
            .animateTo(
              1.04,
              duration: const Duration(milliseconds: 145),
              curve: Curves.easeOutCubic,
            )
            .orCancel;
      }
      if (!mounted) return;
      // A semantic tap has no pointer down to clear a previous cancellation.
      if (fromSemantics || !interrupted) await widget.open();
    } on TickerCanceled {
      return;
    } finally {
      busy = false;
      reset();
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => interrupted = false,
    // A drag recognizer can deliver End after the platform cancels a pointer.
    onPointerCancel: (_) => interrupted = true,
    child: body(context),
  );
  Widget body(BuildContext context) {
    final item = widget.item;
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final height = _voucherHeight(context);
    return LayoutBuilder(
      builder: (context, c) {
        final width = c.maxWidth, stub = width * .342;
        final classic = context.classic;
        final split = classic && !item.planned && widget.trailing == null;
        final attached = classic && item.planned && widget.trailing == null;
        final value = classic && widget.trailing == null
            ? _ticketValue(widget)
            : null;
        final tone =
            widget.accent ??
            (classic ? _entryStyle(widget.owner, item).$1 : item.kind.tone);
        final tint = mix(context.surface, tone, context.dark ? 0.21 : .102);
        return Padding(
          padding: EdgeInsets.symmetric(vertical: classic ? 8 : 7),
          child: Semantics(
            button: true,
            label:
                widget.semanticLabel ??
                [
                  item.title,
                  if (split || attached) _slipStatus(item),
                  widget.spokenDate ?? item.time,
                  if (item.occurrence.isNotEmpty && !item.planned)
                    '周期账单'
                  else
                    widget.owner.labelOf(item),
                  if (widget.hide)
                    '金额已隐藏'
                  else if (value != null) ...[
                    value.price,
                    if (value.foreign != null) value.foreign!,
                  ] else
                    item.amount(false),
                ].join('，'),
            onTap: () => show(fromSemantics: true),
            excludeSemantics: true,
            child: SizedBox(
              height: height,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: AnimatedBuilder(
                      animation: pull,
                      builder: (context, child) => CustomPaint(
                        painter: _CoupledPaper(
                          pull.value,
                          context.surface,
                          tint,
                          context.dark,
                          widget.reduce,
                          split: split,
                          attached: attached,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    right: stub + (split ? 3 : 0),
                    child: GestureDetector(
                      onTap: show,
                      behavior: HitTestBehavior.opaque,
                      child: classic
                          ? widget.heading ??
                                _LedgerLine(widget, width - stub < 193)
                          : Row(
                              children: [
                                SizedBox(width: width < 300 ? 9 : 14),
                                _EntryIcon(
                                  widget.owner,
                                  item,
                                  medallion: true,
                                  size: width < 300 ? 39 : 46,
                                ),
                                SizedBox(width: width < 300 ? 9 : 13),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        item.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: type(16, weight: semibold),
                                      ),
                                      const SizedBox(height: 7),
                                      SizedBox(
                                        height: 18 * textScale,
                                        child: fitText(
                                          '${item.time}   ·   ${widget.owner.nameOf(item.account)}',
                                          type(12.5, color: context.secondary),
                                          alignment: Alignment.centerLeft,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                              ],
                            ),
                    ),
                  ),
                  Positioned(
                    right: 0,
                    top: 0,
                    bottom: 0,
                    width: stub,
                    child: GestureDetector(
                      key: ValueKey(
                        'tear-${item.day}-${item.time}-${item.title}',
                      ),
                      behavior: HitTestBehavior.opaque,
                      onTap: show,
                      dragStartBehavior: DragStartBehavior.down,
                      onHorizontalDragStart: (_) {
                        if (!busy) pull.stop();
                      },
                      onHorizontalDragUpdate: (d) {
                        if (busy) return;
                        pull.value = (pull.value + d.delta.dx / stub).clamp(
                          0.0,
                          .92,
                        );
                        if (!ready && pull.value >= 1 / 3) {
                          ready = true;
                          widget.tick();
                        }
                        if (pull.value < .29) ready = false;
                      },
                      onHorizontalDragCancel: () {
                        if (!busy) reset();
                      },
                      onHorizontalDragEnd: (_) {
                        if (busy) return;
                        if (!interrupted && pull.value >= 1 / 3) {
                          show(tearing: true);
                        } else {
                          reset();
                        }
                      },
                      child: AnimatedBuilder(
                        animation: pull,
                        builder: (context, child) {
                          final p = widget.reduce
                              ? pull.value * .18
                              : unit(pull.value);
                          return Transform.translate(
                            offset: Offset(
                              _CoupledPaper.lift(p, .5, stub) + (split ? 3 : 0),
                              height *
                                  ((split
                                          ? .027
                                          : attached
                                          ? 0
                                          : .018) +
                                      .08 * p),
                            ),
                            child: Transform.rotate(
                              angle:
                                  (split
                                      ? _CoupledPaper.tilt
                                      : attached
                                      ? 0
                                      : .022) -
                                  p * .205,
                              child: child,
                            ),
                          );
                        },
                        child: classic
                            ? widget.trailing ?? _TicketPrice(widget, value!)
                            : Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    SizedBox(
                                      height: 24 * textScale,
                                      child: fitText(
                                        item.amount(widget.hide),
                                        type(
                                          19,
                                          weight: strong,
                                          spacing: -.52,
                                          color: item.income
                                              ? context.positive
                                              : context.text,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    SizedBox(
                                      height: 17 * textScale,
                                      child: fitText(
                                        widget.owner.labelOf(item),
                                        type(12.5, color: context.secondary),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CoupledPaper extends CustomPainter {
  _CoupledPaper(
    this.progress,
    this.paperColor,
    this.tint,
    this.dark,
    this.reduce, {
    this.split = false,
    this.attached = false,
  }) : tile = _stock;
  final bool split, attached;
  static const tilt = .047;
  final double progress;
  final bool dark, reduce;
  final Color paperColor, tint;
  final ui.Image? tile;

  // Every voucher in a column has the same two silhouettes. Reusing their
  // neutral contact shadows keeps four path blurs per receipt out of scroll
  // and tab animation frames. Labels, tinted ink and the fibre stay live.
  static final _shadows = <(Size, bool, bool, bool, bool), (ui.Image, Rect)>{};
  static void clear() {
    for (final mask in _shadows.values) {
      mask.$1.dispose();
    }
    _shadows.clear();
  }

  void _shadow(Canvas c, Size size, Path shape, bool loose, double p) {
    void draw(Canvas canvas) {
      shade(
        canvas,
        shape,
        loose ? 5 + 5 * p : 6,
        loose ? 3 + 6 * p : 4,
        Colors.black.withValues(alpha: dark ? 0.2 : .082),
      );
      shade(canvas, shape, 1.1, 1.4, Colors.black.withValues(alpha: .075));
    }

    if ((loose || attached) && p > 0 || size.width > 840 || size.height > 260) {
      draw(c);
      return;
    }
    final key = (size, loose, dark, split, attached);
    final (image, bounds) = _shadows.putIfAbsent(key, () {
      final bounds = shape.getBounds().inflate(25);
      final picture = _materialTexture(bounds.size, 2, (dst) {
        dst.translate(-bounds.left, -bounds.top);
        draw(dst);
      });
      return (picture, bounds);
    });
    if (_shadows.length > 12) {
      _shadows.remove(_shadows.keys.first)?.$1.dispose();
    }
    c.drawImageRect(
      image,
      Offset.zero & (bounds.size * 2),
      bounds,
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  // A moving tear front unlocks each tooth in turn. The top stays fixed
  // until the front reaches it. At full release the stub translates as one.
  static double lift(double p, double y, double width) {
    final free = unit((p - .32) / .48);
    final open = unit((y + 2.32 * p - 1) / .72);
    return width * p * (.9 * free + (1 - free) * (.34 + .69 * y) * open);
  }

  @override
  void paint(Canvas c, Size size) {
    final w = size.width,
        h = size.height,
        stub = w * .342,
        join = w - stub - (split ? 3 : 0);
    final p = unit(progress) * (reduce ? 0.18 : 1.0);
    final dy = h * ((attached || split ? 0 : .018) + .08 * p);
    final n = math.max(6, ((h - 13) / 6.2).round());
    final r = math.min(20.0, h * .245);
    final left = Path()
      ..moveTo(r, 0)
      ..lineTo(join - 7, 0)
      ..quadraticBezierTo(join - 6, 6, join, 6);
    for (int i = 1; i <= n * 2; i++) {
      left.lineTo(join - (i.isOdd ? 3.65 : 0), 6 + (h - 12) * i / (n * 2));
    }
    left
      ..quadraticBezierTo(join - 6, h - 6, join - 7, h)
      ..lineTo(r, h)
      ..arcToPoint(Offset(0, h - r), radius: Radius.circular(r))
      ..lineTo(0, r)
      ..arcToPoint(Offset(r, 0), radius: Radius.circular(r))
      ..close();
    void stock(Path shape, Color base, bool loose) {
      _shadow(c, size, shape, loose, p);
      c.drawPath(
        shape,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              mix(base, Colors.white, dark ? 0.025 : .37),
              base,
              mix(base, Colors.black, .014),
            ],
          ).createShader(shape.getBounds()),
      );
      c.drawPath(
        shape,
        Paint()
          ..color = Colors.white.withValues(alpha: dark ? 0.1 : .69)
          ..style = PaintingStyle.stroke
          ..strokeWidth = .65,
      );
      fibre(c, shape, strength: .028);
    }

    if (attached && p == 0) {
      // A single sheet with two notches and one shadow before the tear.
      final sheet = Path()
        ..moveTo(r, 0)
        ..lineTo(join - 6, 0)
        ..arcToPoint(
          Offset(join + 6, 0),
          radius: const Radius.circular(6),
          clockwise: false,
        )
        ..lineTo(w - r, 0)
        ..arcToPoint(Offset(w, r), radius: Radius.circular(r))
        ..lineTo(w, h - r)
        ..arcToPoint(Offset(w - r, h), radius: Radius.circular(r))
        ..lineTo(join + 6, h)
        ..arcToPoint(
          Offset(join - 6, h),
          radius: const Radius.circular(6),
          clockwise: false,
        )
        ..lineTo(r, h)
        ..arcToPoint(Offset(0, h - r), radius: Radius.circular(r))
        ..lineTo(0, r)
        ..arcToPoint(Offset(r, 0), radius: Radius.circular(r))
        ..close();
      stock(sheet, paperColor, false);
      c.save();
      c.clipPath(sheet);
      c.drawRect(Rect.fromLTRB(join, 0, w, h), Paint()..color = tint);
      fibre(c, sheet, strength: .014);
      final ink = Paint()
        ..color = (dark ? Colors.white : Colors.black).withValues(alpha: .28)
        ..strokeWidth = 1.15
        ..strokeCap = StrokeCap.round;
      for (double y = 10; y < h - 10; y += 6.0) {
        c.drawLine(Offset(join, y), Offset(join, y + 2.3), ink);
      }
      c.restore();
      return;
    }
    stock(left, paperColor, false);
    if (split) {
      c.save();
      c.translate(w - stub / 2 + 3, h * .527);
      c.rotate(tilt);
      c.translate(-w + stub / 2, -h / 2);
    }
    double edge(double y) => join + (split ? 6 : .95) + lift(p, y, stub);
    final out = w + lift(p, .5, stub);
    final top = dy + (split ? 0 : 1.2) - 9 * p;
    final right = Path()
      ..moveTo(edge(0) + 6.4, dy * .15)
      ..lineTo(out - r, top)
      ..quadraticBezierTo(out, top, out, top + r)
      ..lineTo(out + p * 9, h + top - r)
      ..quadraticBezierTo(out + p * 9, h + top, out - r + p * 9, h + top)
      ..lineTo(edge(1) + 7, h + p * dy)
      ..quadraticBezierTo(edge(1) + 6, h - 6 + p * dy, edge(1), h - 6 + p * dy);
    for (int i = n * 2 - 1; i >= 0; i--) {
      final f = i / (2 * n);
      right.lineTo(
        edge(f) - (i.isOdd ? 3.65 : 0),
        6 + (h - 12) * f + p * dy * f,
      );
    }
    right
      ..quadraticBezierTo(edge(0) + 6, 6, edge(0) + 6.4, dy * .15)
      ..close();
    stock(right, tint, true);
    if (p > .005) {
      c.save();
      c.clipPath(right);
      final fold = Rect.fromLTRB(edge(0) - 4, 0, edge(1) + 16, h + dy);
      c.drawRect(
        fold,
        Paint()
          ..shader = LinearGradient(
            colors: [
              Colors.black.withValues(alpha: .18 * ease(p * 3)),
              Colors.white.withValues(alpha: .6 * ease(p * 3)),
              Colors.transparent,
            ],
            stops: const [0, .35, 1],
          ).createShader(fold),
      );
      c.restore();
    }
    if (split) c.restore();
  }

  @override
  bool shouldRepaint(_CoupledPaper old) =>
      old.split != split ||
      old.attached != attached ||
      old.progress != progress ||
      old.tint != tint ||
      old.paperColor != paperColor ||
      old.tile != tile ||
      old.reduce != reduce ||
      old.dark != dark;
}

// A posted occurrence keeps the link to its bill. Its stamp sits on the
// paper, leaving the entire price stub free for the tear recognizer.
class _LedgerLine extends StatelessWidget {
  const _LedgerLine(this.ticket, this.tight);
  final bool tight;
  final _Voucher ticket;
  @override
  Widget build(BuildContext context) {
    final e = ticket.item, owner = ticket.owner, page = ticket.page;
    final account = owner.card(e.account), date = dateAt(e.day);
    final stamped = !e.planned && e.occurrence.isNotEmpty;
    final day = e.day == 0
        ? '今天'
        : e.day == -1
        ? '昨天'
        : shortDate(date);
    final memo = e.note.trim();
    final title = e.title.trim().isEmpty ? owner.labelOf(e) : e.title;
    final datedPlan = e.planned && page == 1;
    final direction = e.transfer ? title.split(' → ') : const <String>[];
    final showEndpoints =
        direction.length == 2 &&
        (tight ||
            title.length >= 9 ||
            MediaQuery.textScalerOf(context).scale(1) > 1.1);
    final secondary =
        ticket.subtitle ??
        (datedPlan
            ? '${shortDate(date)}  ${week(date)}'
            : e.planned
            ? (e.day > 4
                  ? '${date.month}/${date.day}'
                  : '${shortDate(date)}  ·  ${e.day == 0
                        ? '今天'
                        : e.day < 0
                        ? '逾期 ${-e.day} 天'
                        : '${e.day} 天后'}')
            : e.transfer
            ? '$day ${e.time}'
            : page == 3
            ? shortDate(date)
            : stamped
            ? e.time
            : '${page == 1 ? '' : '$day '}${e.time}${memo.isEmpty ? '' : '  ·  $memo'}');
    return Row(
      children: [
        SizedBox(width: tight ? 9 : 14),
        _EntryIcon(owner, e, size: tight ? 39 : 48, large: datedPlan),
        SizedBox(width: tight ? 8 : 12),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (showEndpoints)
                for (var i = 0; i < direction.length; i++)
                  Flexible(
                    child: fitText(
                      i == 0 ? direction[i] : '→ ${direction[i]}',
                      type(14.6, weight: semibold, height: 1.17),
                      alignment: Alignment.centerLeft,
                    ),
                  )
              else
                Text(
                  title,
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                  style: type(15.6, weight: semibold),
                ),
              SizedBox(height: showEndpoints ? 3 : 6),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: datedPlan
                        ? fitText(
                            secondary,
                            type(12.5, color: context.secondary),
                            alignment: Alignment.centerLeft,
                          )
                        : Text(
                            secondary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: type(12.1, color: context.secondary),
                          ),
                  ),
                  if (!e.transfer && account != null) ...[
                    const SizedBox(width: 6),
                    _AccountEmblem(account, 20),
                    if (e.planned && !datedPlan && e.day > 4)
                      Flexible(
                        child: Text(
                          account.name,
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                          style: type(11.5, color: context.secondary),
                        ),
                      ),
                  ],
                ],
              ),
            ],
          ),
        ),
        if (stamped) ...[
          const SizedBox(width: 3),
          _PostedSeal(
            e.intent == Flow.income
                ? '已收'
                : e.transfer
                ? '已转'
                : '已扣',
            side: tight ? 34 : 44,
          ),
        ],
        SizedBox(width: tight ? 6 : 10),
      ],
    );
  }
}

typedef _TicketValue = ({String price, String? foreign});

// Keep the spoken and printed prices together. A posted expense uses its
// booked fen, while a future expense can only use the current estimate.
_TicketValue _ticketValue(_Voucher ticket) {
  if (ticket.hide) return (price: '••••', foreign: null);
  final e = ticket.item, owner = ticket.owner;
  final foreign = e.unit != owner.base;
  final scheduled = e.planned ? owner.convert(e.raw, e.unit, owner.base) : null;
  final booked = e.planned || !foreign ? null : owner.postedValue(e);
  final unpriced = foreign && (e.planned ? scheduled == null : booked == null);
  final price = e.planned
      ? '${e.intent == Flow.income ? '+' : ''}${cash(scheduled ?? e.raw, scheduled == null ? e.unit : owner.base)}'
      : '${e.transfer ? '' : e.sign}${booked == null ? cash(e.raw.abs(), e.unit) : cash(booked.abs(), owner.base)}';
  return (
    price: price,
    foreign: unpriced
        ? '未折合'
        : foreign
        ? cash(e.raw.abs(), e.unit)
        : null,
  );
}

class _TicketPrice extends StatelessWidget {
  const _TicketPrice(this.ticket, this.value);
  final _Voucher ticket;
  final _TicketValue value;
  @override
  Widget build(BuildContext context) {
    final e = ticket.item, owner = ticket.owner;
    final repayment = e.transfer && owner.card(e.to)?.type.debtLike == true;
    final name = e.transfer ? (repayment ? '还款' : '转账') : owner.labelOf(e);
    final price = value.price;
    final showStatus = e.planned;
    final caption = showStatus ? _slipStatus(e) : value.foreign ?? name;
    final color = e.day < 0 ? const Color(0xffd96048) : context.secondary;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 11),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            height: 26,
            child: fitText(
              price,
              type(
                18.8,
                spacing: -.48,
                weight: strong,
                color: e.intent == Flow.income
                    ? context.positive
                    : context.text,
              ),
            ),
          ),
          if (caption.isNotEmpty) ...[
            const SizedBox(height: 3),
            SizedBox(
              height: 18,
              child: !showStatus
                  ? fitText(caption, type(12, color: context.secondary))
                  : FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(LucideIcons.clock, size: 13, color: color),
                          const SizedBox(width: 4),
                          Text(
                            caption,
                            style: type(12.5, weight: semibold, color: color),
                          ),
                          if (value.foreign != null) ...[
                            const SizedBox(width: 5),
                            Text(
                              value.foreign!,
                              style: type(12, color: context.secondary),
                            ),
                          ],
                        ],
                      ),
                    ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PostedSeal extends StatelessWidget {
  const _PostedSeal(this.caption, {this.side = 44});
  final String caption;
  final double side;
  @override
  Widget build(BuildContext context) {
    final ink = context.dark
        ? const Color(0xfffa7668)
        : const Color(0xffdf493d);
    return Transform.rotate(
      angle: -.295,
      child: Container(
        width: side,
        height: side,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(3.3),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: ink, width: 1.35),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: ink, width: .95),
                ),
              ),
            ),
            Positioned(
              top: 0,
              child: Text(
                '· · ·',
                style: type(8.5, weight: strong, color: ink),
              ),
            ),
            Positioned(
              bottom: 0,
              child: Text(
                '· · ·',
                style: type(8.5, weight: strong, color: ink),
              ),
            ),
            Center(
              child: fitText(
                caption,
                type(side * .29, color: ink, weight: strong),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
