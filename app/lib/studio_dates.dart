part of 'main.dart';

/// All offsets describe local calendar days. Month views and the two-page
/// report editor share hit testing, week boundaries, band caps and ink.
class _DatePlate {
  _DatePlate(
    this.width,
    this.weekStart,
    double fontScale, {
    this.compact = false,
  }) : scale = fontScale.clamp(1.0, 1.38);
  final double width, scale;
  final int weekStart;
  final bool compact;
  double get column => width / 7;
  double get step => compact
      ? 38 + (scale - 1) * 14
      : (column * 1.09).clamp(48.0, 58.0) + (scale - 1) * 18;
  double get header => compact ? 27 : 34;
  double monthHeight(DateTime first) =>
      header + _monthRows(first, weekStart) * step + 5;
  int firstDate(DateTime first) =>
      dayOffset(first) - (first.weekday - weekStart) % 7;
  Rect cell(DateTime first, int d) => cellAt(d - firstDate(first));
  Rect cellAt(int i) {
    return Rect.fromLTWH(
      i % 7 * column,
      header + (i ~/ 7) * step,
      column,
      step,
    );
  }

  int? dayAt(DateTime first, Offset p, {bool clamp = false}) {
    if (!clamp &&
        (p.dy < header ||
            p.dx < 0 ||
            p.dx >= width ||
            p.dy > monthHeight(first))) {
      return null;
    }
    final start = dayOffset(first),
        end = dayOffset(DateTime(first.year, first.month + 1, 0));
    final at =
        firstDate(first) +
        (p.dx / column).floor().clamp(0, 6) +
        ((p.dy - header) / step).floor() * 7;
    if (!clamp && (at < start || at > end)) return null;
    return at.clamp(start, end);
  }

  double get yearStep => (width * .286).clamp(94.0, 122.0) + (scale - 1) * 23;
  double get yearHeight => 4 * yearStep + 4;
  Rect miniMonth(int month) {
    final i = month - 1;
    return Rect.fromLTWH(
      i % 3 * width / 3,
      (i ~/ 3) * yearStep,
      width / 3,
      yearStep,
    );
  }

  Rect miniDays(int month) {
    final block = miniMonth(month);
    return Rect.fromLTRB(
      block.left + 11,
      block.top + 25,
      block.right - 11,
      block.bottom - 26,
    );
  }

  Rect dot(DateTime first, int d) {
    final box = miniDays(first.month);
    final i = d - firstDate(first);
    final w = box.width / 7, h = box.height / 6;
    return Rect.fromLTWH(box.left + i % 7 * w, box.top + (i ~/ 7) * h, w, h);
  }

  int monthAt(Offset p) =>
      1 +
      (p.dx * 3 / width).floor().clamp(0, 2) +
      3 * (p.dy / yearStep).floor().clamp(0, 3);
  int miniAt(int year, Offset p) {
    final month = monthAt(p), first = DateTime(year, month);
    final box = miniDays(month);
    final col = ((p.dx - box.left) * 7 / box.width).floor().clamp(0, 6);
    final row = ((p.dy - box.top) * 6 / box.height).floor().clamp(0, 5);
    return (firstDate(first) + row * 7 + col).clamp(
      dayOffset(first),
      dayOffset(DateTime(year, month + 1, 0)),
    );
  }

  double get detailHeight => 139 + 28 * (scale - 1);
  Rect get detail => Rect.fromLTWH(4, 5, width - 8, detailHeight - 13);
  double height(DateTime first, double level) {
    final mid = monthHeight(first);
    return level <= 1
        ? yearHeight + (mid - yearHeight) * level
        : mid + (detailHeight - mid) * (level - 1);
  }
}

/// Remains finite even after years of scrolling. A digit is typeset once
/// per size/weight, then moved with its date. No paragraph crosses ledgers.
class _DatePrint {
  final _glyphs = <(String, double, int, FontWeight, String?), TextPainter>{};
  int get cachedLabels => _glyphs.length;
  void clear() {
    for (final entry in _glyphs.values) {
      entry.dispose();
    }
    _glyphs.clear();
  }

