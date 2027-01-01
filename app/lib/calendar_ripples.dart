import 'package:flutter/widgets.dart';

/// Each retained date has its own hit-test transform during a month swipe.
class CalendarRippleGrid extends StatelessWidget {
  const CalendarRippleGrid({
    required this.step,
    required this.rows,
    this.start = 0,
    required this.children,
    super.key,
  });
  final double step;
  final int rows, start;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: step * rows,
    child: Flow(
      clipBehavior: Clip.none,
      delegate: _DayLayout(step, rows, start),
      children: children,
    ),
  );
}

class _DayLayout extends FlowDelegate {
  _DayLayout(this.step, this.rows, this.start);
  final double step;
  final int rows, start;

  // RenderFlow keeps each transform for hit testing until its next paint.
  // Never share a matrix between children, or a tap could hit a different day.
  late final transforms = List.generate(rows * 7, (_) => Matrix4.identity());

  @override
  Size getSize(BoxConstraints constraints) =>
      constraints.constrain(Size(constraints.maxWidth, step * rows));
  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints.tightFor(width: constraints.maxWidth / 7, height: step);

  @override
  void paintChildren(FlowPaintingContext context) {
    final w = context.size.width / 7;
    for (int i = 0; i < context.childCount; i++) {
      final row = (i + start) ~/ 7, col = (i + start) % 7;
      final x = col * w, y = row * step;
      final m = transforms[i]..setIdentity();
      m
        ..setEntry(0, 3, x)
        ..setEntry(1, 3, y);
      context.paintChild(i, transform: m);
    }
  }

  @override
  bool shouldRepaint(_DayLayout old) =>
      old.start != start || old.step != step || old.rows != rows;
}
