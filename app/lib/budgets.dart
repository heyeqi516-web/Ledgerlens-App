part of 'main.dart';

extension _BudgetTools on _OverviewState {
  Future<int?> budgetInput(
    String title, {
    int? initial,
    bool clear = false,
    String? note,
    BudgetCycle? cycle,
    ValueChanged<BudgetCycle>? onCycle,
  }) async {
    int? visible = initial == null ? null : book.inBase(initial);
    final en = context.english;
    final _AmountModes? modes = cycle == null
        ? null
        : (
            initial: cycle.index,
            items: [
              for (final scope in BudgetCycle.values)
                (
                  label: scope == BudgetCycle.week
                      ? (en ? 'Weekly' : '每周预算')
                      : (en ? 'Monthly' : '每月预算'),
                  amount: book.inBase(scope.limit(book)),
                  protected:
                      scope.limit(book) > 0 &&
                      book.inBase(scope.limit(book)) == 0,
                  canClear: scope.limit(book) > 0,
                ),
            ],
            select: (index) {
              final selected = BudgetCycle.values[index];
              initial = selected.limit(book);
              visible = book.inBase(selected.limit(book));
              onCycle?.call(selected);
            },
          );
    final value = classic
        ? await _billAmount(
            book.base,
            visible ?? 0,
            label: context.uiLabel(title),
            modes: modes,
            clearLabel: clear && (modes != null || (initial ?? 0) > 0)
                ? (en ? 'Turn off' : '停用')
                : null,
            zero: true,
            // A nonzero saved cap can round to zero in a different unit.
            // Only an explicit keystroke may clear it.
            requireInput: (initial ?? 0) > 0 && visible == 0,
          )
        : await amountPanel(
            title,
            initial: visible,
            unit: book.base,
            note: note,
            clear: clear,
          );
    if (value == null || value == 0) return value;
    if (value == visible) return initial;
    final fen = book.convert(value, book.base);
    if (fen == null || fen < 1 || fen > maxUnits) {
      notice('换算后的金额超出范围');
      return null;
    }
    return fen;
  }

  Future<void> setStart({required bool week}) async {
    final old = book.weekStart, oldDay = book.statementDay;
    final value = classic
        ? await _periodOrigin(week, week ? old : oldDay)
        : await choice<int>(
            week ? '每周从哪天开始' : '报告每月从几号开始',
            week
                ? [for (int i = 1; i <= 7; i++) (i, '周${'一二三四五六日'[i - 1]}')]
                : [for (int i = 1; i <= 31; i++) (i, '每月 $i 日')],
            current: week ? old : oldDay,
          );
    if (value == null || !mounted) return;
    final confirmed = (week ? _Setup.week : _Setup.month).confirmed;
    if (value == (week ? old : oldDay)) {
      if (!book.demo && prefs[confirmed] != true) {
        setPreference(confirmed, true);
      }
      return;
    }
    if (!book.demo) prefs[confirmed] = true;
    changeCycle(week: week, value: value);
  }

  Future<int?> _periodOrigin(bool week, int selected) {
    return receiptPanel<int>((ctx) {
      void pick(int value) {
        if (ModalRoute.of(ctx)?.isCurrent != true) return;
        if (value != selected) tick();
        Navigator.pop(ctx, value);
      }

      Widget option(int i) {
        final active = selected == i;
        if (!week) {
          return _DateNumber(
            i,
            key: Key('month-origin-$i'),
            selected: active,
            onPick: () => pick(i),
          );
        }
        return _MenuItem(
          '周${'一二三四五六日'[i - 1]}',
          () => pick(i),
          selected: active,
          key: Key('week-origin-$i'),
        );
      }

      return SingleChildScrollView(
        key: const Key('period-origin-sheet'),
        padding: EdgeInsets.fromLTRB(
          week ? 12 : 19,
          4,
          week ? 12 : 19,
          week ? 12 : 20,
        ),
        child: Column(
          children: [
            const _ReceiptGrip(dismissible: true),
            Text(
              week ? '一周从哪天开始' : '每月从几号算起',
              style: type(19, weight: strong, height: 1.34),
            ),
            const SizedBox(height: 5),
            Text(
              week ? '周报和每周预算都从这天开始' : '报告按月看时从这天算起\n小月没有这一天，就从月底算起',
              textAlign: TextAlign.center,
              style: type(13.5, color: ctx.secondary, height: 1.4),
            ),
            SizedBox(height: week ? 8 : 12),
            if (week)
              for (int day = 1; day <= 7; day++) option(day)
            else
              _MonthDays(option),
          ],
        ),
      );
    });
  }

