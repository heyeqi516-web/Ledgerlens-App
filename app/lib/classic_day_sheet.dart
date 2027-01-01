part of 'main.dart';

extension _ClassicDaySheet on _OverviewState {
  Future<void> dayLedger(int d) async {
    if (studio) dismissMessage();
    final date = dateAt(d);
    final stampLabel =
        '${shortDate(date)}  ${week(date)}${d == 0 ? ' · 今天' : ''}';
    final originalBook = book;
    Future<void> present(Entry selected) async {
      if (!mounted || !identical(originalBook, book)) return;
      if (!selected.planned) {
        final entry = book.records[selected.id];
        if (entry != null) await detail(entry);
        return;
      }
      final plan = book.plans[selected.id];
      if (plan == null) return;
      final item = book.occurrences(plan, d, d).firstOrNull;
      if (item != null) await plannedDetail(item);
    }

    var opening = !reduce;
    final selected = await showModalBottomSheet<Entry>(
      routeSettings: const RouteSettings(name: 'day-ledger'),
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      sheetAnimationStyle: reduce ? AnimationStyle.noAnimation : null,
      showDragHandle: false,
      backgroundColor: context.sheet,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
      builder: (sheet) => watchLedger((ctx) {
        // inspect() already looked up this complete bucket. Reuse its
        // projection without forcing a roll to exist on calendar-only paths.
        // Stale, out-of-range and very dense rolls query full details.
        final cached = _roll;
        final rows = cached != null && identical(cached.book, book)
            ? cached.items(d)
            : _ticketItems(book, d);
        int posted = 0, unpriced = 0;
        bool estimated = false, refunded = false;
        final expenses = FenTotal(), income = FenTotal();
        final groups = <Flow, Entries>{};
        for (final e in rows) {
          if (e.planned) {
            (groups[e.intent] ??= <Entry>[]).add(e);
            continue;
          }
          posted++;
          if (e.isRefund) refunded = true;
          if (e.flow == Flow.expense) expenses.add(e, reporting: book);
          if (e.flow == Flow.income) income.add(e, reporting: book);
          if (!hidden && e.counts && book.missingPosted(e)) unpriced++;
          if (!hidden && e.counts && book.estimatesPosted(e)) estimated = true;
        }
        final paid = expenses.value, earned = income.value;
        final pending = rows.length - posted;
        final mixed = posted > 0 && pending > 0;
        final scheduledOnly = posted == 0 && pending > 0;
        String value(int n) => hidden ? '••••' : book.displayUnits(n);
        final totals = [
          if (paid != 0 || refunded)
            '${refunded ? '净支出' : '支出'} ${value(paid)}',
          if (earned > 0) '收入 ${value(earned)}',
        ];
        final summary = [
          if (mixed) '已记账 $posted 笔' else if (!scheduledOnly) '$posted 笔',
          if (pending > 0) '待记账 $pending 笔',
          if (!mixed) ...totals,
          if (unpriced > 0) '$unpriced 笔未折合',
          if (estimated) '部分旧账按现价估算',
        ].join(' · ');

        Widget heading() => Padding(
          padding: const EdgeInsets.fromLTRB(22, 5, 22, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              fitText(
                stampLabel,
                type(19, weight: strong),
                alignment: Alignment.centerLeft,
              ),
              const SizedBox(height: 6),
              Text(
                summary,
                key: const Key('day-count'),
                style: type(13.5, color: ctx.secondary),
              ),
              if (mixed && totals.isNotEmpty) ...[
                const SizedBox(height: 5),
                Text(totals.join(' · '), style: type(14, weight: semibold)),
              ],
            ],
          ),
        );
        Widget section(String name) => Padding(
          padding: const EdgeInsets.fromLTRB(22, 10, 20, 3),
          child: Text(
            ctx.uiLabel(name),
            style: type(14, weight: strong, color: ctx.secondary),
          ),
        );
        Widget row(Entry item) => Padding(
          key: ValueKey('day-item-${item.id}'),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _Voucher(
            item: item,
            owner: book,
            hide: hidden,
            reduce: reduce,
            tick: tick,
            spokenDate: item.planned ? stampLabel : null,
            open: () async {
              if (!ctx.mounted || ModalRoute.of(ctx)?.isCurrent == false) {
                return;
              }
              // G preserves the source list and its scroll position while
              // Classic returns directly from the receipt to its day.
              if (studio) {
                await present(item);
                return;
              }
              Navigator.pop(ctx, item);
            },
          ),
        );

        // Most days only contain posted rows. Keep their list in place so
        // opening a long day's drawer doesn't duplicate the whole bucket.
        final lines = pending == 0
            ? rows
            : <Object>[
                if (mixed) ...['已记账', ...rows.where((e) => !e.planned)],
                for (final (intent, label) in const [
                  (Flow.expense, '周期账单'),
                  (Flow.income, '待收账单'),
                  (Flow.transfer, '待转账'),
                ])
                  if (groups[intent] case final entries?) ...[
                    label,
                    ...entries,
                  ],
              ];
        // Lay out the header and exact bottom sheet size immediately. For
        // long lists, mount the visible rows in pairs as the sheet enters,
        // before its lower edge is exposed. Scrolling and edits stay live.
        if (opening) {
          WidgetsBinding.instance.addPostFrameCallback((_) => opening = false);
        }
        Widget lineAt(int index) {
          if (index == 0) return heading();
          final line = lines[index - 1];
          if (line is! Entry) return section(line as String);
          return _IncomingSlip(
            key: ObjectKey(line),
            frames: opening && lines.length > 4
                ? math.min(4, (index + 1) ~/ 2)
                : 0,
            child: row(line),
          );
        }

        final allowEntry = studio || !scheduledOnly;
        final padding = EdgeInsets.only(bottom: allowEntry ? 12 : 30);
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * .89,
            ),
            child: Column(
              key: const Key('day-sheet'),
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  button: true,
                  label: '关闭',
                  child: GestureDetector(
                    key: const Key('day-close'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      if (ModalRoute.of(ctx)?.isCurrent == true) {
                        Navigator.pop(ctx);
                      }
                    },
                    child: const SizedBox.square(
                      dimension: 48,
                      child: _ReceiptGrip(),
                    ),
                  ),
                ),
                Flexible(
                  // Most receipts fit the screen. A short column needs no
                  // shrink-wrapping sliver, keep-alive wrappers or extra
                  // prefetch. Keep longer days lazy, one voucher ahead.
                  child: lines.length <= 4
                      ? SingleChildScrollView(
                          padding: padding,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (int i = 0; i <= lines.length; i++)
                                IndexedSemantics(
                                  index: i,
                                  child: RepaintBoundary(child: lineAt(i)),
                                ),
                            ],
                          ),
                        )
                      : ListView.builder(
                          shrinkWrap: true,
                          addAutomaticKeepAlives: false,
                          scrollCacheExtent: const ScrollCacheExtent.pixels(96),
                          padding: padding,
                          itemCount: lines.length + 1,
                          itemBuilder: (_, i) => lineAt(i),
                        ),
                ),
                if (allowEntry)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
                    child: _Button(
                      '记一笔',
                      () async {
                        if (ModalRoute.of(ctx)?.isCurrent == false) return;
                        if (!studio) Navigator.pop(ctx);
                        await edit(date: d);
                      },
                      fill: true,
                      primary: true,
                      icon: Icons.add_rounded,
                    ),
                  ),
              ],
            ),
          ),
        );
      }),
    );
    if (selected != null) await present(selected);
  }
}
