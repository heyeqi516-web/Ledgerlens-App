part of 'main.dart';

/// These children keep their render objects for the entire drag. Motion
/// updates the fan and the transform at paint time. Only a change of the
/// uppermost receipt needs another title, amount and set of merchant marks.
class _RollingTicket extends StatefulWidget {
  const _RollingTicket(this.roll, this.position, this.hidden, this.reduce);
  final ReceiptRoll roll;
  final Animation<double> position;
  final bool hidden, reduce;

  @override
  State<_RollingTicket> createState() => _RollingTicketState();
}

class _RollingTicketState extends State<_RollingTicket> {
  late int day;
  int get selected => widget.roll.nearest(widget.position.value);

  @override
  void initState() {
    super.initState();
    day = selected;
    widget.position.addListener(updateInk);
  }

  void updateInk() {
    final d = selected;
    if (d != day) setState(() => day = d);
  }

  @override
  void didUpdateWidget(_RollingTicket old) {
    super.didUpdateWidget(old);
    if (old.position != widget.position) {
      old.position.removeListener(updateInk);
      widget.position.addListener(updateInk);
    }
    day = selected;
  }

  @override
  void dispose() {
    widget.position.removeListener(updateInk);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final roll = widget.roll;
    final at = roll.slotAt(day.toDouble()).round();
    final geometry = _TicketGeometry(roll, widget.position, widget.reduce);
    final items = roll.items(day);
    final unprinted = items.isEmpty && !context.dark;
    final stock = _StockPainter(
      unprinted ? const Color(0xfffcf6f1) : context.surface,
      front: true,
    );
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.expand,
      children: [
        if (roll.days.length > 1)
          RepaintBoundary(
            child: CustomPaint(
              painter: _FanBack(
                0,
                context.dark,
                unprinted ? _Fan._parchment : _Fan._layers,
                before: math.min(5, at),
                after: math.min(5, roll.days.length - at - 1),
                motion: geometry,
              ),
            ),
          ),
        widgets.Flow(
          key: const Key('printed-ticket'),
          clipBehavior: Clip.none,
          delegate: _TicketPose(geometry),
          children: [
            CustomPaint(painter: stock, child: const SizedBox.expand()),
            _Face(
              day: day,
              items: items,
              book: roll.book,
              hidden: widget.hidden,
              inkOnly: true,
            ),
            CustomPaint(
              painter: _InkWash(geometry, stock),
              child: const SizedBox.expand(),
            ),
          ],
        ),
      ],
    );
  }
}

class _TicketGeometry {
  const _TicketGeometry(this.roll, this.motion, this.reduced);
  final ReceiptRoll roll;
  final Animation<double> motion;
  final bool reduced;
  // With reduced motion only changes of the front receipt need a repaint.
  // updateInk still follows the ruler even while the fan stays at rest.
  Listenable? get repaint => reduced ? null : motion;

  double get offset {
    if (reduced) return 0;
    final slot = roll.slotAt(motion.value);
    return slot.round() - slot;
  }
}

class _TicketPose extends FlowDelegate {
  _TicketPose(this.paper) : super(repaint: paper.repaint);
  final _TicketGeometry paper;

  @override
  void paintChildren(FlowPaintingContext context) {
    final offset = paper.offset, depth = offset.abs();
    final w = context.size.width, h = context.size.height;
    final x = w * .5, y = h * .935;
    // Keep the printing plane at one scale. Resampling all of the text at
    // continuously varying sizes can exhaust the glyph atlas after just a
    // few page changes. Follow the same arc at the centre of the sheet,
    // leaving depth scaling to the unprinted fan.
    const lift = _FanBack.dy + .013 + .435 * _FanBack.shrink;
    final transform = Matrix4.identity()
      ..translateByDouble(
        x + _FanBack.shift(offset) * w,
        y + depth * lift * h,
        0,
        1,
      )
      ..rotateZ(_FanBack.tilt(offset))
      ..translateByDouble(-x, -y, 0, 1);
    context.paintChild(0, transform: transform);
    context.paintChild(1, transform: transform);
    if (depth > .055) context.paintChild(2, transform: transform);
  }

  @override
  bool shouldRepaint(_TicketPose oldDelegate) => oldDelegate.paper != paper;
  @override
  bool shouldRelayout(_TicketPose oldDelegate) => false;
}

class _InkWash extends CustomPainter {
  _InkWash(this.paper, this.stock) : super(repaint: paper.repaint);
  final _TicketGeometry paper;
  final _StockPainter stock;
  @override
  void paint(Canvas canvas, Size size) {
    final blend = unit((paper.offset.abs() - .055) / .445);
    if (blend == 0) return;
    stock.face(canvas, size, wash: .82 * blend * blend * (3 - 2 * blend));
  }

  @override
  bool shouldRepaint(_InkWash old) =>
      paper != old.paper || stock.shouldRepaint(old.stock);
}