  void changeCycle({required bool week, required int value}) {
    final period = week ? Period.week : Period.month;
    // Match before changing the book. A historical month keeps the year
    // and month of its opening date. The middle of a historical week
    // gives the new week with the greatest overlap. Preserve custom spans.
    DaySpan Function()? updated(DaySpan range) {
      final prior = book.rangeFor(period, anchor: range.start);
      if (prior.within(firstDay, lastDay) != range) return null;
      if (range.contains(0)) {
        return () => book.rangeFor(period).within(firstDay, lastDay);
      }
      if (week) {
        return () => book
            .rangeFor(period, anchor: prior.start + 3)
            .within(firstDay, lastDay);
      }
      final opening = dateAt(prior.start);
      return () => book.summaryMonth(opening);
    }

    final trackingSummary = studio && month == presentMonth;
    final active = studio && window.chosenPeriod != period
        ? null
        : updated(window.span);
    final initial = studio && window.initialPeriod != period
        ? null
        : updated(window.initial);
    mutate(() {
      if (week) {
        book.weekStart = value;
      } else {
        book.statementDay = value;
        if (trackingSummary) month = presentMonth;
      }
      if (active != null) {
        window.select(active());
        window.dragOrigin = null;
        window.selected = null;
      }
      if (initial != null) window.initial = initial();
    });
  }

