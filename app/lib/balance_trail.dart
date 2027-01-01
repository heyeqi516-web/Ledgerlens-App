part of 'main.dart';

/// The ticket's right stub is a status, not a proportional chart. Keep
/// even a one-cent overrun visible. Only the left field fills with spending.
class _BudgetPaper extends CustomPainter {
  const _BudgetPaper(
    this.dark,
    this.alert, {
    this.progress,
    this.coupon = false,
  });
  final bool coupon;
  // Both ticket faces and the perforation share this split, even when the
  // amount is concealed. The width cannot reveal an overrun.
  static const paidPart = 65;
  final bool dark, alert;
  final double? progress;
  @override
  void paint(Canvas c, Size size) {
    final r = Offset.zero & size;
    final round = RRect.fromRectAndRadius(r, Radius.circular(coupon ? 17 : 21));
    final shape = Path()
      ..fillType = PathFillType.evenOdd
      ..addRRect(round)
      ..addOval(Rect.fromCircle(center: r.centerLeft, radius: 8))
      ..addOval(Rect.fromCircle(center: r.centerRight, radius: 8));
    final seam = r.width * paidPart / 100;
    if (coupon) {
      shape
        ..addOval(Rect.fromCircle(center: Offset(seam, 0), radius: 4))
        ..addOval(Rect.fromCircle(center: Offset(seam, r.bottom), radius: 4));
    }
    c.save();
    c.clipRRect(round);
    c.clipPath(shape);
    final base = dark ? const Color(0xff282934) : const Color(0xffedeefb);
    final edge = alert
        ? (dark ? const Color(0xff412e29) : const Color(0xffffecdf))
        : (dark ? const Color(0xff343757) : const Color(0xffdce4ff));
    if (!coupon) {
      c.drawRect(
        r,
        Paint()
          ..shader = ui.Gradient.linear(r.topLeft, r.bottomRight, [
            base,
            mix(base, edge, .42),
          ]),
      );
    } else {
      final fill = unit(progress ?? 0);
      final right = alert
          ? (dark ? const Color(0xff913434) : const Color(0xffc43933))
          : (dark ? const Color(0xff292a34) : const Color(0xffeff0f6));
      c.drawRect(r, Paint()..color = right);
      c.drawRect(Rect.fromLTRB(0, 0, seam, r.height), Paint()..color = base);
      if (fill > 0) {
        c.drawRect(
          Rect.fromLTWH(0, 0, seam * fill, r.height),
          Paint()
            ..shader = ui.Gradient.linear(
              r.topLeft,
              Offset(seam, r.height),
              dark
                  ? const [Color(0xff34385d), Color(0xff3d4070)]
                  : const [Color(0xffe4e7fe), Color(0xffd6dafb)],
            ),
        );
      }
      final dash = Paint()
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round
        ..color = (dark ? Colors.white : const Color(0xff414460)).withValues(
          alpha: .32,
        );
      for (double y = 8; y < r.height - 8; y += 6) {
        c.drawLine(Offset(seam, y), Offset(seam, y + 2), dash);
      }
      final stripe = Paint()
        ..strokeWidth = 1.2
        ..color = (alert || dark ? Colors.white : const Color(0xff414460))
            .withValues(alpha: alert ? .095 : .053);
      c.clipRect(Rect.fromLTRB(seam + 1, 0, r.width, r.height));
      for (double x = seam - r.height; x < r.width; x += 7.2) {
        c.drawLine(Offset(x, r.bottom), Offset(x + r.height, 0), stripe);
      }
    }
    c.restore();
  }

  @override
  bool shouldRepaint(_BudgetPaper old) =>
      old.coupon != coupon ||
      old.progress != progress ||
      old.dark != dark ||
      old.alert != alert;
}

typedef _BalancePoint = ({int day, int balance});

