part of 'main.dart';

extension _ObligationUi on _OverviewState {
  String visibleCash(int n, String unit) => hidden ? '••••' : cash(n, unit);

  Future<Account?> moneyAccount(
    String unit, {
    String? selected,
    String? exclude,
    String title = '选择付款账户',
  }) async {
    final eligible = book.usable
        .where((a) => a.track && a.id != exclude && a.unit == unit)
        .toList();
    return panel<Account>(
      title,
      (ctx) => Column(
        children: [
          if (eligible.isNotEmpty)
            _Section([
              for (final c in eligible)
                _Option(
                  c.name,
                  () => Navigator.pop(ctx, c),
                  icon: c.id == selected
                      ? Icons.check_circle_rounded
                      : _AccountDesign(c).symbol,
                  value: visibleCash(book.balance(c.id), unit),
                ),
            ]),
          _Button(
            '添加 $unit 账户',
            () async {
              final c = await editAccount(initialCurrency: unit);
              if (!ctx.mounted || c == null) return;
              if (c.unit == unit && c.track && !c.type.receivableOrDebt) {
                Navigator.pop(ctx, c);
              }
            },
            fill: true,
            icon: Icons.add_rounded,
          ),
        ],
      ),
    );
  }

  Future<Entry?> chooseAdvance() async {
    final list = book.all.where(book.canAdvance).toList();
    if (list.isEmpty) {
      await confirmAction('暂时没有可选支出', '先记录一笔从账户支出的付款，再把它标为垫付。', action: '知道了');
      return null;
    }
    return panel<Entry>(
      '哪一笔是垫付？',
      (ctx) => ListView.builder(
        shrinkWrap: true,
        itemCount: list.length,
        itemBuilder: (ctx, i) =>
            row(list[i], () => Navigator.pop(ctx, list[i])),
      ),
      full: true,
    );
  }

