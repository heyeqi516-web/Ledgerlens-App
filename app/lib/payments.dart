part of 'main.dart';

class _Payments extends ChangeNotifier {
  bool granted = false,
      configured = false,
      open = false,
      busy = false,
      again = false,
      full = false;
  List<PaymentReceipt> rows = [];
  String message = '';
  final cards = <String, String>{};
  PaymentReceipt selected(PaymentReceipt row) => row.forAccount(cards[row.id]);
  final choices = <String, Category>{};
  void update() => notifyListeners();
  static String nonce() {
    final rng = math.Random.secure();
    return List.generate(
      16,
      (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }
}

extension _PaymentActions on _OverviewState {
  String get _paymentScope => book.options['payment.scope'] as String? ?? '';
  bool get _paymentsAllowed =>
      !book.demo &&
      widget.library != null &&
      identical(widget.library?.book, book);

  Future<void> refreshPayments({bool force = false}) async {
    if (!mounted || !_paymentsAllowed || (!force && _paymentScope.isEmpty)) {
      return;
    }
    final state = payments;
    if (state.busy) {
      state.again = true;
      return;
    }
    state.busy = true;
    final original = book;
    final scope = _paymentScope;
    try {
      final data = await device.invokeMapMethod<String, dynamic>(
        'paymentRead',
        scope,
      );
      if (!mounted ||
          data == null ||
          !identical(book, original) ||
          !_paymentsAllowed ||
          scope != _paymentScope) {
        return;
      }
      state.granted = data['granted'] == true;
      state.configured = data['configured'] == true;
      state.full = data['full'] == true;
      final raw = jsonDecode(data['rows'] as String) as List;
      final incoming =
          raw.map(PaymentReceipt.read).whereType<PaymentReceipt>().toList();
      final consumed = <String>[];
      int added = 0;
      final notices = <(Entry, String)>[];
      final known = state.rows.map((r) => r.id).toSet();
      final pending = <PaymentReceipt>[];
      for (final row in incoming) {
        if (!row.processed(book) &&
            state.granted &&
            state.configured &&
            !diskIssue &&
            !state.cards.containsKey(row.id) &&
            !state.choices.containsKey(row.id) &&
            row.canPost(book)) {
          try {
            notices.add((row.post(book), row.label));
            added++;
          } on FormatException {
            state.message = '有记录需确认';
          }
        }
        if (row.processed(book)) {
          consumed.add(row.id);
        } else {
          pending.add(row);
        }
      }
      state.rows = pending;
      if (pending.isEmpty) {
        await _reminderCall('clearReview');
      }
      final ids = pending.map((p) => p.id).toSet();
      state.choices.removeWhere((k, _) => !ids.contains(k));
      state.cards.removeWhere((k, _) => !ids.contains(k));
      if (added > 0) {
        ledgerRevision.value = book.revision;
        change(() {}, local: true);
      }
      if (consumed.isNotEmpty) {
        if (!await _saveReceipts(original, scope, consumed)) {
          if (mounted && identical(book, original) && diskIssue) {
            await _postMessage('failure');
          }
          return;
        }
      }
      if (!mounted || !identical(book, original)) return;
      if (added > 0) {
        state.message = '已记入 $added 笔';
        for (final (e, source) in notices) {
          if (!mounted || !identical(book, original)) return;
          await _postMessage('success', entry: e, platform: source);
        }
      }
      for (final row in pending.where((r) => !known.contains(r.id))) {
        if (!mounted || !identical(book, original)) return;
        await _postMessage(
          row.possibleDuplicate(book) ? 'duplicate' : 'review',
          fingerprint: row.id.hashCode.toString(),
        );
      }
      if (!state.open &&
          !hidden &&
          !force &&
          (added > 0 || pending.isNotEmpty)) {
        notice(
          pending.isNotEmpty ? '支付通知 · ${pending.length} 笔待确认' : '已记入 $added 笔',
        );
      }
    } on Exception {
      state.message = '暂时无法读取支付通知';
    } finally {
      state.busy = false;
      if (mounted) {
        state.update();
        if (state.again) {
          state.again = false;
          unawaited(refreshPayments(force: true));
        }
      }
    }
  }

  Future<void> _paymentSetting(String key, dynamic value) async {
    if (payments.busy || !_paymentsAllowed) return;
    final original = book;
    final opts = book.options;
    if (key == 'payment.auto' && value == true) {
      if (!payments.granted || !payments.configured) return;
      final approved = await archiveConfirm(
        '自动记入支付支出？',
        '仅处理开启后能识别商户和金额的人民币支付。通知可能不准确，疑似重复仍需确认。',
        '开启',
      );
      if (!approved ||
          !mounted ||
          !identical(original, book) ||
          payments.busy ||
          !_paymentsAllowed) {
        return;
      }
    }
    payments.busy = true;
    payments.update();
    try {
      opts['payment.scope'] ??= _Payments.nonce();
      opts['payment.grant'] = _Payments.nonce();
      opts[key] = value;
      if (key != 'payment.auto') opts['payment.auto'] = false;
      final ok = await persist();
      if (!mounted || !identical(original, book)) return;
      if (!ok) {
        payments.message = '设置未保存，请重试';
        return;
      }
      await device.invokeMethod<void>('paymentConfig', {
        'scope': _paymentScope,
        'grant': opts['payment.grant'],
        'wx': opts['payment.wx'] == true,
        'ali': opts['payment.ali'] == true,
      });
      payments.message = '';
    } on Exception {
      payments.message = '请重新设置通知来源';
    } finally {
      payments.busy = false;
      if (mounted) await refreshPayments(force: true);
    }
  }

  // Never acknowledge a notification until the matching entry (or ignore
  // marker) is on disk. A later read retries acknowledgement by id.
  Future<bool> _saveReceipts(
    LedgerBook origin,
    String scope,
    List<String> ids,
  ) async {
    final ok = await persist();
    if (!mounted || !identical(book, origin) || _paymentScope != scope) {
      return false;
    }
    if (!ok) {
      payments.message = '未保存，请重试';
      return false;
    }
    await device.invokeMethod<void>('paymentConsume', {
      'scope': scope,
      'ids': ids,
    });
    return true;
  }

  Future<void> reviewPayment(PaymentReceipt row, bool accept) async {
    if (payments.busy || !_paymentsAllowed || hidden || diskIssue) return;
    final original = book;
    final version = book.revision;
    final selected = payments.selected(row);
    final similar = selected.match(book);
    if (accept && similar != null) {
      final keep = await reviewMatch(selected.candidate(book), similar);
      if (keep == null) return;
      accept = keep;
    } else if (accept &&
        row.possibleDuplicate(book) &&
        !await archiveConfirm('有同额周期账单', '确认这是另一笔支出？', '仍然记入')) {
      return;
    }
    if (book.revision != version) {
      if (mounted) notice('账本已更新，请重新核对');
      return;
    }
    if (!mounted ||
        !identical(original, book) ||
        payments.busy ||
        hidden ||
        row.processed(book) ||
        !payments.rows.contains(row) ||
        !_paymentsAllowed) {
      return;
    }
    payments.busy = true;
    payments.update();
    try {
      if (accept) {
        selected.post(book, selected: payments.choices[row.id]);
        ledgerRevision.value = book.revision;
        change(() {}, local: true);
      } else {
        row.mark(book);
      }
      if (await _saveReceipts(original, _paymentScope, [row.id])) {
        payments.message = accept ? '已记入' : '已忽略';
        if (payments.rows.every((r) => r.processed(book))) {
          await _reminderCall('clearReview');
        }
      }
    } on FormatException catch (e) {
      payments.message = e.message;
    } on PlatformException {
      payments.message = '已保存，待刷新通知';
    } finally {
      payments.busy = false;
      if (mounted) await refreshPayments(force: true);
    }
  }

  Future<void> paymentPage() async {
    payments.open = true;
    unawaited(refreshPayments(force: true));
    try {
      await surface<void>(
        (_) => ListenableBuilder(
          listenable: payments,
          builder: (ctx, _) => watchPrivacy(paymentBody),
        ),
        routeName: 'notifications',
      );
    } finally {
      payments.open = false;
    }
  }

  Widget paymentBody(BuildContext ctx) {
    final p = payments;
    final warning =
        ctx.dark ? const Color(0xffffce85) : const Color(0xff78420b);
    final on =
        book.options['payment.wx'] == true ||
        book.options['payment.ali'] == true;
    final active = on && p.granted && p.configured;
    final accounts = book.activeAccounts.where(PaymentReceipt.usable).toList();
    Future<void> choose(String source) async {
      final value = await settlementCard(
        book.options['payment.$source.account'] as String? ?? '',
      );
      if (mounted && value != null) {
        await _paymentSetting('payment.$source.account', value);
      }
    }

    Widget note(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(8, 7, 8, 12),
      child: Text(text, style: type(14, height: 1.5, color: ctx.secondary)),
    );
    Widget source(String id, String name) {
      final key = 'payment.$id';
      final enabled = book.options[key] == true;
      final account = book.options['$key.account'] as String? ?? '';
      return _Section([
        _ServiceRow(
          name,
          p.busy ? null : () => _paymentSetting(key, !enabled),
          key: Key('notice-$id'),
          on: enabled,
        ),
        if (enabled)
          _ServiceRow(
            '扣款账户',
            () => choose(id),
            value:
                account.isEmpty
                    ? '未绑定'
                    : accounts
                            .where((a) => a.id == account)
                            .firstOrNull
                            ?.name ??
                        '请重选',
          ),
      ]);
    }

    return Scaffold(
      backgroundColor: ctx.sheet,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
              child: Row(
                children: [
                  ActionIcon(
                    Icons.arrow_back_rounded,
                    '返回',
                    () => Navigator.pop(ctx),
                    fill: ctx.surface,
                    raised: true,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      ctx.uiLabel('支付通知记账'),
                      style: type(21, weight: strong, color: ctx.text),
                    ),
                  ),
                  if (_paymentsAllowed)
                    ActionIcon(
                      Icons.refresh_rounded,
                      '刷新',
                      () => refreshPayments(force: true),
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                children: [
                  Container(
                    key: const Key('payment-beta'),
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color:
                          ctx.dark
                              ? const Color(0xff382c1e)
                              : const Color(0xfffff2dc),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          size: 19,
                          color: warning,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            ctx.english
                                ? 'Beta · Some payments may be missed. Check your bills.'
                                : '测试中 · 可能漏记，请核对账单',
                            style: type(
                              14,
                              height: 1.4,
                              color: warning,
                              weight: strong,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!_paymentsAllowed) ...[
                    note('示例账本不接收支付通知。切换到个人账本后可开启。'),
                    _Section([
                      _ServiceRow('微信支付', null, value: '未开启'),
                      _ServiceRow('支付宝', null, value: '未开启'),
                    ]),
                  ] else ...[
                    if (p.message.isNotEmpty) note(p.message),
                    if (p.full) note('待确认队列已满，部分通知可能未记录，请核对账单。'),
                    _Section([
                      _ServiceRow(
                        '通知使用权',
                        () async {
                          final ok = await device.invokeMethod<bool>(
                            'paymentSettings',
                          );
                          if (ok != true && mounted) notice('请从系统设置打开通知使用权');
                        },
                        value: p.granted ? '已授权' : '去授权',
                        icon: Icons.notifications_none_rounded,
                      ),
                    ]),
                    note('系统授权范围包含所有通知。Ledger 只解析已开启来源的支付回执，保留时间、商户和金额。原文不保存。'),
                    source('wx', '微信支付'),
                    source('ali', '支付宝'),
                    if (on && !p.configured)
                      _ServiceRow(
                        '重新绑定本机',
                        () => _paymentSetting('payment.auto', false),
                      ),
                    if (on)
                      _Section([
                        _ServiceRow(
                          '自动入账',
                          active && !p.busy
                              ? () => _paymentSetting(
                                'payment.auto',
                                book.options['payment.auto'] != true,
                              )
                              : null,
                          on: active && book.options['payment.auto'] == true,
                        ),
                      ]),
                    note('默认先核对。开启自动入账后，后台识别明确的支付并保存；关闭时仅通知，确认后保存。修改来源或账户后需重新开启自动入账。'),
                    if (hidden)
                      note('金额已隐藏')
                    else if (p.rows.isNotEmpty) ...[
                      Text(
                        '待确认 · ${p.rows.length}',
                        style: type(18, color: ctx.text, weight: strong),
                      ),
                      for (final row in p.rows.take(20))
                        Container(
                          margin: const EdgeInsets.only(top: 10),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: ctx.surface,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                '${row.name.isEmpty ? row.label : row.name}   ${cash(row.fen, "CNY")}',
                                style: type(
                                  17,
                                  weight: strong,
                                  color: ctx.text,
                                ),
                              ),
                              note(
                                '${row.label} · ${stamp(row.time)} ${row.clock}',
                              ),
                              if (row.possibleDuplicate(book)) note('可能已记过'),
                              _ServiceRow(
                                p.cards.containsKey(row.id)
                                    ? '账户 · 仅本次'
                                    : '付款账户',
                                p.busy
                                    ? null
                                    : () async {
                                      final id = await settlementCard(
                                        p.selected(row).account(book),
                                      );
                                      if (!mounted ||
                                          id == null ||
                                          !p.rows.contains(row)) {
                                        return;
                                      }
                                      if (id == row.account(book)) {
                                        p.cards.remove(row.id);
                                      } else {
                                        p.cards[row.id] = id;
                                      }
                                      p.update();
                                    },
                                key: Key('once-${row.id}'),
                                value: book.nameOf(
                                  p.selected(row).account(book),
                                ),
                              ),
                              _ServiceRow(
                                '支出分类',
                                () async {
                                  final id = await pickPostingCategory(
                                    (p.choices[row.id] ?? row.category(book))
                                            ?.id ??
                                        '',
                                  );
                                  final item =
                                      id == null ? null : book.category(id);
                                  if (mounted && item != null) {
                                    p.choices[row.id] = item;
                                    p.update();
                                  }
                                },
                                value:
                                    (p.choices[row.id] ?? row.category(book))
                                        ?.name ??
                                    '请选择',
                              ),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  TextButton(
                                    onPressed:
                                        p.busy || diskIssue
                                            ? null
                                            : () => reviewPayment(row, false),
                                    child: const Text('忽略'),
                                  ),
                                  FilledButton(
                                    onPressed:
                                        p.busy || diskIssue
                                            ? null
                                            : () => reviewPayment(row, true),
                                    child: const Text('确认记入'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      if (p.rows.length > 20) note('先显示最早的 20 笔，处理后继续。'),
                    ] else if (active)
                      note('暂无待确认通知'),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
