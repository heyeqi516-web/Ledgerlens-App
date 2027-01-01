part of 'main.dart';

/// Presentation only. LedgerBook owns payday boundaries and reporting spans.
class _PeriodPicker extends StatelessWidget {
  const _PeriodPicker({
    required this.period,
    required this.focus,
    required this.selected,
    required this.ranges,
    required this.earlier,
    required this.later,
    required this.move,
    required this.weekStart,
    required this.statementDay,
    required this.onPick,
    required this.configure,
  });
  final Period period;
  final DateTime focus;
  final List<DaySpan> ranges;
  final DaySpan selected;
  final bool earlier, later;
  final int weekStart, statementDay;
  final ValueChanged<int> move;
  final ValueChanged<DaySpan> onPick;
  final VoidCallback configure;
  bool get weekly => period == Period.week;
  bool get year => period == Period.year;

  @override
  Widget build(BuildContext context) {
    final ctx = context;
    final accent = ctx.link;
    final title = year
        ? ctx.uiLabel('选择年份')
        : weekly
        ? ctx.monthTitle(focus)
        : ctx.english
        ? '${focus.year}'
        : '${focus.year}年';
    final large = MediaQuery.textScalerOf(ctx).scale(16) > 22;
    final columns = weekly
        ? 1
        : large
        ? 2
        : 3;
    final weekdays = List.generate(
      7,
      (i) => (ctx.english ? 'MTWTFSS' : '一二三四五六日')[(weekStart - 1 + i) % 7],
    );
    Widget day(String text, Color color, {bool bold = false}) => Expanded(
      child: Center(
        child: fitText(
          text,
          type(15, color: color, weight: bold ? strong : FontWeight.w500),
        ),
      ),
    );
    Widget tile(int index) {
      final span = ranges[index];
      final active = span == selected;
      final now = span.contains(0);
      final start = dateAt(span.start);
      final end = dateAt(span.end);
      final label = year
          ? ctx.english
                ? '${start.year}'
                : '${start.year}年'
          : weekly
          ? '${shortDate(start)}至${shortDate(end)}'
          : ctx.shortMonth(index + 1);
      final ink = active
          ? Colors.white
          : now
          ? accent
          : ctx.text;
      final body = weekly
          ? Row(
              children: [
                for (int col = 0; col < 7; col++)
                  Builder(
                    builder: (_) {
                      final offset =
                          span.start + col - (start.weekday - weekStart) % 7;
                      if (offset < span.start || offset > span.end) {
                        return day('', ink);
                      }
                      final date = dateAt(offset);
                      return day(
                        '${date.day}',
                        date.month == focus.month
                            ? ink
                            : ink.withValues(alpha: active ? .85 : .62),
                        bold: offset == 0,
                      );
                    },
                  ),
              ],
            )
          : Center(
              child: fitText(
                label,
                type(
                  16,
                  color: ink,
                  weight: active || now ? strong : FontWeight.w500,
                ),
              ),
            );
      return Semantics(
        button: true,
        selected: active,
        label: now ? '$label，今天在这里' : label,
        excludeSemantics: true,
        child: GestureDetector(
          key: Key('classic-slot-${span.start}'),
          behavior: HitTestBehavior.opaque,
          onTap: () => onPick(span),
          child: Container(
            height: large
                ? 62
                : weekly
                ? 48
                : 54,
            decoration: BoxDecoration(
              color: active
                  ? accent
                  : weekly
                  ? Colors.transparent
                  : Color.alphaBlend(
                      ctx.text.withValues(alpha: .046),
                      ctx.surface,
                    ),
              border: !active && now
                  ? Border.all(color: accent.withValues(alpha: .58))
                  : null,
              borderRadius: BorderRadius.circular(16),
            ),
            child: body,
          ),
        ),
      );
    }

    Widget arrow(int delta) => IconButton(
      onPressed: (delta < 0 ? earlier : later) ? () => move(delta) : null,
      tooltip: ctx.uiLabel(
        year
            ? (delta < 0 ? '前十二年' : '后十二年')
            : weekly
            ? (delta < 0 ? '前一个月' : '后一个月')
            : (delta < 0 ? '前一年' : '后一年'),
      ),
      icon: Icon(
        delta < 0 ? LucideIcons.chevron_left : LucideIcons.chevron_right,
        size: 21,
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: fitText(
                  title,
                  type(22, weight: strong, color: ctx.text),
                  alignment: Alignment.centerLeft,
                ),
              ),
              arrow(-1),
              arrow(1),
            ],
          ),
          const SizedBox(height: 14),
          if (weekly) ...[
            Row(children: [for (final d in weekdays) day(d, ctx.secondary)]),
            const SizedBox(height: 8),
          ],
          Flexible(
            child: GestureDetector(
              onHorizontalDragEnd: (d) {
                final velocity = d.primaryVelocity ?? 0;
                if (velocity.abs() > 165) move(velocity < 0 ? 1 : -1);
              },
              child: AnimatedSwitcher(
                duration: Duration(
                  milliseconds: MediaQuery.disableAnimationsOf(ctx) ? 0 : 165,
                ),
                child: ListView.builder(
                  key: ValueKey((title, ranges.first.start)),
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemCount: (ranges.length / columns).ceil(),
                  itemBuilder: (_, row) => Padding(
                    padding: EdgeInsets.only(bottom: weekly ? 3 : 9),
                    child: Row(
                      children: [
                        for (int col = 0; col < columns; col++) ...[
                          if (col != 0) const SizedBox(width: 9),
                          Expanded(
                            child: row * columns + col < ranges.length
                                ? tile(row * columns + col)
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (period == Period.month)
            _ServiceRow(
              '月报起始日',
              configure,
              key: const Key('classic-statement-start'),
              value: ctx.dayNumber(statementDay),
              icon: LucideIcons.calendar_days,
            ),
        ],
      ),
    );
  }
}
