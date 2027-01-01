part of 'main.dart';

// Use the same budget-only posted index as the overview and the ticket tag.
// Group only on demand, and refresh after a receipt is corrected or refunded.
extension _BudgetDetail on _OverviewState {
  Future<void> inspectBudget() async {
    // A positive CNY limit may round to zero in the display currency.
    // The editor retains that original amount until explicitly changed.
    if (book.inBase(focusLimit) <= 0) {
      return _classicBudget(weekly: weeklyFocus, focus: true);
    }
    final edit = await receiptPanel<bool>(
      (_) => StatefulBuilder(
        builder: (_, refresh) => watchLedger((ctx) {
          final weekly = weeklyFocus;
          final span = budgetSpan;
          final en = ctx.english;
          final posted = budgetIndex;
          final prices = posted.coverage(span, flow: Flow.expense);
          final limit = book.inBase(weekly ? book.weekBudget : book.budget);
          final b = BudgetStatus(limit, posted.sum(span, 0), span);
          final rows = posted.rows(span, flow: Flow.expense);
          // Group by category identity. Two parents can have the same
          // displayed name but separate budgets and histories.
          final roots = {for (final c in book.categories) c.id: c};
          final groups = book.groupSpending(rows, (e) {
            final key = book.categoryKey(e);
            final parent = roots[key]?.parent ?? '';
            return parent.isEmpty ? key : parent;
          }, posted: true);
          int capFor(SpendingGroup g) =>
              weekly ? 0 : book.inBase(book.caps[g.label] ?? 0);
          int overBy(SpendingGroup g) {
            final cap = capFor(g);
            if (cap == 0 || g.sum <= cap || g.rows.any(book.missingPosted)) {
              return 0;
            }
            return g.sum - cap;
          }

          final maxPaid = groups.isEmpty ? 1 : math.max(1, groups.first.sum);
          if (hidden) {
            groups.sort((a, b) => a.label.compareTo(b.label));
          } else if (!weekly && book.caps.isNotEmpty) {
            final excess = {for (final g in groups) g.label: overBy(g)};
            groups.sort((a, b) {
              final c = excess[b.label]!.compareTo(excess[a.label]!);
              return c != 0 ? c : b.sum.compareTo(a.sum);
            });
          }
          final alert = ctx.dark
              ? const Color(0xffffa381)
              : const Color(0xffb23e0b);
          final over = !hidden && prices.missing == 0 && b.over;
          String money(int n) => hidden ? '••••' : book.displayUnits(n);
          String priced(int n) => hidden
              ? '••••'
              : en && prices.missing > 0
              ? 'Unpriced'
              : prices.describe(money(n));
          final dates = MaterialLocalizations.of(ctx);
          final duration = en
              ? '${dates.formatShortDate(dateAt(span.start))} – ${dates.formatShortDate(dateAt(span.end))}'
              : span.label;
          final title = weekly
              ? (en ? 'Weekly budget' : '本周预算')
              : (en ? 'Monthly budget' : '本月预算');
          final result = over ? (en ? 'Over' : '超出') : (en ? 'Left' : '剩余');
          final actual = hidden || prices.missing > 0
              ? priced(b.spent)
              : '$result  ${priced(b.left.abs())}';
          final plot =
              !hidden && prices.missing == 0 && b.enabled && rows.isNotEmpty;
          final points = <_BalancePoint>[
            if (plot) ...[
              (day: span.start - 1, balance: limit),
              for (int d = span.start; d <= math.min(span.end, 0); d++)
                (day: d, balance: limit - posted.total(span.start, d, 0)),
            ],
          ];
          final firstOver = points.where((p) => p.balance < 0).firstOrNull?.day;
          final peak = plot
              ? points
                    .skip(1)
                    .fold<int?>(
                      null,
                      (day, p) =>
                          day == null ||
                              posted.total(p.day, p.day, 0) >
                                  posted.total(day, day, 0)
                          ? p.day
                          : day,
                    )
              : null;
          final highlight = firstOver ?? peak;
          final detail = highlight == null
              ? const <Entry>[]
              : rows.where((e) => e.day == highlight).toList();
          final when = highlight == null
              ? ''
              : en
              ? dates.formatShortDate(dateAt(highlight))
              : shortDate(dateAt(highlight));
          final dayLabel = firstOver == null
              ? ''
              : en
              ? 'Day '
              : '当日 ';
          final why = firstOver != null
              ? (en ? 'First over budget' : '首次超支')
              : (en ? 'Highest spending' : '单日最高');
          final switchable =
              book.inBase(book.weekBudget) > 0 && book.inBase(book.budget) > 0;
          return SizedBox(
            height: switchable
                ? math.min(810.0, MediaQuery.sizeOf(ctx).height * .85)
                : null,
            child: Column(
              key: const Key('budget-detail'),
              mainAxisSize: MainAxisSize.min,
              children: [
                const _ReceiptGrip(dismissible: true),
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 0, 12, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: type(20, color: ctx.text, weight: strong),
                            ),
                            Text(
                              duration,
                              style: type(13, color: ctx.secondary),
                            ),
                          ],
                        ),
                      ),
                      if (switchable)
                        SizedBox(
                          width: 100,
                          child: _Segments(
                            en ? const ['W', 'M'] : const ['周', '月'],
                            weekly ? 0 : 1,
                            (i) {
                              if ((i == 0) == weekly) return;
                              tick();
                              setPreference(
                                BudgetCycle.preference,
                                i == 0 ? 'week' : 'month',
                              );
                              refresh(() {});
                            },
                            height: 32,
                            touchHeight: 48,
                            reduce: reduce,
                            key: const Key('budget-focus'),
                          ),
                        ),
                      ActionIcon(
                        Icons.edit_outlined,
                        en ? 'Edit budget' : '调整预算',
                        () => Navigator.pop(ctx, true),
                        key: const Key('budget-adjust'),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: ListView.builder(
                    key: ValueKey(weekly),
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(22, 2, 22, 24),
                    itemCount: math.max(1, groups.length) + 1,
                    itemBuilder: (ctx, i) {
                      if (i == 0) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: CustomPaint(
                            painter: _BudgetPaper(ctx.dark, over),
                            child: Padding(
                              padding: EdgeInsets.fromLTRB(
                                18,
                                16,
                                18,
                                detail.isEmpty ? 16 : 3,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  fitText(
                                    actual,
                                    type(
                                      27,
                                      color: over ? alert : ctx.text,
                                      weight: strong,
                                    ),
                                    alignment: Alignment.centerLeft,
                                  ),
                                  const SizedBox(height: 4),
                                  fitText(
                                    '${en ? 'Spent' : '已用'} ${priced(b.spent)}  /  ${money(limit)}',
                                    type(14, color: ctx.secondary),
                                    alignment: Alignment.centerLeft,
                                  ),
                                  if (plot) ...[
                                    const SizedBox(height: 13),
                                    _BalanceTrail(
                                      points,
                                      span,
                                      alert,
                                      key: const Key('budget-trace'),
                                      highlight: highlight,
                                      reduce: reduce,
                                      label: '$duration  $actual  $when $why',
                                    ),
                                  ],
                                  if (detail.isNotEmpty)
                                    Semantics(
                                      button: true,
                                      child: GestureDetector(
                                        key: const Key('budget-day'),
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () => browse(when, detail),
                                        child: ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            minHeight: 48,
                                          ),
                                          child: Row(
                                            children: [
                                              Icon(
                                                firstOver == null
                                                    ? Icons.trending_up_rounded
                                                    : Icons.south_east_rounded,
                                                color: firstOver == null
                                                    ? ctx.link
                                                    : alert,
                                                size: 18,
                                              ),
                                              const SizedBox(width: 6),
                                              Expanded(
                                                flex: 3,
                                                child: fitText(
                                                  '$when  $why',
                                                  type(
                                                    13.5,
                                                    color: ctx.text,
                                                    weight: semibold,
                                                  ),
                                                  alignment:
                                                      Alignment.centerLeft,
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              Expanded(
                                                flex: 2,
                                                child: fitText(
                                                  '$dayLabel${priced(posted.total(highlight!, highlight, 0))}',
                                                  type(
                                                    14,
                                                    color: ctx.text,
                                                    weight: semibold,
                                                  ),
                                                  alignment:
                                                      Alignment.centerRight,
                                                ),
                                              ),
                                              Icon(
                                                Icons.chevron_right_rounded,
                                                color: ctx.secondary,
                                                size: 17,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }
                      if (groups.isEmpty) {
                        return emptyMessage(en ? 'No spending' : '暂无支出');
                      }
                      final group = groups[i - 1];
                      final root = roots[group.label];
                      final label =
                          root?.name ?? book.rootLabel(group.rows.first);
                      final cap = capFor(group);
                      final missing = group.rows.any(book.missingPosted);
                      final estimate = group.rows.any(book.estimatesPosted);
                      final show = !hidden && !missing;
                      final categoryOver = show && cap > 0 && group.sum > cap;
                      final amount = hidden
                          ? '••••'
                          : missing
                          ? (en ? 'Unpriced' : '待折合')
                          : '${estimate ? '≈' : ''}${money(group.sum)}';
                      return Semantics(
                        button: true,
                        child: GestureDetector(
                          key: Key('budget-group-${i - 1}'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () => browse(label, group.rows),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Row(
                              children: [
                                if (root != null)
                                  _CategoryMark(root, 36)
                                else
                                  _EntryIcon(book, group.rows.first, size: 36),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            flex: 2,
                                            child: fitText(
                                              ctx.uiLabel(label),
                                              type(
                                                16,
                                                weight: semibold,
                                                color: ctx.text,
                                              ),
                                              alignment: Alignment.centerLeft,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            flex: 3,
                                            child: fitText(
                                              amount,
                                              type(
                                                15,
                                                weight: semibold,
                                                color: categoryOver
                                                    ? alert
                                                    : ctx.text,
                                              ),
                                              alignment: Alignment.centerRight,
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (show && cap > 0) ...[
                                        const SizedBox(height: 4),
                                        fitText(
                                          categoryOver
                                              ? '${en ? 'Over' : '超出'} ${money(group.sum - cap)}'
                                              : '${en ? 'Limit' : '预算'} ${money(cap)}',
                                          type(
                                            13,
                                            color: categoryOver
                                                ? alert
                                                : ctx.secondary,
                                          ),
                                          alignment: Alignment.centerRight,
                                        ),
                                      ],
                                      if (show && group.sum > 0) ...[
                                        const SizedBox(height: 7),
                                        CustomPaint(
                                          size: const Size(double.infinity, 5),
                                          painter: _BudgetLine(
                                            group.sum /
                                                (cap > 0 ? cap : maxPaid),
                                            ctx.dark,
                                            root == null
                                                ? ctx.link
                                                : _classicCategoryColor(root),
                                            alert,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  color: ctx.secondary,
                                  size: 18,
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        }),
      ),
    );
    if (edit == true && mounted) {
      await _classicBudget(weekly: weeklyFocus, focus: true);
    }
  }
}
