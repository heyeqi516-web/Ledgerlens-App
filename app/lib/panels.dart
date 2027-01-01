part of 'main.dart';

extension _Panels on _OverviewState {
  Future<T?> panel<T>(String title, WidgetBuilder build, {bool full = false}) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      sheetAnimationStyle: reduce ? AnimationStyle.noAnimation : null,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * .84,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 13),
                const _Grip(),
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.only(left: 22, right: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: fitText(
                          title,
                          type(21, weight: strong),
                          alignment: Alignment.centerLeft,
                        ),
                      ),
                      ActionIcon(
                        Icons.close_rounded,
                        '关闭',
                        () => Navigator.pop(ctx),
                        size: 21,
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: full
                      ? watchPrivacy(build)
                      : SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(21, 10, 21, 25),
                          child: watchPrivacy(build),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> pickMonth() async {
    int year = month.year;
    final value = await panel<DateTime>(
      '汇总月份',
      (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  onPressed: year > 1900 ? () => refresh(() => year--) : null,
                  icon: const Icon(Icons.chevron_left),
                ),
                Text('$year 年', style: type(17, weight: strong)),
                IconButton(
                  onPressed: year < 2199 ? () => refresh(() => year++) : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            _YearChoices(
              year: year,
              selected: month,
              pick: (v) => Navigator.pop(ctx, v),
            ),
            const SizedBox(height: 14),
            _Button(
              studio && book.statementDay != 1 ? '本期' : '本月',
              () => Navigator.pop(ctx, presentMonth),
              fill: true,
            ),
          ],
        ),
      ),
    );
    if (value != null) change(() => month = value);
  }

  Future<void> budget() async {
    if (classic) {
      await _classicBudget();
      return;
    }
    final n = await budgetInput(
      '每月预算',
      initial: book.budget == 0 ? null : book.budget,
      clear: book.budget != 0,
    );
    if (n != null) mutate(() => book.budget = n);
  }

  Future<void> browse(String title, Entries rows) async {
    final choice = await panel<Entry>(
      title,
      (ctx) => rows.isEmpty
          ? emptyMessage('没有记录')
          : ListView.builder(
              shrinkWrap: true,
              itemCount: rows.length,
              itemBuilder: (ctx, i) =>
                  row(rows[i], () => Navigator.pop(ctx, rows[i])),
            ),
      full: true,
    );
    if (choice != null && mounted) await detail(choice);
  }

  Future<void> detail(Entry e) async {
    if (studio) dismissMessage();
    if (e.link.startsWith('fee:')) {
      final transfer = book.records[e.link.substring(4)];
      if (transfer != null && transfer.transfer) {
        await detail(transfer);
        return;
      }
    }
    if (e.planned) {
      await plannedDetail(e);
      return;
    }
    if (e.link.startsWith('settle:') ||
        e.link.startsWith('advance:') ||
        e.link.startsWith('lend:')) {
      if (book.card(e.link.split(':')[1]) case final a?) {
        await settlementDetail(e, a);
        return;
      }
    }
    if (classic || e.isRefund || book.hasRefunds(e)) {
      await receipt(e);
      return;
    }
    final action = await panel<String>(
      '账目详情',
      (ctx) => Column(
        children: [
          const SizedBox(height: 10),
          SizedBox(
            width: 199,
            height: 199 * 256 / 176,
            child: _Face(day: e.day, items: [e], hidden: hidden),
          ),
          const SizedBox(height: 24),
          Text(
            '${book.labelOf(e)}   ·   ${book.nameOf(e.account)}',
            style: type(15, color: ctx.secondary),
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              for (final action in [
                if (!e.correction) ...['再记一笔', '编辑'],
                '删除',
              ])
                Expanded(
                  child: TextButton(
                    onPressed: () => Navigator.pop(ctx, action),
                    child: fitText(
                      action,
                      type(15, color: action == '删除' ? ctx.accent : ctx.text),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 15),
          _Section([
            if (book.feeOf(e) case final fee?)
              _Option('手续费', null, value: visibleCash(fee.raw, fee.unit)),
            _Option('金额', null, value: e.amount(hidden)),
            _Option('时间', null, value: '${stamp(dateAt(e.day))}  ${e.time}'),
            _Option(
              e.transfer ? '转出' : '账户',
              null,
              value: book.nameOf(e.account),
            ),
            if (e.transfer) _Option('转入', null, value: book.nameOf(e.to)),
            if (e.transfer)
              _Option(
                '到账',
                null,
                value: hidden ? '••••' : cash(e.received, e.targetUnit),
              ),
            if (!hidden && e.transfer && e.unit != e.targetUnit)
              _Option(
                '成交汇率',
                null,
                value:
                    '1 ${e.unit} ≈ ${(e.received / e.raw * math.pow(10, places(e.unit) - places(e.targetUnit))).toStringAsPrecision(7)} ${e.targetUnit}',
              ),
            if (e.unit != 'CNY' && !hidden)
              _Option(
                '入账折合',
                null,
                value: e.fen == 0 ? '未折合' : cash(e.fen, 'CNY'),
              ),
            if (e.occurrence.isNotEmpty)
              _Option('计划日期', null, value: e.occurrence.split('@').last),
            if (e.note.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(15),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(e.note, style: type(15, height: 1.5)),
                ),
              ),
          ]),
          if (e.flow == Flow.expense &&
              e.account.isNotEmpty &&
              e.occurrence.isEmpty)
            _Button(
              '标为垫付',
              () => Navigator.pop(ctx, '垫付'),
              fill: true,
              icon: Icons.receipt_outlined,
            ),
        ],
      ),
    );
    if (action == null || !mounted) return;
    switch (action) {
      case '垫付':
        await newDebt(advance: e);
      case '编辑':
        await edit(original: e);
      case '再记一笔':
        await edit(template: e);
      case '删除':
        final ok = await confirmAction(
          '删除这笔记录？',
          '${e.title}  ${e.amount(hidden)}${e.planned || e.account.isEmpty ? "" : "\n将同时撤回对应的账户变动。"}',
          action: '删除',
          danger: true,
        );
        if (ok == true && mounted) {
          late Entries removed;
          change(() => removed = book.withdraw(e));
          notice(
            e.occurrence.isEmpty ? '记录已删除' : '已撤回这期入账',
            undo: () => change(() => book.reinstate(removed)),
          );
        }
    }
  }
}
