part of 'main.dart';

extension _ClassicMetrics on _OverviewState {
  String _miniTitle(BuildContext ctx, _Indicator id) => switch (id) {
    _Indicator.due => ctx.english ? 'Upcoming bills' : '近期账单',
    _Indicator.debts => ctx.english ? 'To repay' : id.title,
    _Indicator.balance => ctx.english ? 'Monthly balance' : id.title,
    _Indicator.gaps => ctx.english ? 'Shortfall' : id.title,
    _ => ctx.uiLabel(id.title),
  };

  Color _miniTone(BuildContext ctx, _Indicator id) => switch (id) {
    _Indicator.gaps || _Indicator.debts =>
      ctx.dark ? const Color(0xffffa27d) : const Color(0xffab380d),
    _Indicator.balance || _Indicator.income => ctx.positive,
    _Indicator.week =>
      ctx.dark ? const Color(0xffa5a9ff) : const Color(0xff5255c5),
    _ => ctx.link,
  };

  Future<_Indicator?> classicPickMini(
    int side,
    _Indicator selected,
    _Indicator paired,
  ) {
    const choices = [
      _Indicator.week,
      _Indicator.net,
      _Indicator.balance,
      _Indicator.due,
      _Indicator.debts,
    ];
    return receiptPanel<_Indicator>((ctx) {
      final stacked =
          MediaQuery.sizeOf(ctx).width < 355 ||
          MediaQuery.textScalerOf(ctx).scale(14) > 18 ||
          ctx.english;
      Widget choice(_Indicator opt) {
        final tone = _miniTone(ctx, opt);
        final reading = _indicatorReading(opt);
        final title = fitText(
          _miniTitle(ctx, opt),
          type(15.5, weight: strong, color: ctx.text),
          alignment: Alignment.centerLeft,
        );
        final price = fitText(
          reading.label,
          type(14, color: ctx.secondary, weight: semibold),
          alignment: stacked ? Alignment.centerLeft : Alignment.centerRight,
        );
        return Semantics(
          selected: selected == opt,
          button: true,
          child: GestureDetector(
            key: Key('metric-${opt.name}'),
            onTap: () {
              if (ModalRoute.of(ctx)?.isCurrent == true) {
                Navigator.pop(ctx, opt);
              }
            },
            behavior: HitTestBehavior.opaque,
            child: Container(
              constraints: const BoxConstraints(minHeight: 61),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              decoration: BoxDecoration(
                color: selected == opt
                    ? ctx.link.withValues(alpha: ctx.dark ? .14 : .07)
                    : null,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                children: [
                  Container(
                    height: 40,
                    width: 40,
                    decoration: BoxDecoration(
                      color: tone.withValues(alpha: ctx.dark ? .14 : .1),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Icon(opt.icon, size: 21, color: tone),
                  ),
                  const SizedBox(width: 12),
                  if (stacked)
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [title, const SizedBox(height: 3), price],
                      ),
                    )
                  else ...[
                    Expanded(flex: 4, child: title),
                    const SizedBox(width: 8),
                    Expanded(flex: 5, child: price),
                  ],
                  if (paired == opt || selected == opt) ...[
                    const SizedBox(width: 9),
                    if (paired == opt)
                      Text(
                        ctx.english ? 'Swap' : '对调',
                        style: type(13, color: ctx.link, weight: semibold),
                      )
                    else
                      Icon(Icons.check_rounded, size: 20, color: ctx.link),
                  ],
                ],
              ),
            ),
          ),
        );
      }

      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Column(
          children: [
            const _ReceiptGrip(dismissible: true),
            Text(
              ctx.uiLabel(side == 0 ? '左边小卡' : '右边小卡'),
              style: type(18, weight: strong),
            ),
            const SizedBox(height: 12),
            for (final opt in choices) choice(opt),
          ],
        ),
      );
    });
  }

  Widget classicMini(
    int side,
    _Indicator id,
    _IndicatorReading reading,
    VoidCallback open,
  ) {
    final warning = id == _Indicator.gaps;
    final en = context.english;
    final tone = _miniTone(context, id);
    final ink = warning || id == _Indicator.debts ? tone : context.text;
    final count = reading.count;
    final caption = switch (id) {
      _Indicator.gaps =>
        en ? '${gapCards.length} low' : '${gapCards.length} 张不足',
      _Indicator.net =>
        en ? '${book.usable.length} accounts' : '${book.usable.length} 个账户',
      _Indicator.due => en ? 'Next 30 days' : '30 天内',
      _Indicator.day when weeklyFocus => en ? 'This week' : '本周',
      _Indicator.debts => en ? '$count due' : '$count 笔待还',
      _Indicator.yearly => '${today.year}',
      _ => context.monthTitle(today),
    };
    final large = MediaQuery.textScalerOf(context).scale(14) > 18;
    final week = id == _Indicator.week;
    final cards = warning
        ? gapCards.keys
        : id == _Indicator.net
        ? book.usable
        : const <Account>[];
    final marks = cards.take(3).toList();
    return Semantics(
      button: true,
      child: GestureDetector(
        key: Key('indicator-$side'),
        onLongPress: () {
          tick();
          pickIndicator(side);
        },
        onTap: open,
        behavior: HitTestBehavior.opaque,
        child: Container(
          height: large ? 157 : 135,
          padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
          decoration: BoxDecoration(
            color: context.surface,
            borderRadius: BorderRadius.circular(24),
            boxShadow: classicShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: fitText(
                      _miniTitle(context, id),
                      type(14, weight: semibold, color: context.secondary),
                      alignment: Alignment.centerLeft,
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: context.secondary,
                    size: 17,
                  ),
                ],
              ),
              const SizedBox(height: 3),
              SizedBox(
                height: large ? 36 : 29,
                child: fitText(
                  reading.label,
                  type(22, color: ink, weight: strong),
                  alignment: Alignment.centerLeft,
                ),
              ),
              if (week)
                Expanded(child: _weeklyColumns(reading.incomplete))
              else ...[
                const Spacer(),
                Row(
                  children: [
                    if (marks.isEmpty)
                      Icon(id.icon, size: 21, color: tone)
                    else
                      SizedBox(
                        width: 25 + 7.0 * (marks.length - 1),
                        height: 19,
                        child: Stack(
                          children: [
                            for (int i = marks.length - 1; i >= 0; i--)
                              Positioned(
                                left: i * 7.0,
                                width: 25,
                                height: 18,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [
                                        _plastics[marks[i].style %
                                                _plastics.length]
                                            .$1,
                                        _plastics[marks[i].style %
                                                _plastics.length]
                                            .$2,
                                      ],
                                    ),
                                    borderRadius: BorderRadius.circular(4.5),
                                    border: Border.all(
                                      color: context.surface,
                                      width: 1.2,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: fitText(
                        caption,
                        type(12.4, color: context.secondary),
                        alignment: Alignment.centerRight,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // The chart and total both describe posted spending only. A refund can
  // put an entire day below zero, so preserve a shared zero line.
  Widget _weeklyColumns(bool incomplete) {
    final week = book.rangeFor(Period.week);
    final amounts = stats.forBook(book);
    final displayed = !hidden && !incomplete;
    final values = [
      for (int d = week.start; d <= week.end; d++)
        displayed ? amounts.sum(DaySpan(d, d), 0) : 0,
    ];
    final high = values.fold<int>(0, math.max),
        low = values.fold<int>(0, math.min);
    final extent = math.max(1, high - low);
    final zero = low == 0 ? 1.0 : high / extent;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          for (final (i, value) in values.indexed)
            Expanded(
              child: Column(
                children: [
                  Expanded(
                    child: SizedBox(
                      width: 9,
                      child: CustomPaint(
                        painter: _DayLevel(
                          value / extent,
                          zero,
                          context.dark,
                          context.positive,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  SizedBox(
                    height: 15,
                    child: fitText(
                      _weekdayLabel(dateAt(week.start + i)),
                      type(
                        11.5,
                        weight: week.start + i == 0 ? strong : FontWeight.w500,
                        color: week.start + i == 0
                            ? context.text
                            : context.secondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  String _weekdayLabel(DateTime d) => context.english
      ? MaterialLocalizations.of(context).narrowWeekdays[d.weekday % 7]
      : week(d).substring(1);
}

class _DayLevel extends CustomPainter {
  const _DayLevel(this.amount, this.zero, this.dark, this.credit);
  final double amount, zero;
  final bool dark;
  final Color credit;

  @override
  void paint(Canvas c, Size size) {
    final paint = Paint()
      ..color = dark ? const Color(0xff3b3b41) : const Color(0xffeef0f5);
    final radius = Radius.circular(size.width / 2);
    c.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, radius), paint);
    final baseline = zero * size.height;
    if (amount != 0) {
      final height = math.max(3.0, amount.abs() * size.height);
      final start = amount < 0 ? baseline : math.max(0.0, baseline - height);
      final end = amount < 0
          ? math.min(size.height, baseline + height)
          : baseline;
      paint.color = amount < 0
          ? credit
          : dark
          ? const Color(0xff9399ff)
          : const Color(0xff585dda);
      c.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(0, start, size.width, end),
          radius,
        ),
        paint,
      );
    }
    if (zero < 1) {
      paint.color = dark ? const Color(0xffa7a8af) : const Color(0xff7f8494);
      c.drawLine(Offset(-1, baseline), Offset(size.width + 1, baseline), paint);
    }
  }

  @override
  bool shouldRepaint(_DayLevel old) =>
      amount != old.amount ||
      zero != old.zero ||
      dark != old.dark ||
      credit != old.credit;
}