  Future<void> newDebt({Entry? advance}) async {
    if (classic) return _newLoan(source: advance);
    final picked = advance != null
        ? 4
        : await panel<int>(
            '欠款与借出',
            (ctx) => _Section([
              for (final (i, name, value, icon) in [
                (0, '我欠别人的', '欠款与分期', Icons.receipt_long_outlined),
                (1, '借入一笔', '转入账户', Icons.south_west_rounded),
                (2, '借给别人', '从账户转出', Icons.north_east_rounded),
                (3, '以前借出的', '保留现有余额', Icons.history_rounded),
                (4, '替别人垫付的', '从支出中选择', Icons.request_quote_outlined),
                (5, '信用卡', '额度和还款日', Icons.credit_card_rounded),
              ])
                _Option(
                  name,
                  () => Navigator.pop(ctx, i),
                  value: value,
                  icon: icon,
                ),
            ]),
          );
    if (picked == null || !mounted) return;
    if (picked == 5) {
      await editAccount(preset: AccountType.credit);
      return;
    }
    if (picked == 4) {
      advance ??= await chooseAdvance();
      if (advance == null || !mounted) return;
    }
    final fromHistory = picked == 0 || picked == 3;
    final isClaim = picked >= 2;
    final transferring = !fromHistory && advance == null;
    final label = ['新建欠款', '借入一笔', '借给别人', '已有借出', '标为垫付'][picked];
    String name = '', note = '', unit = advance?.unit ?? 'CNY';
    int raw = advance?.raw ?? 0;
    int day = advance?.day ?? 0;
    final source = book.usable
        .where((c) => c.unit == unit && c.track && !c.type.debtLike)
        .firstOrNull;
    Account? peer = advance != null
        ? book.card(advance.account)
        : transferring
        ? source
        : null;
    final e = advance;
    AccountType debtKind = picked == 4
        ? AccountType.advance
        : isClaim
        ? AccountType.loan
        : AccountType.debt;
    String? error;
    final created = await panel<Account>(
      label,
      (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          void update(VoidCallback fn) {
            if (ctx.mounted) {
              refresh(() {
                error = null;
                fn();
              });
            }
          }

          return Column(
            children: [
              _Input(
                isClaim ? '对方姓名或用途' : '欠款名称',
                (s) => name = s,
                key: const Key('debt-name'),
              ),
              const SizedBox(height: 12),
              _Section(
                [
                  if (!isClaim)
                    _Option('类型', () async {
                      final kind = await choice('欠款类型', [
                        (AccountType.debt, '普通欠款'),
                        (AccountType.installment, '分期付款'),
                      ], current: debtKind);
                      if (kind != null) update(() => debtKind = kind);
                    }, value: debtKind.label),
                  if (e != null) ...[
                    _Option(
                      e.title,
                      null,
                      value: visibleCash(e.raw, e.unit),
                      leading: _EntryIcon(book, e, medallion: true, size: 32),
                    ),
                    _Option(
                      '垫付金额',
                      () async {
                        final n = await amountPanel(
                          '垫付金额',
                          initial: hidden ? null : raw,
                          unit: unit,
                        );
                        if (n == null || !ctx.mounted) return;
                        update(() {
                          raw = n;
                          if (n > e.raw) error = '垫付不能超过这笔支出';
                        });
                      },
                      key: const Key('debt-amount'),
                      value: visibleCash(raw, unit),
                    ),
                  ],
                  if (e == null) ...[
                    _Option('币种', () async {
                      final picked = await selectCurrency(current: unit);
                      if (picked != null && picked != unit) {
                        update(() {
                          unit = picked;
                          raw = 0;
                          peer = null;
                        });
                      }
                    }, value: unit),
                    _Option(
                      fromHistory ? '剩余本金' : '本金',
                      () async {
                        final n = await amountPanel(
                          '本金',
                          initial: raw == 0 ? null : raw,
                          unit: unit,
                        );
                        if (n != null) update(() => raw = n);
                      },
                      key: const Key('debt-amount'),
                      value: raw == 0 ? '填写金额' : visibleCash(raw, unit),
                    ),
                    _Option('发生日期', () async {
                      final next = await chooseDay(
                        day,
                        clockTime(),
                        title: '发生日期',
                      );
                      if (next == null) return;
                      if (next.$1 > 0) {
                        update(() {});
                        refresh(() => error = '请选择今天或以前的日期');
                        return;
                      }
                      update(() => day = next.$1);
                    }, value: stamp(dateAt(day))),
                  ],
                  if (transferring)
                    _Option(picked == 1 ? '入账账户' : '付款账户', () async {
                      final c = await moneyAccount(
                        unit,
                        selected: peer?.id,
                        title: picked == 1 ? '入账账户' : '付款账户',
                      );
                      if (c != null) update(() => peer = c);
                    }, value: peer?.name ?? '选择账户'),
                ],
                note: e != null
                    ? '只把垫付的部分转为待收，账户余额不变。'
                    : fromHistory
                    ? '只登记现有本金，其他账户不变。'
                    : '本金在账户间转移，不计收支。',
              ),
              _Input('备注（选填）', (s) => note = s, max: 300),
              const SizedBox(height: 16),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(error!, style: type(14, color: ctx.accent)),
                ),
              _Button(
                '保存',
                () {
                  if (transferring && peer == null) {
                    refresh(() => error = '请选择账户');
                    return;
                  }
                  try {
                    late Account value;
                    change(
                      () => value = book.openObligation(
                        name: name,
                        type: debtKind,
                        raw: raw,
                        unit: unit,
                        day: day,
                        note: note,
                        peer: peer,
                        advance: e,
                      ),
                    );
                    Navigator.pop(ctx, value);
                  } on FormatException catch (ex) {
                    refresh(() => error = ex.message);
                  }
                },
                key: const Key('debt-save'),
                primary: true,
                fill: true,
              ),
            ],
          );
        },
      ),
    );
    if (created != null && mounted) await debtDetail(created);
  }

  Future<void> debtPage({bool receivable = false}) async {
    if (classic) return _loanPage(claims: receivable);
    int filter = receivable ? 1 : 0;
    await panel(
      '欠款与借出',
      (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final list = book.obligations.where((c) {
            final left = book.outstanding(c);
            return switch (filter) {
              0 => left > 0 && !c.type.claim,
              1 => left > 0 && c.type.claim,
              _ => left == 0,
            };
          }).toList();
          final values = list.map(
            (c) => book.convert(book.outstanding(c), c.unit, book.base),
          );
          void update() {
            if (ctx.mounted) refresh(() {});
          }

          return Column(
            children: [
              _Segments(
                ['待还', '待收', '已结清'],
                filter,
                (i) => refresh(() => filter = i),
                reduce: reduce,
              ),
              const SizedBox(height: 18),
              if (filter != 2) ...[
                SizedBox(
                  height: 46,
                  child: fitText(
                    visibleCash(
                      values.whereType<int>().fold(0, (a, b) => a + b),
                      book.base,
                    ),
                    type(34, weight: strong),
                  ),
                ),
                if (values.contains(null))
                  Text('未含缺少报价的账户', style: type(13, color: ctx.secondary)),
                const SizedBox(height: 16),
              ],
              if (list.isEmpty) emptyMessage('暂无记录'),
              for (final c in list) debtRow(c, after: update),
              const SizedBox(height: 10),
              _Button(
                '记一笔',
                () async {
                  await newDebt();
                  update();
                },
                fill: true,
                icon: Icons.add_rounded,
                primary: true,
              ),
            ],
          );
        },
      ),
    );
  }

  Widget debtRow(Account c, {VoidCallback? after}) {
    if (classic) return _loanRow(c, after: after);
    final claim = c.type.claim;
    final design = _AccountDesign(c);
    final left = book.outstanding(c);
    final amount = book.originalPrincipal(c);
    final ratio = amount > 0 ? (amount - left) / amount : 1.0;
    final next = book.paymentPlan(c);
    final p = next == null ? null : book.nextDue(next);
    final hint = left == 0
        ? '已结清'
        : p != null
        ? '${shortDate(dateAt(p.day))}${claim ? '收' : '还'} ${visibleCash(p.raw, p.unit)}'
        : next?.paused == true
        ? '计划暂停'
        : c.dueDay > 0
        ? '每月 ${c.dueDay} 日'
        : c.type.label;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: context.surface,
        borderRadius: BorderRadius.circular(19),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () async {
            await debtDetail(c);
            after?.call();
          },
          child: IntrinsicHeight(
            child: Row(
              children: [
                const SizedBox(width: 13),
                Container(
                  width: 41,
                  height: 41,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(13),
                    color: Colors.white,
                  ),
                  child: Icon(
                    c.name.contains('车贷')
                        ? LucideIcons.car
                        : c.type == AccountType.loan
                        ? LucideIcons.landmark
                        : c.type == AccountType.credit
                        ? LucideIcons.credit_card
                        : c.type.claim
                        ? LucideIcons.hand_coins
                        : LucideIcons.user_round,
                    color: design.bottom,
                    size: 23,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  flex: 3,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        fitText(
                          c.name,
                          type(16, weight: strong),
                          alignment: Alignment.centerLeft,
                        ),
                        const SizedBox(height: 4),
                        fitText(
                          hint,
                          type(12.5, color: context.secondary),
                          alignment: Alignment.centerLeft,
                        ),
                        const SizedBox(height: 7),
                        if (!hidden)
                          LinearProgressIndicator(
                            value: ratio,
                            color: design.top,
                            backgroundColor: context.secondary.withValues(
                              alpha: .14,
                            ),
                            minHeight: 4,
                            borderRadius: BorderRadius.circular(4),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  flex: 2,
                  child: Container(
                    color: design.top.withValues(alpha: .075),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        fitText(
                          visibleCash(left, c.unit),
                          type(17, weight: strong),
                        ),
                        const SizedBox(height: 5),
                        fitText(
                          '共 ${visibleCash(amount, c.unit)}',
                          type(12, color: context.secondary),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> debtDetail(Account original) async {
    if (classic) return _loanDetail(original);
    await panel(
      original.name,
      (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final c = book.card(original.id);
          if (c == null || c.archived) return emptyMessage('这项记录已移出');
          final claim = c.type.claim;
          final left = book.outstanding(c), total = book.originalPrincipal(c);
          final plan = book.paymentPlan(c);
          final due = plan == null ? null : book.nextDue(plan);
          final list = book.all.actual.where((e) => e.involves(c.id)).toList();
          void update() {
            if (ctx.mounted) refresh(() {});
          }

          final paid = claim ? '收' : '还';
          return Column(
            children: [
              const SizedBox(height: 8),
              Text(claim ? '待收回' : '还剩', style: type(14, color: ctx.secondary)),
              SizedBox(
                height: 58,
                child: fitText(
                  visibleCash(left, c.unit),
                  type(35, weight: strong),
                ),
              ),
              if (left > 0)
                _Button(
                  '$paid一笔',
                  () async {
                    await repayment(c, due: due);
                    update();
                  },
                  key: const Key('repay'),
                  fill: true,
                  primary: true,
                  icon: Icons.payments_outlined,
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  if (left > 0) ...[
                    Expanded(
                      child: _Button(plan == null ? '安排分期' : '分期计划', () async {
                        if (plan == null) {
                          await terms(c);
                        } else {
                          await plannedDetail(due ?? plan);
                        }
                        update();
                      }, fill: true),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: _Button('编辑与调整', () async {
                      await accountActions(c);
                      update();
                    }, fill: true),
                  ),
                ],
              ),
              const SizedBox(height: 15),
              _Section([
                _Option('类型', null, value: c.type.label),
                if (total > 0) ...[
                  _Option('本金', null, value: visibleCash(total, c.unit)),
                  _Option(
                    '已$paid',
                    null,
                    value: hidden
                        ? '••••'
                        : '${cash(total - left, c.unit)} · ${((total - left) * 100 / total).round()}%',
                  ),
                ],
                if (c.limit > 0)
                  _Option('额度', null, value: visibleCash(c.limit, c.unit)),
                if (c.origin.isNotEmpty) _Option('记于', null, value: c.origin),
                if (due != null)
                  _Option(
                    '下一期',
                    () async {
                      await plannedDetail(due);
                      update();
                    },
                    value:
                        '${shortDate(dateAt(due.day))} · ${visibleCash(due.raw, due.unit)}',
                  ),
                if (c.note.isNotEmpty) _Option('备注', null, value: c.note),
              ]),
              if (list.isNotEmpty)
                _Section([
                  for (final e in list.take(16))
                    _Option(e.title, () async {
                      await detail(e);
                      update();
                    }, value: visibleCash(e.movement(c.id), c.unit)),
                  if (list.length > 16)
                    _Option('全部流水', () async {
                      await browse(c.name, list);
                      update();
                    }),
                ], title: '往来记录'),
              if (claim && left > 0)
                _Button(
                  '核销剩余本金',
                  () async {
                    if (await confirmAction(
                          '核销剩余本金？',
                          '待收金额将归零，不会增加现金或收入。',
                          action: '核销',
                          danger: true,
                        ) &&
                        mounted) {
                      change(() => book.correct(c.id, 0, reason: '应收核销'));
                      update();
                    }
                  },
                  danger: true,
                  small: true,
                ),
            ],
          );
        },
      ),
    );
  }

  Future<void> terms(Account c) async {
    if (classic) return _loanTerms(c);
    final claim = c.type.claim;
    final left = book.outstanding(c);
    int periods = 1;
    int d = c.dueDay > 0 ? dayOffset(nextCardDue(c.dueDay)) : 1;
    String time = '09:00';
    Account? peer = book.usable
        .where(
          (a) =>
              a.id != c.id && a.track && a.unit == c.unit && !a.type.debtLike,
        )
        .firstOrNull;
    String? error;
    bool auto = false, remind = defaultPlanReminder;
    int lead = defaultLead;
    await panel(
      claim ? '安排收款' : '安排还款',
      (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          void update(VoidCallback fn) {
            if (ctx.mounted) {
              refresh(() {
                error = null;
                fn();
              });
            }
          }

          final each = left ~/ periods;
          return Column(
            children: [
              _Section(
                [
                  _Option(claim ? '收款账户' : '付款账户', () async {
                    final p = await moneyAccount(
                      c.unit,
                      selected: peer?.id,
                      exclude: c.id,
                      title: claim ? '收款账户' : '付款账户',
                    );
                    if (p != null) update(() => peer = p);
                  }, value: peer?.name ?? '选择账户'),
                  _Option('首期日期', () async {
                    final t = await chooseDay(d, time, title: '首期日期');
                    if (t != null) {
                      update(() {
                        d = t.$1;
                        time = t.$2;
                      });
                    }
                  }, value: '${shortDate(dateAt(d))}  $time'),
                  _Option('期数', () async {
                    final next = await input(
                      '期数',
                      initial: periods.toString(),
                      hint: '1–600',
                      numeric: true,
                      max: 3,
                      check: (s) {
                        final value = int.tryParse(s) ?? 0;
                        return value >= 1 && value <= math.min(600, left)
                            ? null
                            : '请填写有效的期数';
                      },
                    );
                    if (next != null) update(() => periods = int.parse(next));
                  }, value: '$periods 期'),
                  _Option(
                    '到期提醒',
                    () => update(() => remind = !remind),
                    flag: remind,
                  ),
                  if (remind)
                    _Option('提前', () async {
                      final result = await choice('提前提醒', [
                        for (final n in [0, 1, 3, 7])
                          (n, n == 0 ? '当天' : '提前 $n 天'),
                      ], current: lead);
                      if (result != null) update(() => lead = result);
                    }, value: lead == 0 ? '当天' : '提前 $lead 天'),
                  _Option(
                    '到期自动入账',
                    () => update(() => auto = !auto),
                    flag: auto,
                  ),
                ],
                note: auto && book.options['postDue'] != true
                    ? '还需在「周期账单」开启自动记账。'
                    : null,
              ),
              _Section([
                _Option('剩余本金', null, value: visibleCash(left, c.unit)),
                if (periods > 1) ...[
                  _Option('每月', null, value: visibleCash(each, c.unit)),
                  _Option(
                    '最后一期',
                    null,
                    value: visibleCash(left - each * (periods - 1), c.unit),
                  ),
                ],
              ], note: '本金按期转账，利息和费用在确认时单列。'),
              if (error != null)
                Text(error!, style: type(14, color: ctx.accent)),
              _Button(
                '保存计划',
                () {
                  if (peer == null) {
                    refresh(() => error = '请选择账户');
                    return;
                  }
                  try {
                    change(
                      () => book.arrange(
                        c,
                        peer!,
                        start: d,
                        periods: periods,
                        time: time,
                        auto: auto,
                        remind: remind,
                        reminderLead: lead,
                      ),
                    );
                    Navigator.pop(ctx);
                  } on FormatException catch (ex) {
                    refresh(() => error = ex.message);
                  }
                },
                fill: true,
                primary: true,
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> repayment(Account c, {Entry? due}) async {
    if (classic) return _payLoan(c, due: due);
    final claim = c.type.claim;
    final title = claim ? '收回' : '还款';
    final left = book.outstanding(c);
    int raw = due?.raw ?? left, fee = 0, d = 0;
    String time = clockTime(), note = '';
    Account? peer = due == null
        ? book.usable
              .where(
                (a) =>
                    a.id != c.id &&
                    a.track &&
                    !a.type.debtLike &&
                    a.unit == c.unit,
              )
              .firstOrNull
        : book.card(claim ? due.to : due.account);
    String? error;
    bool match = due != null;
    await panel(
      '$title · ${c.name}',
      (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          void update(VoidCallback fn) {
            if (ctx.mounted) {
              refresh(() {
                fn();
                error = null;
              });
            }
          }

          return Column(
            children: [
              _Button(
                visibleCash(raw, c.unit),
                () async {
                  final value = await amountPanel(
                    '$title金额',
                    initial: raw,
                    unit: c.unit,
                    note: '本金不计收支',
                  );
                  if (value != null) update(() => raw = value);
                },
                icon: Icons.edit_outlined,
                fill: true,
              ),
              const SizedBox(height: 12),
              _Section([
                _Option('本金', () async {
                  final value = await amountPanel(
                    '本金',
                    initial: raw,
                    unit: c.unit,
                  );
                  if (value != null) update(() => raw = value);
                }, value: visibleCash(raw, c.unit)),
                _Option(
                  '全部$title',
                  () => update(() => raw = left),
                  value: visibleCash(left, c.unit),
                ),
                _Option(claim ? '收至' : '从', () async {
                  final selected = await moneyAccount(
                    c.unit,
                    selected: peer?.id,
                    exclude: c.id,
                    title: claim ? '收款账户' : '付款账户',
                  );
                  if (selected != null) update(() => peer = selected);
                }, value: peer?.name ?? '选择账户'),
                if (!claim)
                  _Option('利息与费用', () async {
                    final value = await amountPanel(
                      '利息与费用',
                      initial: fee == 0 ? null : fee,
                      unit: c.unit,
                      clear: true,
                      clearText: '不计费用',
                    );
                    if (value != null) update(() => fee = value);
                  }, value: visibleCash(fee, c.unit)),
                _Option('日期', () async {
                  final value = await chooseDay(d, time, title: '$title日期');
                  if (value != null) {
                    update(() {
                      d = value.$1;
                      time = value.$2;
                    });
                  }
                }, value: '${dayName(d)} $time'),
                if (due != null)
                  _Option(
                    '计入 ${shortDate(dateAt(due.day))} 当期',
                    () => update(() => match = !match),
                    flag: match,
                  ),
              ], note: '本金不计收支。${fee > 0 ? '利息与费用另计支出。' : ''}'),
              _Input('备注（选填）', (v) => note = v, max: 300),
              const SizedBox(height: 15),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: Text(error!, style: type(14, color: ctx.accent)),
                ),
              _Button(
                '确认$title',
                () {
                  if (peer == null) {
                    refresh(() => error = '请选择账户');
                    return;
                  }
                  try {
                    late Entries saved;
                    change(
                      () => saved = book.settle(
                        c,
                        peer!,
                        raw,
                        day: d,
                        time: time,
                        fee: fee,
                        note: note,
                        due: match ? due : null,
                      ),
                    );
                    Navigator.pop(ctx);
                    tick();
                    notice(
                      '已$title',
                      undo: () =>
                          change(() => book.reversePayment(saved.first)),
                    );
                  } on FormatException catch (ex) {
                    refresh(() => error = ex.message);
                  }
                },
                fill: true,
                primary: true,
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> settlementDetail(Entry e, Account c) async {
    if (classic) return _paymentDetail(e, c);
    final fee = book.records.values
        .where((a) => a.link == 'fee:${e.id}')
        .firstOrNull;
    final undo = e.link.startsWith('advance:')
        ? '恢复为支出'
        : e.settlementId != null
        ? '撤回这笔'
        : '';
    final ok = await panel<bool>(
      e.title,
      (ctx) => Column(
        children: [
          Center(
            child: SizedBox(
              width: 157,
              height: 228,
              child: _Face(day: e.day, items: [e], hidden: hidden),
            ),
          ),
          const SizedBox(height: 15),
          _Section([
            _Option('从', null, value: book.nameOf(e.account)),
            _Option('到', null, value: book.nameOf(e.to)),
            _Option('发生时间', null, value: '${stamp(dateAt(e.day))} ${e.time}'),
            if (fee != null)
              _Option('利息和费用', null, value: visibleCash(fee.raw, fee.unit)),
            if (e.note.isNotEmpty) _Option('备注', null, value: e.note),
          ], note: '本金不计收支'),
          if (undo.isNotEmpty)
            _Button(
              undo,
              () => Navigator.pop(ctx, true),
              fill: true,
              danger: true,
            ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final terms = e.advanceId == null
        ? const <Entry>[]
        : book.collectionPlans(c);
    if (!await confirmAction(
          '$undo？',
          fee != null
              ? '本金和关联费用会一起撤回。'
              : terms.isNotEmpty
              ? '同时取消这笔垫付的 ${terms.length} 个收款计划。金额重新计入支出，付款账户余额不变。'
              : '${e.title}  ${visibleCash(e.raw, e.unit)}',
          action: undo,
          danger: true,
        ) ||
        !mounted) {
      return;
    }
    try {
      if (e.settlementId != null) {
        change(() => book.reversePayment(e));
      } else {
        change(() => book.restoreExpense(e, c, cancelPlans: terms));
      }
    } on FormatException catch (ex) {
      notice(ex.message);
    }
  }
}