  void put(
    Canvas c,
    String text,
    Offset center,
    double size,
    Color ink, {
    FontWeight weight = FontWeight.w500,
    double? limit,
    double zoom = 1,
    String? family,
    Alignment align = Alignment.center,
  }) {
    if (ink.a < .015 ||
        zoom < .055 ||
        text.isEmpty ||
        (limit != null && limit < 1)) {
      return;
    }
    final key = (text, size, ink.toARGB32(), weight, family);
    if (_glyphs.length > 550 && !_glyphs.containsKey(key)) {
      for (final k in _glyphs.keys.take(144).toList(growable: false)) {
        _glyphs.remove(k)?.dispose();
      }
    }
    final glyph = _glyphs.putIfAbsent(
      key,
      () => TextPainter(
        textDirection: TextDirection.ltr,
        maxLines: 1,
        text: TextSpan(
          text: text,
          style: type(
            size,
            color: ink,
            weight: weight,
            height: 1.08,
          ).copyWith(fontFamily: family),
        ),
      )..layout(),
    );
    final factor = limit == null
        ? zoom
        : math.min(zoom, limit / math.max(.01, glyph.width));
    final local = Offset(
      -glyph.width * (align.x + 1) * .5,
      -glyph.height * (align.y + 1) * .5,
    );
    if ((factor - 1).abs() < .002) {
      glyph.paint(c, center + local);
      return;
    }
    c.save();
    c.translate(center.dx, center.dy);
    c.scale(factor);
    glyph.paint(c, local);
    c.restore();
  }
}

// The calendar and its legend share the actual symbols. Shapes must remain
// distinct even on the selected day, where all marks are white.
enum _DateMark {
  dot,
  dash,
  ring,
  card;

  void draw(Canvas c, Offset center, Color color, {double scale = 1}) {
    final pen = Paint()..color = color;
    switch (this) {
      case dot:
        c.drawCircle(center, 1.85 * scale, pen);
      case dash:
        c.drawLine(
          center - Offset(2.4 * scale, 0),
          center + Offset(2.4 * scale, 0),
          pen
            ..strokeWidth = 1.7 * scale
            ..strokeCap = StrokeCap.round,
        );
      case ring:
        c.drawCircle(
          center,
          2.2 * scale,
          pen
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.25 * scale,
        );
      case card:
        c.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: center,
              width: 7 * scale,
              height: 5 * scale,
            ),
            Radius.circular(1.2 * scale),
          ),
          pen
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.1 * scale,
        );
        c.drawLine(
          center - Offset(3.2 * scale, .75 * scale),
          center + Offset(3.2 * scale, -.75 * scale),
          pen..strokeWidth = .9 * scale,
        );
    }
  }
}

class _DateInk {
  _DateInk(
    BuildContext context,
    this.words,
    this.hidden,
    this.unitCode, {
    this.onWater = false,
  }) : text = onWater
           ? Color(context.dark ? 0xfff6fbff : 0xff213140)
           : context.text,
       muted = onWater
           ? Color(context.dark ? 0xffdfefff : 0xff465766)
           : context.secondary,
       blue = onWater
           ? Color(context.dark ? 0xffa6d9ff : 0xff245582)
           : context.link,
       green = onWater
           ? Color(context.dark ? 0xff92f4ce : 0xff11694f)
           : context.positive,
       dark = context.dark,
       family = Theme.of(context).textTheme.bodyMedium?.fontFamily;
  final Color text, muted, blue, green;
  final String? family;
  final String unitCode;
  final bool dark, hidden, onWater;
  final _DatePrint words;
  Color get coral => dark ? const Color(0xffff977a) : const Color(0xffbd422c);
  Color get end => dark ? const Color(0xff387cd5) : const Color(0xff216bc5);
  Color get wash => dark ? const Color(0xff203e67) : const Color(0xffddebfc);
  Color get quiet => dark ? const Color(0xff2a384a) : const Color(0xffedf2f8);

