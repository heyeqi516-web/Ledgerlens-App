part of 'main.dart';

extension _ClassicReceipts on _OverviewState {
  Future<String?> settlementCard(String selected) => serviceSheet<String>(
    (ctx) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _ChoiceItem(
          ctx.uiLabel('未绑定'),
          '',
          selected.isEmpty,
          () => Navigator.pop(ctx, ''),
        ),
        for (final a in book.activeAccounts.where(PaymentReceipt.usable))
          _ChoiceItem(
            a.name,
            '',
            selected == a.id,
            () => Navigator.pop(ctx, a.id),
            mark: _AccountEmblem(a, 30),
          ),
      ],
    ),
  );

  String _refundAccount(BuildContext ctx, String id) =>
      id.isEmpty ? ctx.uiLabel('未绑定') : book.nameOf(id);

  Future<void> returnPurchase(Entry purchase) async {
    final source = book;
    final available = purchase.raw - book.refunded(purchase.id);
    var amount = available,
        day = 0,
        time = clockTime(),
        account = purchase.account;
    final credits = source.existingCredits(purchase).toList();
    Entry? credit;
    Future<Entry?> chooseCredit() => serviceSheet<Entry>(
      (ctx) => watchPrivacy(
        (ctx) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(ctx.uiLabel('选择收入'), style: type(18, weight: strong)),
            ),
            SizedBox(
              height: MediaQuery.sizeOf(ctx).height * .48,
              child: ListView.builder(
                primary: false,
                itemCount: credits.length,
                itemBuilder: (ctx, i) {
                  final item = credits[i];
                  return _ServiceRow(
                    item.title,
                    () => Navigator.pop(ctx, item),
                    detail:
                        '${stamp(dateAt(item.day))} ${item.time} · ${_refundAccount(ctx, item.account)}',
                    value: visibleCash(item.raw, item.unit),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    String? error;
    var submitted = false;
    await serviceSheet<void>(
      (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => watchPrivacy(
          (ctx) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  ctx.uiLabel('登记退款'),
                  style: type(21, weight: strong),
                ),
              ),
              if (credit case final existing?) ...[
                _Section([
                  _ServiceRow(
                    existing.title,
                    () => refresh(() {
                      credit = null;
                      error = null;
                    }),
                    value: '取消关联',
                    detail:
                        '${stamp(dateAt(existing.day))} · ${_refundAccount(ctx, existing.account)}',
                  ),
                  _BillLine(
                    ctx.uiLabel('收支各减'),
                    visibleCash(existing.raw, existing.unit),
                  ),
                  _BillLine(ctx.uiLabel('账户余额'), ctx.uiLabel('不变')),
                ]),
              ] else ...[
                _Section([
                  _ServiceRow('退款金额', () async {
                    final n = await amountPanel(
                      ctx.uiLabel('退款金额'),
                      initial: amount,
                      note:
                          '${ctx.uiLabel('最多')} ${visibleCash(available, "CNY")}',
                    );
                    if (ctx.mounted && n != null) {
                      refresh(() {
                        amount = n;
                        error = null;
                      });
                    }
                  }, value: visibleCash(amount, 'CNY')),
                  _ServiceRow('退到哪里', () async {
                    final id = await settlementCard(account);
                    if (ctx.mounted && id != null) {
                      refresh(() {
                        account = id;
                        error = null;
                      });
                    }
                  }, value: book.nameOf(account)),
                  _ServiceRow('退款时间', () async {
                    final result = await classicDay(
                      day,
                      time,
                      ctx.uiLabel('退款时间'),
                    );
                    if (ctx.mounted && result != null) {
                      refresh(() {
                        day = result.$1;
                        time = result.$2;
                        error = null;
                      });
                    }
                  }, value: '${stamp(dateAt(day))} $time'),
                ]),
                if (credits.isNotEmpty)
                  _ServiceRow('关联已有收入', () async {
                    final selected = await chooseCredit();
                    if (selected != null && ctx.mounted) {
                      refresh(() {
                        credit = selected;
                        error = null;
                      });
                    }
                  }, icon: Icons.link_rounded),
              ],
              if (error != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    ctx.uiLabel(error!),
                    style: type(14, color: ctx.accent),
                  ),
                ),
              const SizedBox(height: 12),
              _Button(
                credit == null ? '确认退款' : '确认关联',
                () {
                  if (submitted || !mounted || !identical(book, source)) return;
                  try {
                    late Entry saved;
                    change(
                      () => saved = credit != null
                          ? source.linkCredit(purchase, credit!)
                          : source.refund(
                              purchase,
                              amount,
                              day: day,
                              time: time,
                              account: account,
                            ),
                    );
                    submitted = true;
                    Navigator.pop(ctx);
                    tick();
                    notice(
                      '已登记退款',
                      undo: () {
                        if (mounted && identical(book, source)) {
                          if (source.records[saved.id] != saved) return;
                          change(() {
                            if (saved.incomeLabels != null) {
                              source.unlinkCredit(saved);
                            } else {
                              source.withdraw(saved);
                            }
                          });
                        }
                      },
                    );
                  } on FormatException catch (ex) {
                    refresh(() => error = ex.message);
                  }
                },
                primary: true,
                fill: true,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> receipt(Entry original) async {
    String current = original.id;
    await surface<void>(
      (context) => StatefulBuilder(
        builder: (ctx, refresh) {
          final e = book.records[current] ?? original;
          final refunded = book.refunded(e.id);
          final refundable =
              book.ordinaryPurchase(e) && e.day <= 0 && refunded < e.raw;
          final kind = e.isRefund
              ? '退款'
              : e.transfer
              ? '转账'
              : e.correction
              ? '余额调整'
              : e.income
              ? '收入'
              : '支出';
          final label = book.labelOf(e);
          final date = dateAt(e.day);
          final dateCaption = '${shortDate(date)} ${week(date)} ${e.time}';
          final direction = '${book.nameOf(e.account)} → ${book.nameOf(e.to)}';
          final price = visibleCash(e.raw.abs(), e.unit);
          final foreign = e.unit != book.base;
          final booked = book.postedValue(e);
          final tint = _entryStyle(book, e).$1;
          final meta = e.isRefund
              ? '${ctx.uiLabel('退款')} · ${_refundAccount(ctx, e.account)}'
              : e.transfer
              ? direction
              : [
                  label,
                  if (e.account.isNotEmpty) book.nameOf(e.account),
                ].join(' · ');
          final similar = e.isRefund || refunded > 0
              ? <Entry>[]
              : book.all
                    .where(
                      (v) =>
                          v.flow == e.flow &&
                          // Linked fees, advances and repayments have their own
                          // reversal workflow. Never expose them to direct edits.
                          v.link.isEmpty &&
                          (e.transfer
                              ? (v.account == e.account && v.to == e.to)
                              : (v.title == e.title && !v.correction)),
                    )
                    .toList();
          String similarTotal() {
            final count = '${similar.length} 笔';
            if (hidden) return count;
            final missing = similar
                .where((row) => book.postedValue(row) == null)
                .length;
            return [
              count,
              if (missing != similar.length)
                book.displayUnits(book.postedTotal(similar)),
              if (missing > 0) '$missing 笔未折合',
              if (similar.any(book.estimatesPosted)) '部分按现价估算',
            ].join(' · ');
          }

          Future<void> update(Future<void> Function() go) async {
            await go();
            if (!mounted || !ctx.mounted) return;
            final after = book.records[current];
            if (after != null && after.advanceId == null) {
              refresh(() {});
            } else {
              Navigator.pop(ctx);
            }
          }

          void changeItem() => update(() => edit(original: e));
          // A booked row survives the details sheet and process death. The
          // action follows its stored occurrence, never the next due date.
          final occurrence = e.occurrence;
          final planned =
              occurrence.isNotEmpty &&
              e.link.isEmpty &&
              book.linked[occurrence] == e.id &&
              book.plans.containsKey(occurrence.split('@').first);
          final relinked = e.incomeLabels != null;
          final action = relinked
              ? ctx.uiLabel('解除关联')
              : e.isRefund
              ? ctx.uiLabel('撤销退款')
              : planned
              ? '撤销本期'
              : '删除';
          Future<void> remove() async {
            if (book.hasRefunds(e)) {
              notice('请先撤销退款');
              return;
            }
            final source = book;
            final fee = e.transfer ? source.feeOf(e) : null;
            final ok = await showDialog<bool>(
              context: ctx,
              builder: (dialog) => AlertDialog(
                backgroundColor: ctx.dark
                    ? const Color(0xff252529)
                    : ctx.surface,
                title: Text(
                  relinked
                      ? ctx.uiLabel('恢复为收入？')
                      : e.isRefund
                      ? ctx.uiLabel('撤销退款？')
                      : planned
                      ? '撤销本期入账？'
                      : '删除这笔记录？',
                  style: type(18.5, weight: strong),
                ),
                content: Text(
                  relinked
                      ? ctx.uiLabel('账户余额不变')
                      : e.isRefund
                      ? ctx.uiLabel(e.account.isEmpty ? '将移除这笔退款' : '账户余额将恢复')
                      : planned
                      ? '计划日期  ${occurrence.split('@').last}\n${fee != null
                            ? '这笔转账和手续费会一起撤回。'
                            : e.transfer
                            ? '转出和到账会一起撤回。'
                            : '只撤回这一笔，其他期次不变。'}'
                      : e.account.isEmpty
                      ? '这笔记录将从账本移除。'
                      : '删除后账户余额会跟着变回去。',
                  style: type(15, color: ctx.secondary, height: 1.5),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialog),
                    child: Text(
                      ctx.uiLabel('保留'),
                      style: type(14.6, color: ctx.link),
                    ),
                  ),
                  TextButton(
                    key: const Key('confirm-remove-entry'),
                    onPressed: () => Navigator.pop(dialog, true),
                    child: Text(
                      action,
                      style: type(14.6, color: ctx.accent, weight: strong),
                    ),
                  ),
                ],
              ),
            );
            if (ok != true || !mounted || !ctx.mounted) return;
            if (!identical(source, book) ||
                !identical(source.records[e.id], e) ||
                (e.transfer && !identical(fee, source.feeOf(e))) ||
                (planned && source.linked[occurrence] != e.id)) {
              notice('记录已变化，请重新打开');
              return;
            }
            if (relinked) {
              late Entry income;
              change(() => income = source.unlinkCredit(e));
              refresh(() => current = income.id);
              notice('已恢复为收入');
              return;
            }
            late Entries removed;
            change(() => removed = source.withdraw(e));
            Navigator.pop(ctx);

            void restore() {
              if (!mounted || !identical(source, book)) return;
              var ok = false;
              change(() => ok = source.reinstate(removed));
              if (!ok) {
                notice('记录已变化，请核对流水');
              } else if (planned) {
                tick();
              }
            }

            if (planned) {
              tick();
              tell('已撤销本期入账', action: restore, label: '恢复');
            } else {
              notice(e.isRefund ? '已撤销退款' : '记录已删除', undo: restore);
            }
          }

          Widget card(String text, String key) {
            final a = book.card(key);
            return _BillLine(
              text,
              book.nameOf(key),
              icon: a == null ? null : _AccountEmblem(a, 19),
            );
          }

          return _BillPage(
            [
              _BillTicket(
                logo: _EntryIcon(book, e, size: 80, large: true),
                title: e.transfer ? kind : e.title,
                subtitle: dateCaption,
                raw: (booked ?? e.raw).abs(),
                code: booked == null ? e.unit : book.base,
                hidden: hidden,
                detail: booked == null
                    ? '未折合'
                    : foreign
                    ? price
                    : e.transfer
                    ? direction
                    : label,
              ),
              _BillStrip(meta, [
                if (!e.correction && !e.isRefund) ...[
                  (
                    '再记一笔',
                    Icons.repeat_rounded,
                    () => update(() => edit(template: e, date: 0)),
                  ),
                  if (refundable)
                    (
                      ctx.uiLabel('登记退款'),
                      Icons.undo_rounded,
                      () => update(() => returnPurchase(e)),
                    ),
                ],
                (
                  action,
                  planned ? Icons.undo_rounded : Icons.delete_outline_rounded,
                  remove,
                ),
              ]),
              _BillBlock([
                _BillLine(
                  ctx.uiLabel('金额'),
                  e.correction ? e.amount(hidden) : price,
                ),
                _BillLine(ctx.uiLabel('类型'), ctx.uiLabel(kind)),
                if (refunded > 0) ...[
                  _BillLine(ctx.uiLabel('已退款'), visibleCash(refunded, e.unit)),
                  _BillLine(
                    ctx.uiLabel('实付'),
                    visibleCash(e.raw - refunded, e.unit),
                  ),
                ],
                if (e.counts) _BillLine('分类', label),
                if (e.incomeLabels case final prior?)
                  _BillLine(ctx.uiLabel('原收入'), prior.title),
                if (e.account.isNotEmpty)
                  card(e.transfer ? '转出' : '账户', e.account),
                if (e.transfer) ...[
                  card('转入', e.to),
                  _BillLine('到账', visibleCash(e.received, e.targetUnit)),
                  if (!hidden && e.unit != e.targetUnit && e.raw != 0)
                    _BillLine(
                      '成交汇率',
                      e.dealRate?.caption ??
                          '1 ${e.unit} ≈ ${(e.received / e.raw * math.pow(10, places(e.unit) - places(e.targetUnit))).toStringAsPrecision(7)} ${e.targetUnit}',
                    ),
                ],
                if (book.feeOf(e) case final fee?)
                  _BillLine('手续费', visibleCash(fee.raw, fee.unit)),
                if (foreign)
                  _BillLine(
                    !hidden && booked != null && book.estimatesPosted(e)
                        ? '按现价估算'
                        : '折合',
                    booked == null
                        ? '未折合'
                        : visibleCash(booked.abs(), book.base),
                  ),
                if (e.billPrice case final price?)
                  _BillLine('账单原价', visibleCash(price.raw, price.unit)),
                _BillLine('时间', '${date.year}年$dateCaption'),
                if (e.note.isNotEmpty) _BillLine('备注', e.note),
                if (e.occurrence.isNotEmpty)
                  _BillLine('计划日期', e.occurrence.split('@').last),
                if (!e.transfer && !e.correction && e.title.trim().isNotEmpty)
                  titleMarkRow(e.title),
              ]),
              if (refunded > 0 || e.isRefund)
                _Section([
                  if (e.isRefund)
                    _ServiceRow(
                      '查看原单',
                      () => refresh(() => current = e.refundOf!),
                    ),
                  for (final r in book.refundsOf(e))
                    _ServiceRow(
                      '${stamp(dateAt(r.day))} · ${ctx.uiLabel('退款')}',
                      () => refresh(() => current = r.id),
                      value: visibleCash(r.raw.abs(), r.unit),
                    ),
                ]),
              if (!e.isRefund && !book.hasRefunds(e) && similar.length > 1) ...[
                _BillHeading(e.transfer ? '同样的转账' : e.title, similarTotal()),
                SizedBox(
                  height: 132,
                  child: ListView.separated(
                    key: ValueKey('similar-$current'),
                    scrollDirection: Axis.horizontal,
                    reverse: true,
                    clipBehavior: Clip.none,
                    itemCount: similar.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (ctx, i) {
                      final item = similar[i];
                      final selected = item.id == current;
                      return GestureDetector(
                        onTap: selected
                            ? null
                            : () {
                                tick();
                                refresh(() => current = item.id);
                              },
                        child: PhysicalShape(
                          elevation: 3,
                          shadowColor: Colors.black.withValues(alpha: .11),
                          color: selected ? ctx.sheet : ctx.surface,
                          clipper: const _ReceiptMiniCut(),
                          clipBehavior: Clip.antiAlias,
                          child: SizedBox(
                            width: 103,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              child: Column(
                                children: [
                                  const SizedBox(height: 15),
                                  fitText(
                                    item.day == 0
                                        ? '今天'
                                        : shortDate(dateAt(item.day)),
                                    type(14, weight: strong),
                                  ),
                                  const SizedBox(height: 4),
                                  fitText(
                                    selected ? '这一笔' : item.time,
                                    type(12, color: ctx.secondary),
                                  ),
                                  const SizedBox(height: 13),
                                  fitText(
                                    visibleCash(item.raw.abs(), item.unit),
                                    type(16.5, weight: strong),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
              if (book.canAdvance(e)) ...[
                const SizedBox(height: 15),
                _Button(
                  '标为垫付',
                  () => update(() => newDebt(advance: e)),
                  fill: true,
                  icon: Icons.receipt_outlined,
                ),
              ],
            ],
            tint: tint,
            edit: e.correction || e.isRefund ? null : changeItem,
          );
        },
      ),
      routeName: 'receipt',
    );
  }
}

class _ReceiptMiniCut extends CustomClipper<Path> {
  const _ReceiptMiniCut();
  @override
  Path getClip(Size s) {
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(20)),
      );
    for (final x in [0.0, s.width]) {
      path.addOval(
        Rect.fromCircle(center: Offset(x, s.height * .43), radius: 7.5),
      );
    }
    return path;
  }

  @override
  bool shouldReclip(_ReceiptMiniCut old) => false;
}