/// One scale for money left, whether it is a budget or a bank balance.
/// Step changes preserve the ordering of bills that post on the same day.
class _BalanceTrail extends StatelessWidget {
  const _BalanceTrail(
    this.points,
    this.range,
    this.alert, {
    required this.reduce,
    required this.label,
    this.highlight,
    super.key,
  });
  factory _BalanceTrail.forecast(
    Forecast f,
    int until,
    Color alert, {
    required String label,
    required bool reduce,
    bool covered = false,
    Key? key,
  }) {
    final range = DaySpan(
      f.steps.isEmpty ? 0 : math.min(0, f.steps.first.entry.day),
      until,
    );
    int safe(int n) => covered ? math.min(n, 0) : n;
    return _BalanceTrail(
      [
        (day: range.start - 1, balance: safe(f.initial)),
        for (final s in f.steps) (day: s.entry.day, balance: safe(s.balance)),
        (day: range.end, balance: safe(f.finalBalance)),
      ],
      range,
      alert,
      label: label,
      reduce: reduce,
      key: key,
    );
  }
  final List<_BalancePoint> points;
  final DaySpan range;
  final Color alert;
  final bool reduce;
  final String label;
  final int? highlight;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: label,
    child: RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        duration: Duration(milliseconds: reduce ? 0 : 380),
        tween: Tween(begin: 0, end: 1),
        curve: Curves.easeOutCubic,
        builder: (ctx, t, _) => CustomPaint(
          size: const Size(double.infinity, 68),
          painter: _BalanceInk(
            points,
            range,
            ctx.link,
            alert,
            ctx.secondary,
            t,
            highlight,
          ),
        ),
      ),
    ),
  );
}

class _BalanceInk extends CustomPainter {
  const _BalanceInk(
    this.points,
    this.range,
    this.good,
    this.alert,
    this.neutral,
    this.reveal,
    this.highlight,
  );
  final List<_BalancePoint> points;
  final DaySpan range;
  final Color good, alert, neutral;
  final double reveal;
  final int? highlight;
  @override
  void paint(Canvas c, Size size) {
    if (points.isEmpty || size.width < 16) return;
    int high = 0, low = 0;
    for (final p in points) {
      high = math.max(high, p.balance);
      low = math.min(low, p.balance);
    }
    final w = size.width - 10;
    final h = size.height - 14;
    double y(int n) => 7 + h * (high - n) / math.max(high - low, 1);
    double x(int day) => 5 + w * unit((day - range.start + 1) / range.length);
    final zero = y(0);
    final line = Paint()
      ..color = neutral.withValues(alpha: .54)
      ..strokeWidth = 1
      ..strokeCap = StrokeCap.round;
    for (double x = 4; x < size.width - 5; x += 6) {
      c.drawLine(Offset(x, zero), Offset(x + 2, zero), line);
    }
    final path = Path()..moveTo(5, y(points.first.balance));
    Offset? breach, selected;
    var last = Offset(5, y(points.first.balance));
    if (points.first.balance < 0) breach = last;
    for (final p in points.skip(1)) {
      final previous = last;
      last = Offset(x(p.day), y(p.balance));
      path
        ..lineTo(last.dx, previous.dy)
        ..lineTo(last.dx, last.dy);
      if (p.balance < 0) breach ??= last;
      if (p.day == highlight) selected = last;
    }
    final fill = Path.from(path)
      ..lineTo(last.dx, zero)
      ..lineTo(5, zero)
      ..close();
    c.save();
    c.clipRect(Rect.fromLTRB(0, 0, size.width * reveal, size.height));
    for (final below in [false, true]) {
      if (below && low >= 0 || !below && high <= 0 && low < 0) continue;
      final tone = below ? alert : good;
      c.save();
      c.clipRect(
        Rect.fromLTRB(
          0,
          below ? zero : 0,
          size.width,
          below ? size.height : zero + (low == 0 ? 2 : 0),
        ),
      );
      c.drawPath(
        fill,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, zero),
            Offset(0, below ? size.height : 0),
            [tone.withValues(alpha: .045), tone.withValues(alpha: .25)],
          ),
      );
      c.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.3
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = tone,
      );
      c.restore();
    }
    final mark = breach ?? selected ?? last;
    final ink = breach == null ? good : alert;
    c.drawCircle(mark, 5.4, Paint()..color = ink.withValues(alpha: .23));
    c.drawCircle(mark, 3.1, Paint()..color = ink);
    c.restore();
  }

  @override
  bool shouldRepaint(_BalanceInk old) =>
      old.points != points ||
      old.range != range ||
      old.good != good ||
      old.alert != alert ||
      old.neutral != neutral ||
      old.reveal != reveal ||
      old.highlight != highlight;
}
