part of 'main.dart';

(Color, IconData) _loanLook(Account card) {
  if (card.type == AccountType.advance) {
    return (const Color(0xff0a949b), Icons.receipt_long_outlined);
  }
  if (card.type == AccountType.loan) {
    return (const Color(0xffca8512), Icons.person_outline_rounded);
  }
  if (card.type == AccountType.debt) {
    return (const Color(0xffe37320), Icons.person_outline_rounded);
  }
  if (card.id == 'huabei' ||
      card.name.contains('花呗') ||
      card.name.contains('白条')) {
    return (const Color(0xff1671e5), Icons.account_balance_wallet_outlined);
  }
  if (card.type == AccountType.installment) {
    return (const Color(0xff159da6), Icons.account_balance_outlined);
  }
  return (const Color(0xffcb4450), Icons.credit_card_outlined);
}

String _loanType(Account c) => switch (c.type) {
  AccountType.installment
      when c.id == 'huabei' || c.name.contains('花呗') || c.name.contains('白条') =>
    '花呗白条',
  AccountType.installment => '贷款分期',
  AccountType.advance => '替人垫付',
  AccountType.debt => '向别人借的',
  AccountType.loan => '借给别人',
  _ => c.type.label,
};

class _PayProgress extends StatelessWidget {
  const _PayProgress(this.amount, this.limit, this.tint, {this.height = 4});
  final int amount, limit;
  final Color tint;
  final double height;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(5),
    child: Container(
      color: context.text.withValues(alpha: .091),
      height: height,
      child: Align(
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: limit > 0 ? unit(amount / limit) : 0,
          heightFactor: 1,
          child: ColoredBox(color: tint),
        ),
      ),
    ),
  );
}

Widget _loanArt(
  BuildContext ctx,
  String name,
  (Color, IconData) look,
  double size,
) {
  final fallback = _ReceiptEmblem(look, size: size);
  return autoMark(ctx, name, size, fallback) ?? fallback;
}

extension _LoanDesk on _OverviewState {
  Widget _debtMark(
    BuildContext ctx,
    String Function() name,
    (Color, IconData) look,
    String image,
    ValueChanged<String> onChanged, {
    double size = 76,
  }) => draftMarkEditor(
    ctx,
    key: const Key('debt-mark'),
    label: '更换往来图标',
    query: name,
    image: image,
    size: size,
    onChanged: onChanged,
    fallback: _loanArt(ctx, name().trim(), look, size),
  );

  String? _availableCredit(Account c) {
    if (hidden || c.limit <= 0) return null;
    return '可用 ${_conciseCash(c.limit + book.balance(c.id), c.unit)}';
  }

  String _nextPayment(
    Account c,
    Entry? due, {
    bool relative = false,
    bool compact = false,
  }) {
    final pay = c.type.claim ? '收' : '还';
    if (book.outstanding(c) == 0) {
      final activity = book.principalActivity(c);
      if (activity.writtenOff > 0) {
        return activity.paid == 0 ? '已核销' : '已结清 · 部分核销';
      }
      if (activity.paid < activity.total) return '已结清';
      return c.type.claim ? '已收回' : '已还清';
    }
    if (due == null) {
      if (book.paymentPlan(c)?.paused == true) return '计划已暂停';
      if (!c.type.receivableOrDebt && c.type.debtLike) {
        final date = c.dueDay > 0 ? nextCardDue(c.dueDay) : null;
        return [
          date == null ? '未设还款日' : '${shortDate(date)}还款',
          if (date != null && relative) _when(dayOffset(date)),
          if (!compact) ?_availableCredit(c),
        ].join(' · ');
      }
      if (c.dueDay > 0) return '每月 ${c.dueDay} 日$pay款';
      return c.type.claim ? '等待对方还款' : '暂未约定还款日';
    }
    if (due.repeat == Repeat.once) {
      final verb = c.type.claim ? '收回' : '还清';
      if (compact) {
        if (due.day.abs() >= 365) return '${_longDay(due.day)}$verb';
        return '${_shortDay(due.day)}$verb · ${_when(due.day)}';
      }
      return '约定 ${_longDay(due.day)}$verb${relative ? ' · ${_when(due.day)}' : ''}';
    }
    final amount = hidden ? '••••' : _conciseCash(due.raw, c.unit);
    return '${_shortDay(due.day)}$pay $amount${relative && (!compact || due.day <= 0) ? '  ·  ${_when(due.day)}' : ''}';
  }

  Entry? _firstPayment(Account c) {
    final p = book.paymentPlan(c);
    return p == null ? null : book.nextDue(p);
  }