  void label(
    Canvas c,
    String value,
    Offset pos,
    double size,
    Color color, {
    double? width,
    FontWeight weight = FontWeight.w500,
    double zoom = 1,
    Alignment align = Alignment.center,
  }) => words.put(
    c,
    value,
    pos,
    size,
    color,
    weight: weight,
    zoom: zoom,
    limit: width,
    align: align,
    family: family,
  );
  void weekdays(Canvas c, _DatePlate grid, {double alpha = 1}) {
    if (alpha < .03) return;
    for (var i = 0; i < 7; i++) {
      final d = (grid.weekStart + i - 1) % 7;
      label(
        c,
        '一二三四五六日'[d],
        Offset((i + .5) * grid.column, grid.header * .47),
        12.4 * grid.scale,
        (d >= 5 ? blue : muted).withValues(alpha: alpha),
        weight: onWater ? FontWeight.w500 : semibold,
        width: grid.column - 4,
      );
    }
  }

  void band(Canvas c, Rect box, int day, DaySpan? range) {
    if (range == null || !range.contains(day)) return;
    final start = day == range.start, finish = day == range.end;
    if (start && finish) return;
    final rect = Rect.fromLTRB(
      start ? box.center.dx : box.left - .3,
      box.top + 4,
      finish ? box.center.dx : box.right + .3,
      box.bottom - 4,
    );
    c.drawRect(rect, Paint()..color = wash);
  }