  Future<void> budgetPage({bool weekly = false}) async {
    if (classic) {
      await _classicBudget(weekly: weekly);
      return;
    }
    await panel(
      '预算',
      (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          void update() {
            if (ctx.mounted) refresh(() {});
          }

          final info = book.budgetStatus(weekly: weekly);
          final sums = book.allocations(info.span);
          final cats = book.categories
              .where(
                (c) =>
                    !c.income &&
                    c.parent.isEmpty &&
                    (!c.hidden || book.caps.containsKey(c.id)),
              )
              .toList();
          final cap = book.caps, free = book.unallocated;
          String money(int n) => hidden ? '••••' : book.showTotal(n);
          Future<void> setCap(Category c) async {
            final n = await budgetInput(
              '${c.name}预算',
              initial: cap[c.id],
              clear: cap.containsKey(c.id),
              note: hidden ? '' : '本期已花 ${money(sums[c.id] ?? 0)}',
            );
            if (n == null || !mounted) return;
            mutate(() {
              if (n == 0) {
                cap.remove(c.id);
              } else {
                cap[c.id] = n;
              }
            });
            update();
          }

          Future<void> adjust() async {
            if (weekly) {
              final n = await budgetInput(
                '每周预算',
                initial: book.weekBudget == 0 ? null : book.weekBudget,
                clear: book.weekBudget > 0,
              );
              if (n != null && mounted) mutate(() => book.weekBudget = n);
            } else {
              await budget();
            }
            update();
          }

          return Column(
            children: [
              _Segments(
                ['每月', '每周'],
                weekly ? 1 : 0,
                (i) => refresh(() => weekly = i == 1),
                reduce: reduce,
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.fromLTRB(17, 12, 17, 17),
                decoration: BoxDecoration(
                  color: ctx.surface,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Column(
                  children: [
                    GestureDetector(
                      key: const Key('budget-cap'),
                      behavior: HitTestBehavior.opaque,
                      onTap: adjust,
                      child: Row(
                        children: [
                          Text(
                            weekly ? '每周总预算' : '每月总预算',
                            style: type(15, weight: strong),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: fitText(
                              !info.enabled ? '设置' : money(info.limit),
                              type(18, weight: strong),
                              alignment: Alignment.centerRight,
                            ),
                          ),
                          const SizedBox(width: 3),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: ctx.secondary,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    _BudgetBar(info, hidden),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: fitText(
                            '已花  ${money(info.spent)}',
                            type(13, color: ctx.secondary),
                            alignment: Alignment.centerLeft,
                          ),
                        ),
                        if (info.enabled)
                          Expanded(
                            child: fitText(
                              '${info.over ? '超出' : '剩余'}  ${money(info.left.abs())}',
                              type(
                                13,
                                color: !hidden && info.over
                                    ? ctx.accent
                                    : ctx.text,
                                weight: strong,
                              ),
                              alignment: Alignment.centerRight,
                            ),
                          ),
                      ],
                    ),
                    if (info.perDay != null && !hidden) ...[
                      const SizedBox(height: 13),
                      _rule(ctx),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: fitText(
                              info.span.label,
                              type(13, color: ctx.secondary),
                              alignment: Alignment.centerLeft,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: fitText(
                              '每天可用 ${money(info.perDay!)}',
                              type(13, weight: semibold),
                              alignment: Alignment.centerRight,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 13),
              _Section([
                _Option(
                  weekly ? '每周起算日' : '报告月起算日',
                  () async {
                    await setStart(week: weekly);
                    update();
                  },
                  key: const Key('period-origin'),
                  value: weekly
                      ? '周${'一二三四五六日'[book.weekStart - 1]}'
                      : '${book.statementDay} 日',
                ),
                if (!weekly && book.budget > 0)
                  _Option(
                    free >= 0 || hidden ? '未分配' : '超额分配',
                    null,
                    value: money(free.abs()),
                    danger: free < 0 && !hidden,
                  ),
              ]),
              if (!weekly) ...[
                if (!hidden && cap.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.fromLTRB(15, 12, 15, 14),
                    margin: const EdgeInsets.only(bottom: 15),
                    decoration: BoxDecoration(
                      color: ctx.surface,
                      borderRadius: BorderRadius.circular(19),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Text('已分配', style: type(14, weight: semibold)),
                            const Spacer(),
                            fitText(
                              money(book.budget - free),
                              type(15, weight: strong),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: SizedBox(
                            height: 13,
                            child: Row(
                              children: [
                                for (int i = 0; i < cats.length; i++)
                                  if ((cap[cats[i].id] ?? 0) > 0)
                                    Expanded(
                                      flex: cap[cats[i].id]!,
                                      child: ColoredBox(
                                        color: _hues[i % _hues.length],
                                        child: const SizedBox.expand(),
                                      ),
                                    ),
                                if (free > 0)
                                  Expanded(
                                    flex: free,
                                    child: ColoredBox(
                                      color: ctx.secondary.withValues(
                                        alpha: .09,
                                      ),
                                      child: const SizedBox.expand(),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                _Section([
                  for (final c in cats)
                    GestureDetector(
                      key: Key('cap-${c.id}'),
                      onTap: () => setCap(c),
                      behavior: HitTestBehavior.opaque,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 15,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            Medallion(c.icon, size: 36),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: fitText(
                                          c.name,
                                          type(15.5, weight: semibold),
                                          alignment: Alignment.centerLeft,
                                        ),
                                      ),
                                      const SizedBox(width: 5),
                                      Expanded(
                                        child: fitText(
                                          cap.containsKey(c.id)
                                              ? money(cap[c.id]!)
                                              : '＋',
                                          type(
                                            cap.containsKey(c.id) ? 14 : 19,
                                            weight: strong,
                                            color: cap.containsKey(c.id)
                                                ? ctx.text
                                                : ctx.secondary,
                                          ),
                                          alignment: Alignment.centerRight,
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (!hidden && cap.containsKey(c.id)) ...[
                                    const SizedBox(height: 7),
                                    _BudgetBar(
                                      BudgetStatus(
                                        cap[c.id]!,
                                        sums[c.id] ?? 0,
                                        info.span,
                                      ),
                                      false,
                                      thin: true,
                                    ),
                                  ],
                                  const SizedBox(height: 4),
                                  fitText(
                                    hidden
                                        ? '••••'
                                        : (cap[c.id] ?? 0) > 0 &&
                                              (sums[c.id] ?? 0) > cap[c.id]!
                                        ? '超出 ${money(sums[c.id]! - cap[c.id]!)}'
                                        : '已花 ${money(sums[c.id] ?? 0)}',
                                    type(12.5, color: ctx.secondary),
                                    alignment: Alignment.centerLeft,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ], title: '分类预算'),
              ],
              _Button(
                '查看这段时间的支出',
                () => browse(
                  info.span.label,
                  stats.rows(info.span, flow: Flow.expense),
                ),
                fill: true,
              ),
            ],
          );
        },
      ),
    );
  }

  Widget reportBudget(DaySpan span) {
    final monthly =
        book.rangeFor(Period.month, anchor: span.start) == span ||
        Period.month.at(span.start) == span;
    final weekly = book.rangeFor(Period.week, anchor: span.start) == span;
    if (!weekly && !monthly) return const SizedBox.shrink();
    final info = book.budgetStatus(
      weekly: weekly,
      anchor: span.contains(0) ? 0 : span.start,
    );
    String money(int value) => hidden ? '••••' : book.showTotal(value);
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        key: const Key('report-budget'),
        onTap: () => budgetPage(weekly: weekly),
        child: panelPaper(
          Column(
            children: [
              Row(
                children: [
                  Text(
                    weekly
                        ? '周预算'
                        : span == info.span
                        ? '月预算'
                        : '${dateAt(info.span.start).month} 月预算',
                    style: type(16, weight: strong),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: fitText(
                      info.enabled ? money(info.limit) : '设置预算',
                      type(13, color: context.secondary),
                      alignment: Alignment.centerLeft,
                    ),
                  ),
                  if (!hidden && info.enabled)
                    Flexible(
                      child: fitText(
                        '${(info.ratio * 100).round()}%',
                        type(
                          16,
                          weight: strong,
                          color: info.over ? context.accent : context.positive,
                        ),
                        alignment: Alignment.centerRight,
                      ),
                    ),
                  const SizedBox(width: 5),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: context.secondary,
                    size: 18,
                  ),
                ],
              ),
              if (info.enabled && !hidden) ...[
                const SizedBox(height: 13),
                _BudgetBar(info, hidden),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: fitText(
                        '${info.over ? '超出' : '剩余'} ${money(info.left.abs())}',
                        type(
                          14,
                          weight: semibold,
                          color: info.over ? context.accent : context.text,
                        ),
                        alignment: Alignment.centerLeft,
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (span.contains(0) && info.perDay != null)
                      Expanded(
                        child: fitText(
                          '每天可用 ${money(info.perDay!)}',
                          type(13, color: context.secondary),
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
}

class _BudgetBar extends StatelessWidget {
  const _BudgetBar(this.info, this.hide, {this.thin = false});
  final BudgetStatus info;
  final bool thin, hide;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: hide ? 0.0 : unit(info.ratio)),
    duration: Duration(
      milliseconds: hide || MediaQuery.disableAnimationsOf(context) ? 0 : 320,
    ),
    curve: Curves.easeOutCubic,
    builder: (ctx, v, _) => LinearProgressIndicator(
      value: hide ? 0 : v,
      backgroundColor: ctx.secondary.withValues(alpha: .13),
      color: info.over && !hide ? ctx.accent : ctx.positive,
      minHeight: thin ? 4 : 10,
      borderRadius: BorderRadius.circular(12),
    ),
  );
}