  Future<void> _loanPage({required bool claims}) async {
    await surface<void>(
      (context) => StatefulBuilder(
        builder: (ctx, redraw) {
          void update() {
            if (ctx.mounted) redraw(() {});
          }

          Future<void> create() async {
            await newDebt();
            update();
          }

          final all = book.obligations;
          final debts = all
              .where(
                (c) =>
                    !c.type.claim &&
                    c.type.receivableOrDebt &&
                    book.outstanding(c) > 0,
              )
              .toList();
          final credit = all
              .where((c) => !c.type.receivableOrDebt && book.outstanding(c) > 0)
              .toList();
          final pending = all
              .where((c) => c.type.claim && book.outstanding(c) > 0)
              .toList();
          final done = all
              .where((c) => c.type.receivableOrDebt && book.outstanding(c) == 0)
              .toList();
          final rates = <String>{};
          int converted(Account c, int raw) {
            final n = book.convert(raw, c.unit);
            if (n == null) rates.add(c.unit);
            return n ?? 0;
          }

          int sum(List<Account> list) => list.fold<int>(
            0,
            (n, c) => n + converted(c, book.outstanding(c)),
          );
          final principal = debts.fold<int>(
            0,
            (n, c) => n + converted(c, book.principalActivity(c).total),
          );
          final paid = debts.fold<int>(
            0,
            (n, c) => n + converted(c, book.principalActivity(c).paid),
          );
          final remaining = sum(debts),
              creditLeft = sum(credit),
              owed = sum(pending);
          final proportion = principal > 0
              ? (paid * 100 / principal).round()
              : 0;
          final upcoming = [
            for (final c in [...debts, ...credit])
              if (_firstPayment(c) case final due?) (c, due),
          ]..sort((a, b) => a.$2.day.compareTo(b.$2.day));
          String value(int amount) =>
              hidden ? '••••' : book.showTotal(amount, compact: true);
          Widget reminder() {
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: create,
              child: _BillBlock([
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: ctx.positive.withValues(alpha: .1),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        Icons.receipt_long_outlined,
                        color: Color(0xff138c97),
                      ),
                    ),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('记一笔应收', style: type(16, weight: strong)),
                          const SizedBox(height: 5),
                          Text(
                            '借出、垫付或待报销',
                            style: type(13, height: 1.46, color: ctx.secondary),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.add_rounded, color: ctx.secondary, size: 21),
                  ],
                ),
              ], padding: const EdgeInsets.all(16)),
            );
          }

          return _BillPage(
            [
              _BillBlock([
                Padding(
                  padding: const EdgeInsets.fromLTRB(2, 17, 2, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('待还总额', style: type(14, color: ctx.secondary)),
                      const SizedBox(height: 4),
                      Amount(
                        book.inBase(remaining + creditLeft),
                        unit: book.base,
                        size: 33,
                        hidden: hidden,
                        align: Alignment.centerLeft,
                      ),
                      const SizedBox(height: 5),
                      fitText(
                        '${debts.length} 笔欠款 ${value(remaining)}  ·  ${credit.length} 张信用卡 ${value(creditLeft)}',
                        type(13, color: ctx.secondary),
                      ),
                      if (principal > 0 && !hidden) ...[
                        const SizedBox(height: 14),
                        _PayProgress(paid, principal, ctx.positive, height: 6),
                        const SizedBox(height: 7),
                        fitText(
                          '已还 ${value(paid)} / ${value(principal)} · $proportion%',
                          type(12.5, color: ctx.secondary),
                        ),
                      ],
                      if (rates.isNotEmpty)
                        Text(
                          '${rates.join('、')} 未折合',
                          style: type(12, color: ctx.accent),
                        ),
                    ],
                  ),
                ),
                if (upcoming.isNotEmpty)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () async {
                      await debtDetail(upcoming.first.$1);
                      update();
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      child: Row(
                        children: [
                          Icon(
                            Icons.event_outlined,
                            color: ctx.secondary,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: fitText(
                              '${upcoming.first.$1.name}  ·  ${_nextPayment(upcoming.first.$1, upcoming.first.$2)}',
                              type(13.5, weight: semibold),
                              alignment: Alignment.centerLeft,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ]),
              if (claims && pending.isEmpty ||
                  pending.isEmpty && debts.isEmpty && credit.isEmpty) ...[
                const SizedBox(height: 18),
                reminder(),
              ],
              for (final (name, list) in [
                if (claims) ('别人欠我', pending),
                ('待还款', debts),
                ('信用卡', credit),
                if (!claims) ('别人欠我', pending),
                ('已结清', done),
              ])
                if (list.isNotEmpty) ...[
                  _BillHeading(
                    name,
                    '${list.length} ${name == '信用卡' ? '张' : '笔'}${name == '别人欠我' ? '  ·  ${value(owed)}' : ''}',
                  ),
                  for (final a in list) debtRow(a, after: update),
                ],
            ],
            title: '欠款',
            tint: ctx.dark ? const Color(0xff17151a) : const Color(0xfff3e5dc),
            add: create,
          );
        },
      ),
      routeName: 'loans',
    );
  }

  Future<int?> _loanKind() async {
    Future<int?> choices(
      String title,
      List<(int, String, String, IconData, Color)> items,
    ) {
      return receiptPanel<int>(
        (context) => SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 9),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const _ReceiptGrip(),
                Text(title, style: type(18, weight: strong)),
                const SizedBox(height: 10),
                for (final (id, label, note, icon, color) in items)
                  GestureDetector(
                    onTap: () => Navigator.pop(context, id),
                    behavior: HitTestBehavior.opaque,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 11,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: .14),
                              borderRadius: BorderRadius.circular(13),
                            ),
                            child: Icon(icon, color: color, size: 23),
                          ),
                          const SizedBox(width: 13),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(label, style: type(16, weight: strong)),
                                const SizedBox(height: 4),
                                Text(
                                  note,
                                  style: type(13, color: context.secondary),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 19,
                            color: context.secondary,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    final id = await choices('记一笔', const [
      (
        0,
        '我欠别人的',
        '信用卡、贷款、找人借的钱',
        Icons.request_quote_outlined,
        Color(0xffd98644),
      ),
      (2, '借给别人', '钱从账户里借出去', Icons.outbound_outlined, Color(0xffca8b24)),
      (3, '以前借出的', '记账之前借的，账户不动', Icons.history_rounded, Color(0xffca8b24)),
      (
        4,
        '替别人垫付的',
        '挑一笔支出，等对方报销',
        Icons.receipt_long_outlined,
        Color(0xff159ca4),
      ),
    ]);
    if (id != 0 || !mounted) return id;
    return choices('我欠别人的', const [
      (5, '信用卡', '设置额度和还款日', Icons.credit_card_outlined, Color(0xffc8414c)),
      (
        6,
        '花呗白条',
        '登记已有的消费分期',
        Icons.account_balance_wallet_outlined,
        Color(0xff287af3),
      ),
      (
        7,
        '贷款分期',
        '房贷、车贷或其他贷款',
        Icons.account_balance_outlined,
        Color(0xff159aa6),
      ),
      (1, '借入一笔', '钱转入收款账户', Icons.south_west_rounded, Color(0xffcf8122)),
      (
        0,
        '已有欠款',
        '只登记剩余本金，账户不动',
        Icons.person_outline_rounded,
        Color(0xffde7433),
      ),
    ]);
  }

  Future<Entry?> _advancePicker() {
    // Read posted rows only. Future occurrences and non-expense transfer
    // counterparts must never be offered as receipts.
    final receipts = [
      for (int day = 0; day > -90; day--)
        ...book.postedOn(day).where(book.canAdvance),
    ];
    return receiptPanel<Entry>(
      (ctx) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(ctx).height * .875,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const _ReceiptGrip(dismissible: true),
            Text('挑一笔替别人付的', style: type(18.5, weight: strong)),
            const SizedBox(height: 5),
            Text('最近 90 天的支出', style: type(13, color: ctx.secondary)),
            const SizedBox(height: 12),
            if (receipts.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 36),
                child: Text('没有可垫付的支出', style: type(15, color: ctx.secondary)),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 10),
                  itemCount: receipts.length,
                  itemBuilder: (ctx, i) {
                    final e = receipts[i];
                    final day = e.day >= -1 ? _when(e.day) : _shortDay(e.day);
                    final payer = book.card(e.account)?.name ?? '';
                    return Semantics(
                      button: true,
                      child: InkWell(
                        key: ValueKey('advance-${e.id}'),
                        onTap: () {
                          if (ModalRoute.isCurrentOf(ctx) == true) {
                            Navigator.pop(ctx, e);
                          }
                        },
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 60),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 7,
                          ),
                          child: Row(
                            children: [
                              _EntryIcon(book, e, size: 37),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      e.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: type(15.5, weight: semibold),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      '$day ${e.time} · $payer',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: type(12.5, color: ctx.secondary),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: MediaQuery.sizeOf(ctx).width * .35,
                                ),
                                child: fitText(
                                  visibleCash(e.raw, e.unit),
                                  type(15.5, weight: semibold),
                                  alignment: Alignment.centerRight,
                                ),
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
      ),
    );
  }

  Future<void> _markAdvance(Entry original) async {
    if (!book.canAdvance(original)) {
      notice('这笔支出已变更，请重新选择');
      return;
    }
    final code = original.unit;
    int amount = original.raw;
    String name = '', art = '';
    String? error;
    final made = await receiptPanel<Account>(
      (context) => StatefulBuilder(
        builder: (ctx, redraw) {
          Future<void> editAmount() async {
            FocusScope.of(ctx).unfocus();
            final n = await _billAmount(code, amount, label: '要报销多少（不超过这笔本身）');
            if (n == null || !ctx.mounted) return;
            redraw(() {
              amount = n;
              error = n > original.raw ? '垫付不能超过这笔支出' : null;
            });
          }

          void save() {
            if (ModalRoute.isCurrentOf(ctx) != true) return;
            FocusScope.of(ctx).unfocus();
            try {
              late Account claim;
              change(() {
                claim = book.openObligation(
                  name: name,
                  type: AccountType.advance,
                  emblem: art,
                  raw: amount,
                  unit: code,
                  day: original.day,
                  peer: book.card(original.account),
                  advance: original,
                );
              });
              tick();
              Navigator.pop(ctx, claim);
            } on FormatException catch (e) {
              redraw(() => error = e.message);
            }
          }

          final full = amount == original.raw;
          final label = type(13.5, weight: semibold, color: ctx.secondary);
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _ReceiptGrip(dismissible: true),
                Text(
                  '替别人垫付的',
                  textAlign: TextAlign.center,
                  style: type(18.5, weight: strong),
                ),
                const SizedBox(height: 5),
                fitText(
                  '${original.title} · ${visibleCash(original.raw, code)}',
                  type(13, color: ctx.secondary),
                ),
                const SizedBox(height: 20),
                Text('谁来报销', style: label),
                const SizedBox(height: 9),
                Row(
                  children: [
                    _debtMark(
                      ctx,
                      () => name,
                      _loanLook(
                        Account('', name, 0, type: AccountType.advance),
                      ),
                      art,
                      (value) => redraw(() => art = value),
                      size: 48,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: _BillField(
                        '姓名或用途',
                        (v) => name = v,
                        value: name,
                        key: const Key('debt-name'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Text('要报销多少', style: label),
                const SizedBox(height: 9),
                Semantics(
                  button: true,
                  child: GestureDetector(
                    key: const Key('debt-amount'),
                    behavior: HitTestBehavior.opaque,
                    onTap: editAmount,
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 52),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 15,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: mix(ctx.surface, ctx.text, .076),
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: fitText(
                              visibleCash(amount, code),
                              type(19, weight: strong),
                              alignment: Alignment.centerLeft,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            full ? '整笔' : '部分',
                            style: type(13, color: ctx.secondary),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: ctx.secondary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                if (error != null)
                  Text(error!, style: type(13, color: ctx.accent))
                else
                  Text(
                    full
                        ? '整笔待报销，不计个人支出，也不占预算。'
                        : '自付 ${visibleCash(original.raw - amount, code)} · ${original.budgetExpense ? "计入预算" : "不计预算"}',
                    style: type(13, color: ctx.secondary),
                  ),
                const SizedBox(height: 20),
                _BillChoice(
                  '标记待报销',
                  save,
                  active: true,
                  big: true,
                  dark: true,
                  key: const Key('debt-save'),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (made != null && mounted) await debtDetail(made);
  }

  Future<void> _newLoan({Entry? source}) async {
    final route = source != null ? 4 : await _loanKind();
    if (route == null || !mounted) return;
    if (route == 5) {
      await editAccount(preset: AccountType.credit);
      return;
    }
    if (route == 4) {
      final chosen = source ?? await _advancePicker();
      if (chosen != null && mounted) await _markAdvance(chosen);
      return;
    }
    final link = route == 1 || route == 2;
    final claim = route == 2 || route == 3;
    final heading = [
      '新增欠款',
      '借入一笔',
      '借给别人',
      '以前借出的',
      '标为垫付',
      '信用卡',
      '花呗白条',
      '贷款分期',
    ][route];
    final kind = switch (route) {
      2 || 3 => AccountType.loan,
      6 || 7 => AccountType.installment,
      _ => AccountType.debt,
    };
    String name = route == 6 ? '花呗' : '', note = '', code = book.base, art = '';
    int amount = 0, when = 0;
    Account? initial() => book.usable
        .where((a) => a.track && !a.type.debtLike && a.unit == code)
        .firstOrNull;
    Account? peer = link ? initial() : null;
    String? error;
    final made = await surface<Account>(
      (context) => StatefulBuilder(
        builder: (ctx, redraw) {
          final look = _loanLook(
            Account(route == 6 ? 'huabei' : '', name, 0, type: kind),
          );
          final explanation = link ? '本金在账户间转移，不计收入或支出。' : '只登记已有本金，不改变其他账户余额。';
          void update(VoidCallback fn) {
            if (ctx.mounted) {
              redraw(() {
                error = null;
                fn();
              });
            }
          }

          void save() {
            FocusScope.of(ctx).unfocus();
            if (link && peer == null) {
              redraw(() => error = '请选择账户');
              return;
            }
            try {
              late Account created;
              change(() {
                created = book.openObligation(
                  name: name,
                  type: kind,
                  emblem: art,
                  raw: amount,
                  unit: code,
                  day: when,
                  note: note,
                  peer: peer,
                );
                if (route == 6) {
                  created.style = 2;
                  created.icon = 5;
                }
              });
              tick();
              Navigator.pop(ctx, created);
            } on FormatException catch (e) {
              redraw(() => error = e.message);
            }
          }

          Future<void> editAmount() async {
            final n = await _billAmount(code, amount, label: '本金');
            if (n != null) update(() => amount = n);
          }

          return _BillPage(
            [
              Center(
                child: _debtMark(
                  ctx,
                  () => name,
                  look,
                  art,
                  (value) => update(() => art = value),
                ),
              ),
              const SizedBox(height: 14),
              _BillField(
                claim ? '对方姓名或用途' : '欠款名称',
                (v) => name = v,
                value: name,
                hero: true,
                key: const Key('debt-name'),
              ),
              const SizedBox(height: 7),
              GestureDetector(
                key: const Key('debt-amount'),
                behavior: HitTestBehavior.opaque,
                onTap: editAmount,
                child: Column(
                  children: [
                    Amount(amount, size: 42, unit: code, color: Colors.white),
                    const SizedBox(height: 5),
                    Text('点按修改金额', style: type(14, color: Colors.white70)),
                  ],
                ),
              ),
              const SizedBox(height: 26),
              _BillBlock(
                [
                  _BillLine('类型', heading),
                  _BillLine(
                    '币种',
                    code,
                    tap: () async {
                      final selected = await selectCurrency(current: code);
                      if (selected != null && selected != code) {
                        update(() {
                          code = selected;
                          amount = 0;
                          peer = link ? initial() : null;
                        });
                      }
                    },
                  ),
                  _BillLine(
                    '发生日期',
                    _longDay(when),
                    tap: () async {
                      final v = await chooseDay(
                        when,
                        clockTime(),
                        title: '发生日期',
                      );
                      if (v == null) return;
                      if (v.$1 > 0) {
                        if (ctx.mounted) redraw(() => error = '请选择今天或以前的日期');
                        return;
                      }
                      update(() => when = v.$1);
                    },
                  ),
                  if (link)
                    _BillLine(
                      claim ? '付款账户' : '入账账户',
                      peer?.name ?? '选择账户',
                      tap: () async {
                        final c = await moneyAccount(
                          code,
                          selected: peer?.id,
                          title: claim ? '付款账户' : '入账账户',
                        );
                        if (c != null) update(() => peer = c);
                      },
                    ),
                  _BillOptions(
                    '备注',
                    _BillField('选填', (v) => note = v, limit: 300),
                    narrow: true,
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      explanation,
                      style: type(12.5, color: ctx.secondary),
                    ),
                  ),
                ],
                padding: const EdgeInsets.fromLTRB(16, 5, 16, 18),
                rules: false,
              ),
              const SizedBox(height: 19),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    error!,
                    textAlign: TextAlign.center,
                    style: type(14, color: ctx.accent),
                  ),
                ),
              _BillChoice(
                '保存',
                save,
                active: true,
                big: true,
                key: const Key('debt-save'),
              ),
            ],
            title: heading,
            tint: look.$1,
          );
        },
      ),
    );
    if (made != null && mounted) await debtDetail(made);
  }
}

extension _LoanVouchers on _OverviewState {
  Widget _loanRow(Account c, {VoidCallback? after, Entry? transaction}) {
    final due = _firstPayment(c);
    final item = transaction;
    final activity = book.principalActivity(c);
    final total = activity.total;
    final remaining = book.outstanding(c);
    final amount = item?.raw ?? remaining;
    final credit = c.type.debtLike && !c.type.receivableOrDebt;
    final note = item == null
        ? _nextPayment(c, due, relative: true, compact: true)
        : '${_shortDay(item.day)} ${item.time}';
    final label = item == null
        ? c.name
        : '${book.nameOf(item.account)} → ${book.nameOf(item.to)}';
    final tag = item == null
        ? credit
              ? _availableCredit(c) ?? '${c.type.label}欠款'
              : '共 ${hidden ? '••••' : _conciseCash(total, c.unit)}'
        : item.settlementId != null
        ? c.type.claim
              ? '收回'
              : '还款'
        : item.link.startsWith('advance:')
        ? '垫付'
        : c.type.claim
        ? '借出'
        : '借入';
    final tone = _loanLook(c).$1;
    final accent = mix(tone, Colors.black, .18);
    final displayValue = visibleCash(amount, c.unit);
    // This view-only label supplies the same tear gesture and accessibility
    // semantics as posted vouchers. It is never inserted into the ledger.
    return _Voucher(
      key: Key(item == null ? 'loan-row-${c.id}' : 'loan-payment-${item.id}'),
      item:
          item ??
          Entry(
            0,
            '',
            c.name,
            remaining,
            Kind.train,
            account: c.id,
            unit: c.unit,
          ),
      hide: hidden,
      owner: book,
      reduce: reduce,
      tick: tick,
      accent: tone,
      semanticLabel: '$label，$note，$displayValue，$tag',
      open: () async {
        if (item == null) {
          await debtDetail(c);
        } else {
          await settlementDetail(item, c);
        }
        after?.call();
      },
      heading: Builder(
        builder: (ctx) => Row(
          children: [
            const SizedBox(width: 14),
            _AccountEmblem(c, 48),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    height: 22,
                    child: fitText(
                      label,
                      type(15.4, weight: semibold),
                      alignment: Alignment.centerLeft,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Flexible(
                    child: MediaQuery.withClampedTextScaling(
                      maxScaleFactor: 1.35,
                      child: Text(
                        note,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: type(12.5, color: ctx.secondary, height: 1.17),
                      ),
                    ),
                  ),
                  if (item == null && !credit && !hidden && total > 0) ...[
                    const SizedBox(height: 8),
                    _PayProgress(activity.paid, total, accent),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 15),
          ],
        ),
      ),
      trailing: Builder(
        builder: (ctx) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                height: 23,
                child: fitText(
                  displayValue,
                  type(18.8, weight: FontWeight.w800, spacing: -.35),
                ),
              ),
              const SizedBox(height: 5),
              SizedBox(
                height: 17,
                child: fitText(tag, type(12.5, color: ctx.secondary)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

extension _LoanDetailRoute on _OverviewState {
  Future<Account?> editLoanRecord(Account c) {
    var name = c.name, note = c.note, art = c.emblem;
    final claim = c.type.claim;
    final look = _loanLook(c);
    String? error;
    return surface<Account>(
      (_) => StatefulBuilder(
        builder: (ctx, redraw) {
          void save() {
            final title = name.trim();
            if (book.card(c.id) != c) {
              redraw(() => error = '这笔往来已变更，请重新打开');
              return;
            }
            if (title.isEmpty ||
                title.length > 48 ||
                book.accounts.any((a) => a != c && a.name == title)) {
              redraw(() => error = '请填写不重复的名称');
              return;
            }
            if (note.trim().length > 500) {
              redraw(() => error = '备注不能超过 500 字');
              return;
            }
            if (title != c.name || note.trim() != c.note || c.emblem != art) {
              // Posted receipts are historical. Only rename an automatically
              // titled pending plan, leaving custom labels and terms intact.
              final p = book.paymentPlan(c);
              final prefix = claim ? '收回 · ' : '还款 · ';
              try {
                book.validateEmblem(art, replacing: c);
                mutate(() {
                  if (p != null &&
                      title != c.name &&
                      p.title == '$prefix${c.name}') {
                    book.replace(p, p.copy(title: '$prefix$title'));
                  }
                  c.emblem = art;
                  c.name = title;
                  c.note = note.trim();
                });
              } on FormatException catch (e) {
                redraw(() => error = e.message);
                return;
              }
            }
            Navigator.pop(ctx, c);
          }

          return _BillPage(
            [
              Center(
                child: _debtMark(
                  ctx,
                  () => name,
                  look,
                  art,
                  (value) => redraw(() => art = value),
                ),
              ),
              const SizedBox(height: 14),
              _BillField(
                claim ? '对方姓名或用途' : '欠款名称',
                (v) => name = v,
                value: name,
                hero: true,
                key: const Key('debt-name'),
              ),
              const SizedBox(height: 24),
              _BillBlock([
                _BillLine('类型', _loanType(c)),
                _BillLine(
                  claim ? '待收' : '还剩',
                  visibleCash(book.outstanding(c), c.unit),
                ),
                _BillOptions(
                  '备注',
                  _BillField(
                    '选填',
                    (v) => note = v,
                    value: note,
                    limit: 500,
                    key: const Key('debt-note'),
                  ),
                  narrow: true,
                ),
              ]),
              const SizedBox(height: 20),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    error!,
                    textAlign: TextAlign.center,
                    style: type(14, color: ctx.accent),
                  ),
                ),
              _BillChoice(
                '保存',
                save,
                active: true,
                big: true,
                key: const Key('debt-save'),
              ),
            ],
            title: claim ? '编辑待收' : '编辑欠款',
            tint: look.$1,
          );
        },
      ),
      routeName: 'edit-loan',
    );
  }

  Future<void> _loanDetail(Account selected) async {
    await surface<void>(
      (context) => StatefulBuilder(
        builder: (ctx, redraw) {
          final c = book.card(selected.id);
          if (c == null || c.archived) {
            return _BillPage([emptyMessage('这项记录已移出')]);
          }
          final claim = c.type.claim;
          final verb = claim ? '收' : '还';
          final activity = book.principalActivity(c);
          final total = activity.total;
          final remaining = book.outstanding(c);
          final paid = activity.paid;
          final writtenOff = activity.writtenOff;
          final percent = total > 0 ? (paid * 100 / total).round() : 0;
          final p = book.paymentPlan(c);
          final due = p == null ? null : book.nextDue(p);
          final rows = book.all.actual.where((e) => e.involves(c.id)).toList();
          final payments = rows
              .where(
                (e) =>
                    e.settlementId == c.id ||
                    e.transfer &&
                        e.link.isEmpty &&
                        e.movement(c.id) * (claim ? -1 : 1) > 0,
              )
              .toList();
          final transfers = rows
              .where((e) => e.link == 'lend:${c.id}' || e.advanceId == c.id)
              .toList();
          final writeOffs = rows.where((e) => e.claimWriteOff).toList();
          final origin = parseDate(c.origin);
          final look = _loanLook(c);
          final caption =
              _loanType(c) +
              (origin == null ? '' : '  ·  ${_shortDay(origin)}记下');
          final amount = hidden ? '••••' : _conciseCash(total, c.unit);
          final ratio = hidden ? '••••' : '${cash(paid, c.unit)}  ·  $percent%';
          final card =
              c.type == AccountType.credit || c.type == AccountType.payLater;
          void update() {
            if (!ctx.mounted) return;
            if (book.card(c.id) == null || book.card(c.id)!.archived) {
              Navigator.pop(ctx);
              return;
            }
            redraw(() {});
          }

          Future<void> adjust() async {
            final value = await _billAmount(
              c.unit,
              remaining,
              label: claim ? '调整待收' : '调整欠款',
              zero: true,
            );
            if (value == null || value == remaining || !ctx.mounted) return;
            if (value > 0 &&
                p != null &&
                value > remaining &&
                !await archiveConfirm('增加剩余本金？', '已有分期金额不变，新增部分要另行安排。', '确认')) {
              return;
            }
            if (!ctx.mounted) return;
            Entry? correction;
            try {
              change(
                () => correction = book.correct(
                  c.id,
                  claim ? value : -value,
                  reason: claim ? '待收调整' : '欠款调整',
                ),
              );
              if (correction != null) {
                notice(
                  claim ? '待收已调整' : '欠款已调整',
                  undo: () {
                    if (book.records[correction!.id] == correction) {
                      change(() => book.remove(correction!));
                      update();
                    }
                  },
                );
              }
            } on FormatException catch (e) {
              notice(e.message);
            }
            update();
          }

          Future<void> arrange() async {
            if (p == null) {
              await terms(c);
            } else {
              await plannedDetail(due ?? p);
            }
            update();
          }

          Future<void> revise() async {
            await editAccount(old: c);
            update();
          }

          Future<void> payoff() async {
            await repayment(c);
            update();
          }

          void restore(Entry adjustment) {
            try {
              change(() => book.reverseWriteOff(c, adjustment));
              notice('已恢复待收');
              update();
            } on FormatException catch (e) {
              notice(e.message);
            }
          }

          Future<void> reverseWriteOff(Entry adjustment) async {
            if (await archiveConfirm(
                  '撤销核销？',
                  '恢复待收 ${visibleCash(-adjustment.raw, c.unit)}，已收款和账户余额不变。',
                  '撤销核销',
                ) &&
                ctx.mounted) {
              restore(adjustment);
            }
          }

          Future<void> writeOff() async {
            if (!await archiveConfirm(
                  '核销剩余本金？',
                  '待收金额将归零，不会增加现金或收入。',
                  '核销',
                  caution: true,
                ) ||
                !ctx.mounted) {
              return;
            }
            if (book.outstanding(c) != remaining) {
              notice('待收金额已变更，请重新确认');
              update();
              return;
            }
            try {
              late Entry adjustment;
              change(() => adjustment = book.writeOffClaim(c));
              notice('已核销剩余本金', undo: () => restore(adjustment));
              update();
            } on FormatException catch (e) {
              notice(e.message);
            }
          }

          return _BillPage(
            [
              _BillTicket(
                logo: _AccountEmblem(c, 80),
                title: c.name,
                subtitle: caption,
                raw: remaining,
                code: c.unit,
                hidden: hidden,
                detail: total == 0 ? '' : '已$verb$percent% · 共 $amount',
              ),
              _BillStrip(_nextPayment(c, due, relative: true), [
                if (remaining > 0)
                  ('$verb一笔', Icons.credit_score_rounded, payoff),
                (claim ? '调待收' : '调欠款', Icons.monetization_on_outlined, adjust),
                ('编辑', Icons.edit_outlined, revise),
              ], tap: remaining > 0 ? arrange : null),
              _BillBlock([
                _BillLine('类型', _loanType(c)),
                _BillLine(claim ? '待收' : '还剩', visibleCash(remaining, c.unit)),
                if (!card) ...[
                  _BillLine('已$verb', ratio),
                  if (writtenOff > 0)
                    _BillLine('已核销', visibleCash(writtenOff, c.unit)),
                  if (activity.adjusted != 0)
                    _BillLine('本金调整', visibleCash(activity.adjusted, c.unit)),
                  _BillLine(
                    claim ? '应收总额' : '欠款总额',
                    visibleCash(total, c.unit),
                  ),
                ] else if (c.limit > 0)
                  _BillLine('额度', visibleCash(c.limit, c.unit)),
                if (c.dueDay > 0 && p?.repeat != Repeat.once)
                  _BillLine(
                    '$verb款日',
                    '每月 ${c.dueDay} 日',
                    tap: remaining > 0 ? arrange : null,
                  ),
                if (due != null)
                  _BillLine(
                    p?.repeat == Repeat.once ? '约定$verb清' : '每期$verb',
                    p?.repeat == Repeat.once
                        ? _longDay(due.day)
                        : visibleCash(due.raw, c.unit),
                    tap: arrange,
                  ),
                if (origin != null) _BillLine('记下', _longDay(origin)),
                if (c.note.isNotEmpty) _BillLine('备注', c.note),
                if (p == null && remaining > 0)
                  _BillLine(claim ? '安排收款' : '安排分期', '添加', tap: arrange)
                else if (p?.paused == true)
                  _BillLine('分期计划', '已暂停', tap: arrange),
              ]),
              if (payments.isNotEmpty) ...[
                _BillHeading(
                  claim ? '收款记录' : '还款记录',
                  '${payments.length} 笔  ·  ${visibleCash(payments.fold<int>(0, (sum, e) => sum + e.movement(c.id).abs()), c.unit)}',
                ),
                for (final e in payments.take(16))
                  if (e.settlementId != null)
                    _loanRow(c, transaction: e, after: update)
                  else
                    voucher(e),
              ],
              if (claim && writeOffs.isNotEmpty) ...[
                const _BillHeading('核销记录'),
                _BillBlock([
                  for (final adjustment in writeOffs)
                    _BillLine(
                      '撤销核销',
                      '${_shortDay(adjustment.day)}  ·  ${visibleCash(-adjustment.raw, c.unit)}',
                      tap: () => reverseWriteOff(adjustment),
                    ),
                ]),
              ],
              if (transfers.isNotEmpty) ...[
                const _BillHeading('原始记录'),
                for (final e in transfers)
                  _loanRow(c, transaction: e, after: update),
              ],
              if (rows.length >
                  payments.take(16).length +
                      transfers.length +
                      writeOffs.length)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: _Button('全部流水', () async {
                    await browse(c.name, rows);
                    update();
                  }, fill: true),
                ),
              if (claim && remaining > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: _Button('核销剩余本金', writeOff, danger: true, small: true),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: _Button('更多操作', () async {
                  await accountActions(c);
                  update();
                }, small: true),
              ),
            ],
            tint: look.$1,
            edit: revise,
          );
        },
      ),
      routeName: 'loan-details',
    );
  }

  Future<void> _loanTerms(Account c, {Entry? existing}) async {
    final claim = c.type.claim;
    final left = book.outstanding(c);
    if (left <= 0) {
      notice('本金已结清');
      return;
    }
    final current = existing ?? book.paymentPlan(c);
    final due = current == null
        ? null
        : book.nextDue(current.copy(paused: false));
    int periods = current == null
        ? 1
        : book
              .occurrences(current.copy(paused: false), firstDay, lastDay)
              .length
              .clamp(1, math.min(600, left));
    int start =
        due?.day ?? (c.dueDay > 0 ? dayOffset(nextCardDue(c.dueDay)) : 1);
    String time = current?.time ?? '09:00';
    bool auto = current?.auto ?? false;
    int lead = (current?.remind ?? defaultPlanReminder)
        ? (current?.reminderLead ?? defaultLead)
        : -1;
    Account? peer = current != null
        ? book.card(claim ? current.to : current.account)
        : book.usable
              .where(
                (a) =>
                    a.id != c.id &&
                    a.track &&
                    a.unit == c.unit &&
                    !a.type.debtLike,
              )
              .firstOrNull;
    String? error;
    final title = claim ? '安排收款' : '安排还款';
    await surface<void>(
      (context) => StatefulBuilder(
        builder: (ctx, redraw) {
          final each = left ~/ periods;
          final tail = left - each * (periods - 1);
          void update(VoidCallback fn) {
            if (ctx.mounted) {
              redraw(() {
                error = null;
                fn();
              });
            }
          }

          Future<void> accountPicker() async {
            final a = await moneyAccount(
              c.unit,
              selected: peer?.id,
              exclude: c.id,
              title: claim ? '收款账户' : '付款账户',
            );
            if (a != null) update(() => peer = a);
          }

          Future<void> datePicker() async {
            final v = await chooseDay(start, time, title: '首期日期');
            if (v != null) {
              update(() {
                start = v.$1;
                time = v.$2;
              });
            }
          }

          Future<void> chooseNumber() async {
            final text = await input(
              '期数',
              initial: periods.toString(),
              numeric: true,
              max: 3,
              hint: '1–600',
              check: (s) {
                final n = int.tryParse(s) ?? 0;
                return n >= 1 && n <= math.min(600, left) ? null : '请填写有效的期数';
              },
            );
            if (text != null) update(() => periods = int.parse(text));
          }

          void save() {
            if (peer == null) {
              redraw(() => error = '请选择账户');
              return;
            }
            if (book.outstanding(c) != left ||
                current != null && book.plans[current.id] != current) {
              redraw(() => error = '本金或计划已变化，请重新打开');
              return;
            }
            try {
              change(() {
                // Never persist the transient absence of an old plan, including
                // when the replacement cannot be saved or a date is out of range.
                final oldDay = c.dueDay;
                if (current != null) book.remove(current);
                try {
                  book.arrange(
                    c,
                    peer!,
                    start: start,
                    periods: periods,
                    time: time,
                    auto: auto,
                    remind: lead >= 0,
                    reminderLead: math.max(0, lead),
                  );
                } catch (_) {
                  c.dueDay = oldDay;
                  if (current != null) book.add(current);
                  rethrow;
                }
              });
              tick();
              Navigator.pop(ctx);
              notice('计划已保存');
            } on FormatException catch (e) {
              redraw(() => error = e.message);
            }
          }

          return _BillPage([
            _BillBlock([
              _BillLine('剩余本金', visibleCash(left, c.unit)),
              _BillLine(
                claim ? '收款账户' : '付款账户',
                peer?.name ?? '选择账户',
                tap: accountPicker,
                icon: peer == null ? null : _ReceiptAccountIcon(peer, size: 21),
              ),
              _BillLine('首期日期', '${_longDay(start)}  $time', tap: datePicker),
              _BillLine('期数', '$periods 期', tap: chooseNumber),
            ]),
            const SizedBox(height: 15),
            _BillBlock(
              [
                _BillOptions(
                  '每月一期',
                  _choicePills('loan-periods', [
                    for (final n in {1, 2, 3, 6, 12, 24, 36, periods})
                      if (left >= n)
                        _BillChoice(
                          '$n 期',
                          () => update(() => periods = n),
                          active: periods == n,
                        ),
                    _BillChoice('其他', chooseNumber),
                  ], width: 72),
                ),
                _BillOptions(
                  '提醒',
                  _choicePills('loan-alert', [
                    for (final n in {-1, 0, 1, 3, 7, lead})
                      _BillChoice(
                        n == -1
                            ? '不提醒'
                            : n == 0
                            ? '当天'
                            : '提前 $n 天',
                        () => update(() => lead = n),
                        active: lead == n,
                      ),
                  ], width: 92),
                ),
                const SizedBox(height: 14),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => update(() => auto = !auto),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '到期自动记一笔',
                          style: type(15, weight: semibold),
                        ),
                      ),
                      _Toggle(auto),
                    ],
                  ),
                ),
                if (auto && book.options['postDue'] != true)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      '需在「周期账单」开启自动记账。',
                      style: type(13, color: ctx.secondary),
                    ),
                  ),
              ],
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              rules: false,
            ),
            if (periods > 1) ...[
              const SizedBox(height: 15),
              _BillBlock([
                _BillLine('每月', visibleCash(each, c.unit)),
                _BillLine('最后一期', visibleCash(tail, c.unit)),
                _BillLine(
                  '到期日',
                  _longDay(Repeat.monthly.occurrence(start, periods - 1)),
                ),
              ]),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(5, 13, 5, 20),
              child: Text(
                current == null ? '本金不计收支，利息和费用单列。' : '保留已有流水，剩余本金按新计划安排。',
                style: type(12.7, color: ctx.secondary),
              ),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  error!,
                  style: type(14, color: ctx.accent),
                  textAlign: TextAlign.center,
                ),
              ),
            _BillChoice('保存计划', save, active: true, big: true),
          ], title: title);
        },
      ),
    );
  }
}

extension _Settlements on _OverviewState {
  Future<void> _payLoan(
    Account c, {
    Entry? due,
    ValueChanged<Entry>? onPosted,
  }) async {
    final claim = c.type.claim;
    final title = claim ? '收回' : '还款';
    final code = c.unit;
    final digits = places(code);
    final look = _loanLook(c);
    var remaining = book.outstanding(c);
    if (remaining <= 0) {
      notice('本金已结清');
      return;
    }
    var occurrence = due ?? _firstPayment(c);
    var match =
        due != null ||
        (occurrence != null && (occurrence.auto || occurrence.day <= 0));
    String amount = rawUnits(occurrence?.raw ?? remaining, digits);
    bool edited = false, finished = false;
    int fee = 0, date = 0;
    String time = clockTime(), note = '';
    String? error;
    final recent = book.card(book.options['recent'] ?? '');
    final borrowers = book.usable.where(
      (a) => a.id != c.id && a.track && !a.type.debtLike && a.unit == code,
    );
    Account? peer = occurrence != null
        ? book.card(claim ? occurrence.to : occurrence.account)
        : borrowers.contains(recent)
        ? recent
        : borrowers.firstOrNull;
    await surface<void>(
      (context) => StatefulBuilder(
        builder: (ctx, redraw) {
          final raw = calculate(amount, digits: digits);
          final masked = hidden && !edited;
          void update(VoidCallback fn) {
            if (ctx.mounted) {
              redraw(() {
                error = null;
                fn();
              });
            }
          }

          void key(String value) {
            tick();
            update(() {
              if (!edited && (hidden || !['+', '−', '⌫'].contains(value))) {
                amount = '';
              }
              edited = true;
              amount = enterKey(amount, value, digits);
            });
          }

          Future<void> choosePeer() async {
            final next = await moneyAccount(
              code,
              selected: peer?.id,
              exclude: c.id,
              title: claim ? '收款账户' : '付款账户',
            );
            if (next != null) update(() => peer = next);
          }

          Future<void> chooseDate() async {
            final v = await chooseDay(date, time, title: '$title日期');
            if (v != null) {
              update(() {
                date = v.$1;
                time = v.$2;
              });
            }
          }

          Future<void> chooseNote() async {
            final text = await input(
              '备注',
              initial: note,
              max: 300,
              hint: '添加备注',
            );
            if (text != null) update(() => note = text);
          }

          Future<void> extras() async {
            await receiptPanel<void>(
              (context) => StatefulBuilder(
                builder: (context, refresh) {
                  return SingleChildScrollView(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const _ReceiptGrip(),
                          Text(title, style: type(18, weight: strong)),
                          const SizedBox(height: 10),
                          if (!claim)
                            _BillLine(
                              '利息与费用',
                              visibleCash(fee, code),
                              tap: () async {
                                final n = await _billAmount(
                                  code,
                                  fee,
                                  label: '利息与费用',
                                  zero: true,
                                );
                                if (n == null || !context.mounted) return;
                                update(() => fee = n);
                                refresh(() {});
                              },
                            ),
                          if (occurrence != null)
                            _BillLine(
                              '计入 ${_shortDay(occurrence!.day)} 当期',
                              match ? '是' : '否',
                              tap: () {
                                update(() => match = !match);
                                refresh(() {});
                              },
                            ),
                          Text(
                            '本金不计收支。${claim ? '' : '利息与费用另计支出。'}${occurrence == null ? '' : '不足一期的金额只抵扣本金。'}',
                            style: type(13, color: context.secondary),
                          ),
                          const SizedBox(height: 16),
                          _BillChoice(
                            '完成',
                            () => Navigator.pop(context),
                            active: true,
                            big: true,
                            dark: true,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            );
          }

          void save(bool repeat) {
            // The keypad can receive a second pointer before a rebuild or
            // while the route reverses. Re-read the amount for continuous
            // entry, and never re-use the previous frame's quoted principal.
            if (finished ||
                !ctx.mounted ||
                ModalRoute.isCurrentOf(ctx) != true) {
              return;
            }
            final raw = calculate(amount, digits: digits);
            if (peer == null) {
              redraw(() => error = '请选择账户');
              return;
            }
            if (hidden && !edited) {
              redraw(() => error = '金额已隐藏，请手动输入');
              return;
            }
            if (raw == null || raw <= 0) {
              redraw(() => error = '请输入有效金额');
              return;
            }
            if (date > 0) {
              redraw(() => error = '请选择今天或以前的日期');
              return;
            }
            if (occurrence != null &&
                (!book.pending(occurrence!) ||
                    !book.plans.containsKey(occurrence!.id))) {
              redraw(() => error = '这期已处理或变更，请重新打开');
              return;
            }
            try {
              // A partial prepayment only reduces outstanding principal. A posted
              // occurrence is linked exactly once, and its fee reverses with it.
              final link =
                  match && occurrence != null && raw >= occurrence!.raw;
              change(() {
                final rows = book.settle(
                  c,
                  peer!,
                  raw,
                  fee: fee,
                  day: date,
                  time: time,
                  note: note,
                  due: link ? occurrence : null,
                );
                if (link) onPosted?.call(rows.first);
              });
              tick();
              remaining = book.outstanding(c);
              if (!repeat || remaining == 0) {
                finished = true;
                Navigator.pop(ctx);
              } else {
                update(() {
                  occurrence = _firstPayment(c);
                  match =
                      occurrence != null &&
                      (occurrence!.auto || occurrence!.day <= 0);
                  amount = '';
                  edited = true;
                  note = '';
                  fee = 0;
                });
              }
              notice('已记一笔 · $title ${visibleCash(raw, code)}');
            } on FormatException catch (e) {
              redraw(() => error = e.message);
            }
          }

          Widget slot({required bool peerSlot}) {
            final a = peerSlot ? peer : c;
            final heading = claim
                ? (peerSlot ? '收到' : '从')
                : (peerSlot ? '从' : '还给');
            final caption = a == null
                ? code
                : peerSlot
                ? '余额 ${visibleCash(book.balance(a.id), code)}'
                : '${claim ? '待收' : '还欠'} ${visibleCash(remaining, code)}';
            return Expanded(
              child: GestureDetector(
                key: Key(peerSlot ? 'payment-account' : 'payment-full'),
                behavior: HitTestBehavior.opaque,
                onTap: peerSlot
                    ? choosePeer
                    : () => update(() {
                        amount = rawUnits(remaining, digits);
                        edited = false;
                      }),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: ctx.surface,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: fitText(
                              heading,
                              type(12.5, color: ctx.secondary),
                              alignment: Alignment.centerLeft,
                            ),
                          ),
                          if (peerSlot)
                            Icon(
                              Icons.expand_more_rounded,
                              size: 17,
                              color: ctx.secondary,
                            )
                          else
                            Text(
                              ctx.english ? 'Full' : '全额',
                              style: type(
                                12.5,
                                color: ctx.link,
                                weight: semibold,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          if (a != null) ...[
                            _ReceiptAccountIcon(a, size: 24),
                            const SizedBox(width: 7),
                          ],
                          Expanded(
                            child: fitText(
                              a?.name ?? '选择账户',
                              type(16, weight: strong),
                              alignment: Alignment.centerLeft,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      fitText(caption, type(12, color: ctx.secondary)),
                    ],
                  ),
                ),
              ),
            );
          }

          final details = claim ? '收回本金不计收入' : '偿还本金不计支出';
          final safe = MediaQuery.paddingOf(ctx);
          final room = math.max(
            584.0,
            MediaQuery.sizeOf(ctx).height - safe.vertical,
          );
          final head = (room * .317).clamp(181.0, 242.0);
          final keys = (room * .31).clamp(185.0, 247.0);
          final expr =
              amount.isNotEmpty &&
              (!edited
                  ? false
                  : raw == null ||
                        amount.contains('+') ||
                        amount.contains('−') ||
                        amount.endsWith('.'));
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle.light,
            child: Scaffold(
              backgroundColor: ctx.dark
                  ? const Color(0xff121215)
                  : const Color(0xfff7f7fa),
              resizeToAvoidBottomInset: false,
              body: SingleChildScrollView(
                child: SizedBox(
                  height: room + safe.vertical,
                  child: Column(
                    children: [
                      ClipPath(
                        clipper: const _Serif(),
                        child: Container(
                          height: head + safe.top,
                          padding: EdgeInsets.fromLTRB(
                            safe.left + 16,
                            safe.top + 8,
                            safe.right + 16,
                            12,
                          ),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                const Color(0xff39142e),
                                const Color(0xff361839),
                                mix(look.$1, const Color(0xff45465c), .38),
                                mix(look.$1, const Color(0xff263244), .48),
                              ],
                              stops: const [0, .3, .87, 1],
                            ),
                          ),
                          child: Column(
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  _CalendarControl(
                                    '关闭',
                                    () => Navigator.pop(ctx),
                                    icon: Icons.close_rounded,
                                  ),
                                  GestureDetector(
                                    onTap: extras,
                                    behavior: HitTestBehavior.opaque,
                                    child: Container(
                                      key: const Key('payment-options'),
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 12,
                                        horizontal: 18,
                                      ),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(24),
                                        color: Colors.white.withValues(
                                          alpha: .16,
                                        ),
                                        border: Border.all(
                                          color: Colors.white38,
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          const Icon(
                                            Icons.credit_card_rounded,
                                            color: Colors.white,
                                            size: 18,
                                          ),
                                          const SizedBox(width: 7),
                                          Text(
                                            title,
                                            style: type(
                                              15,
                                              color: Colors.white,
                                              weight: strong,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 46),
                                ],
                              ),
                              const SizedBox(height: 9),
                              _AccountEmblem(c, head < 195 ? 35 : 44),
                              const SizedBox(height: 7),
                              Flexible(
                                child: fitText(
                                  '$title  ·  ${c.name}',
                                  type(15, color: Colors.white),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Flexible(
                                flex: 2,
                                child: expr
                                    ? fitText(
                                        '${symbolOf(code)}$amount',
                                        type(
                                          35,
                                          weight: strong,
                                          color: Colors.white,
                                        ),
                                      )
                                    : Amount(
                                        (raw ?? 0).abs(),
                                        size: 43,
                                        unit: code,
                                        hidden: masked,
                                        color: Colors.white,
                                      ),
                              ),
                              const SizedBox(height: 7),
                            ],
                          ),
                        ),
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(16, 11, 16, 4),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  slot(peerSlot: !claim),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                    ),
                                    child: Icon(
                                      Icons.arrow_forward_rounded,
                                      color: ctx.secondary,
                                      size: 21,
                                    ),
                                  ),
                                  slot(peerSlot: claim),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: extras,
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      error ??
                                          (fee > 0
                                              ? '另计利息与费用 ${visibleCash(fee, code)}'
                                              : details),
                                      style: type(
                                        12.6,
                                        height: 1.48,
                                        color: error != null
                                            ? ctx.accent
                                            : ctx.secondary,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 4, 14, 7),
                        child: Row(
                          children: [
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: chooseDate,
                              child: Container(
                                height: 40,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                ),
                                decoration: BoxDecoration(
                                  color: ctx.surface,
                                  borderRadius: BorderRadius.circular(23),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.calendar_today_outlined,
                                      size: 16,
                                      color: ctx.secondary,
                                    ),
                                    const SizedBox(width: 7),
                                    Text(
                                      '${dayName(date)} $time',
                                      style: type(13.5),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: GestureDetector(
                                onTap: chooseNote,
                                behavior: HitTestBehavior.opaque,
                                child: Container(
                                  height: 40,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 13,
                                  ),
                                  alignment: Alignment.centerLeft,
                                  decoration: BoxDecoration(
                                    color: ctx.surface,
                                    borderRadius: BorderRadius.circular(23),
                                  ),
                                  child: Text(
                                    note.isEmpty ? '备注' : note,
                                    style: type(
                                      14,
                                      color: note.isEmpty
                                          ? ctx.secondary
                                          : ctx.text,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                    maxLines: 1,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          10,
                          0,
                          10,
                          safe.bottom + 8,
                        ),
                        child: _MoneyKeys(
                          press: key,
                          accept: () => save(false),
                          again: () => save(true),
                          height: keys,
                          reduce: reduce,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _paymentDetail(Entry e, Account c) async {
    final fee = book.records.values
        .where((v) => v.link == 'fee:${e.id}')
        .firstOrNull;
    final convert = e.link.startsWith('advance:');
    final settled = e.settlementId != null;
    final label = convert ? '恢复为支出' : '撤回这笔';
    final look = _loanLook(c);
    await surface<void>((ctx) {
      Future<void> reverse() async {
        final terms = convert ? book.collectionPlans(c) : const <Entry>[];
        final note = fee != null
            ? '还款和关联费用将一起撤回。'
            : terms.isNotEmpty
            ? '同时取消这笔垫付的 ${terms.length} 个收款计划。金额重新计入支出，付款账户余额不变。'
            : convert
            ? '这笔垫付将重新计入支出，账户余额不变。'
            : '账户余额和未结清本金将一并恢复。';
        if (!await archiveConfirm('$label？', note, label, caution: true) ||
            !ctx.mounted) {
          return;
        }
        try {
          if (book.records[e.id] != e) {
            notice('该流水已变更');
            return;
          }
          if (settled) {
            change(() => book.reversePayment(e));
          } else {
            change(() => book.restoreExpense(e, c, cancelPlans: terms));
          }
          Navigator.pop(ctx);
          notice(convert ? '已恢复原支出' : '已撤回');
        } on FormatException catch (ex) {
          notice(ex.message);
        }
      }

      return _BillPage([
        _BillTicket(
          logo: _AccountEmblem(c, 80),
          title: e.title,
          subtitle: '${_shortDay(e.day)}  ${week(dateAt(e.day))}  ${e.time}',
          raw: e.raw,
          code: e.unit,
          hidden: hidden,
        ),
        _BillStrip(
          settled
              ? c.type.claim
                    ? '收回'
                    : '还款'
              : convert
              ? '替人垫付'
              : c.type.claim
              ? '借出'
              : '借入',
          [if (settled || convert) (label, Icons.undo_rounded, reverse)],
        ),
        _BillBlock([
          _BillLine('从', book.nameOf(e.account)),
          _BillLine('到', book.nameOf(e.to)),
          _BillLine('发生时间', '${_longDay(e.day)} ${e.time}'),
          if (e.occurrence.isNotEmpty)
            _BillLine('对应期次', e.occurrence.split('@').last),
          if (fee != null) _BillLine('利息与费用', visibleCash(fee.raw, fee.unit)),
          if (e.note.isNotEmpty) _BillLine('备注', e.note),
        ]),
      ], tint: look.$1);
    }, routeName: 'payment-details');
  }
}