  void date(
    Canvas c,
    _DatePlate grid,
    Rect box,
    int day,
    int ordinal, {
    required bool focused,
    DaySpan? span,
    _DateBucket? data,
    double reveal = 1,
    double grow = 1,
  }) {
    if (grow < .025 || reveal < .005) return;
    final compact = grid.compact;
    final included = span?.contains(day) == true;
    final endcap = day == span?.start || day == span?.end;
    final current = day == 0;
    final on = span == null ? focused : endcap;
    final wet = onWater && !compact && span == null;
    final tone = wet && (on || current)
        ? current
              ? Color(dark ? 0xffffac99 : 0xffd43831)
              : blue
        : on
        ? Colors.white
        : current
        ? coral
        : included
        ? blue
        : text;
    Color soften(Color tone) => reveal >= .99
        ? tone
        : tone.withValues(alpha: (unit(reveal) * 4).round() / 4);
    final pitch = box.center;
    final side = math.min(box.width - 3.5, box.height - 3);
    if (side < 1) return;
    final hasInk = !compact && !hidden && data != null;
    final marked =
        hasInk &&
        (data.showExpense || data.earned > 0 || data.posted || data.pendingDay);
    if (wet && (marked || on || current)) {
      final w = math.min(box.width - (on ? 3 : 9), box.height - 4);
      final h = math.min(w + (grid.scale - 1) * 12, box.height - 5);
      if (w > 1 && h > 1) {
        final rect = Rect.fromCenter(center: pitch, width: w, height: h);
        final tile = RRect.fromRectAndRadius(rect, Radius.circular(w * .29));
        final pen = Paint()
          ..color = const Color(0xff19364e)
              .withValues(alpha: reveal * (on ? .13 : .022));
        c.drawRRect(tile.shift(const Offset(0, 1.1)), pen);
        final frost = dark ? const Color(0xff133856) : const Color(0xfff5fcff);
        final opacity = dark ? (on ? .79 : .39) : (on ? .82 : .55);
        c.drawRRect(
          tile,
          pen..color = frost.withValues(alpha: reveal * opacity),
        );
        if (dark && !on) {
          c.drawRRect(
            tile.deflate(.38),
            pen
              ..style = PaintingStyle.stroke
              ..strokeWidth = .76
              ..color = const Color(0xffbadbff).withValues(alpha: .16 * reveal),
          );
        }
        if (on) {
          c.drawRRect(
            tile.deflate(.7),
            pen
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.4
              ..color = Color(dark ? 0xffbbe4ff : 0xffffffff)
                  .withValues(alpha: reveal * .88),
          );
          final y = box.bottom - .2;
          c.drawLine(
            Offset(pitch.dx - w * .24, y),
            Offset(pitch.dx + w * .24, y),
            pen
              ..strokeCap = StrokeCap.round
              ..strokeWidth = 3.6
              ..color = soften(tone),
          );
        }
      }
    } else if (on || current && !included) {
      final shape = compact
          ? Rect.fromCenter(center: pitch, width: side, height: side)
          : box.deflate(2.1);
      c.drawRRect(
        RRect.fromRectAndRadius(
          shape,
          Radius.circular(compact ? side * .5 : math.min(15, side * .345)),
        ),
        Paint()..color = on ? end : quiet,
      );
    }
    final y = hasInk && (!wet || marked)
        ? -math.min(8.8, box.height * .146)
        : 0.0;
    final scale = math.min(1.23, grid.scale);
    final line = wet
        ? 15.8
        : hasInk
        ? 14.9
        : 15.4;
    label(
      c,
      '$ordinal',
      pitch + Offset(0, y),
      line * scale,
      soften(tone),
      weight: on || current
          ? strong
          : wet
          ? FontWeight.w500
          : semibold,
      width: box.width - 6,
      zoom: grow,
    );
    if (hasInk && box.width > 29 && reveal > .37) {
      final paid = data.paid, earned = data.earned;
      final shown = data.showExpense || earned > 0;
      if (shown) {
        final code = data.showExpense ? _brief(paid) : '+${_brief(earned)}';
        label(
          c,
          code,
          pitch + Offset(0, math.min(10.5, box.height * .175)),
          10.55 * scale,
          soften(
            on && !wet ? Colors.white : (data.showExpense ? muted : green),
          ),
          width: box.width - 6,
          weight: on
              ? semibold
              : wet
              ? FontWeight.w400
              : FontWeight.w500,
          zoom: grow,
        );
      }
      final pos = Offset(
        pitch.dx,
        box.bottom -
            (wet
                ? on
                      ? 6.1
                      : 3.3
                : 6.6),
      );
      if (reveal > .61 &&
          (data.pendingDay ||
              data.posted && !shown ||
              data.showExpense && earned > 0)) {
        double x = 0;
        if (data.posted && (!shown || data.showExpense && earned > 0)) {
          x = data.pendingDay ? 4.3 : 0;
          final mark = earned > 0 ? _DateMark.dot : _DateMark.dash;
          mark.draw(
            c,
            pos - Offset(x, 0),
            on && !wet
                ? Colors.white
                : earned > 0
                ? green
                : blue,
          );
        }
        if (data.pendingDay) {
          final mark = data.terms.isEmpty ? _DateMark.ring : _DateMark.card;
          mark.draw(c, pos + Offset(x, 0), on && !wet ? Colors.white : coral);
        }
      }
    }
  }

  String _brief(int n) {
    if (n < 0) return '−${_brief(-n)}';
    // Native units are integers. Avoid rounding an actual small payment to 0.
    final value = n / math.pow(10, places(unitCode));
    if (value >= 100000000) return '${(value / 100000000).toStringAsFixed(1)}亿';
    if (value >= 10000) return '${(value / 10000).toStringAsFixed(1)}万';
    if (value >= 1000) return '${(value / 1000).toStringAsFixed(1)}k';
    if (value >= 10) return '${value.round()}';
    if (value >= 1) {
      return value.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
    }
    if (value < .01 && n > 0) return '<.01';
    return value.toStringAsFixed(2);
  }
}
