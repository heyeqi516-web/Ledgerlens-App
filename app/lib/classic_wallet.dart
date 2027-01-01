part of 'main.dart';

enum _WalletPart { heading, eye, net, gaps, actions, totals }

/// A local card gesture doesn't change the ledger. Keep the unchanged rows
/// mounted across that gesture, and discard them with their wallet.
class _WalletView extends StatefulWidget {
  const _WalletView(this.owner, {required super.key});
  final _OverviewState owner;

  @override
  State<_WalletView> createState() => _WalletViewState();
}

class _WalletViewState extends State<_WalletView> {
  final _rows = <_WalletPart, Widget>{};
  Object? _version;
  Account? _card;
  Account? _detail;
  Forecast? _preview;
  bool? _unsealed;
  Widget keep(_WalletPart key, Widget Function() build) =>
      _rows.putIfAbsent(key, () => RepaintBoundary(child: build()));

  // Account focus belongs to this tab. It doesn't change any amount or
  // preference and doesn't need a new navigation shell.
  void choose(String? name) {
    final host = widget.owner;
    host.meter.mark('切换账户');
    if (name != null) host.press();
    setState(() => host.account = name == host.account ? null : name);
  }

  int get billEnd => widget.owner.book.cardBillEnd;

  Forecast projection(Account card) {
    if (widget.owner.studio) {
      return _preview ??= widget.owner.book.forecast(card, 30);
    }
    return _preview ??=
        widget.owner.gapCards[card] ??
        widget.owner.book.forecast(card, billEnd);
  }

  void select(Account? current) {
    _card = current;
    // The heading targets the current selection. Its last detail can still
    // be reused after closing, until the book, privacy or account changes.
    if (current == null || current == _detail) return;
    _rows.remove(_WalletPart.actions);
    _rows.remove(_WalletPart.totals);
    _detail = current;
    _preview = null;
  }

  @override
  Widget build(BuildContext context) {
    final host = widget.owner;
    final version = (
      host.book,
      host.book.revision,
      today,
      host.viewEpoch,
      host.hidden,
      host.cardFilm,
      host.reduce,
      Theme.of(context),
      MediaQuery.sizeOf(context),
      MediaQuery.textScalerOf(context),
    );
    if (version != _version) {
      _version = version;
      _rows.clear();
      _card = null;
      _detail = null;
      _preview = null;
    }
    if (_unsealed != host.unveiled.isNotEmpty) {
      _unsealed = host.unveiled.isNotEmpty;
      _rows.remove(_WalletPart.eye);
      _rows.remove(_WalletPart.gaps);
    }
    return host._walletContent(this);
  }
}

extension _ClassicPocket on _OverviewState {
  bool covered(Account a) => cardFilm && !unveiled.contains(a.id);
  void sealCard(Account a, bool show) {
    if (hidden || !cardFilm) return;
    if (show) {
      confirmHaptic();
    } else {
      press();
    }
    change(() {
      if (show) {
        unveiled.add(a.id);
      } else {
        unveiled.remove(a.id);
      }
    }, local: true);
  }

  Widget classicWallet() => _WalletView(this, key: ValueKey(book));

  // This is the amount still owed, not the negative side of net worth.
  // Excluding a card from assets does not make its repayments disappear.
  List<Account> get _openDebts => book.obligations
      .where((a) => !a.type.claim && book.outstanding(a) > 0)
      .toList();

  String _debtTotal(List<Account> debts, {bool compact = false}) {
    if (hidden || debts.any((a) => !a.type.receivableOrDebt && covered(a))) {
      return '••••';
    }
    var total = 0;
    for (final a in debts) {
      final converted = book.convert(book.outstanding(a), a.unit);
      if (converted == null) return context.english ? 'Rate needed' : '待补报价';
      total += converted;
    }
    return book.showTotal(total, compact: compact);
  }

  Widget _walletContent(_WalletViewState view) {
    final accounts = book.usable;
    final selection = accounts.indexWhere((a) => a.id == account);
    final focus = selection < 0 ? null : accounts[selection];
    final lone = accounts.length == 1 ? accounts.first : null;
    final active = focus ?? lone;
    view.select(active);
    // Focusing a pass keeps the existing header. Don't redo the currency
    // conversions unless a header row actually needs fresh totals.
    late final sum = book.position();
    late final gaps = gapCards;
    final dark = context.dark;
    final surface = studio
        ? context.sheet
        : dark
        ? const Color(0xff0c0c0e)
        : const Color(0xfff3f3f6);
    final tint = studio
        ? (dark ? const Color(0xff132137) : const Color(0xffe9f2fc))
        : dark
        ? const Color(0xff192138)
        : const Color(0xffdbe4f9);
    final circle = dark
        ? Colors.white.withValues(alpha: .07)
        : Colors.white.withValues(alpha: .87);
    final bottom = MediaQuery.paddingOf(context).bottom;
    final masked = hidden || active != null && covered(active);
    late final net = sum.net;
    late final debts = _openDebts;
    late final owed = book.obligations
        .where((a) => a.type.claim && book.outstanding(a) > 0)
        .toList();

    Widget line(String title, String detail, VoidCallback open) =>
        MergeSemantics(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: open,
            child: group(title, detail, open),
          ),
        );
    Widget note(Widget child, {VoidCallback? open}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Semantics(
        button: open == null ? null : true,
        child: GestureDetector(
          onTap: open,
          child: Container(
            padding: const EdgeInsets.all(17),
            decoration: BoxDecoration(
              color: context.surface,
              borderRadius: BorderRadius.circular(23),
            ),
            child: child,
          ),
        ),
      ),
    );
    final compact = MediaQuery.sizeOf(context).width < 340;
    void manage() {
      // The heading can outlive the selected pass.
      final selected = view._card;
      if (selected == null) {
        accountsPage();
      } else {
        accountActions(selected);
      }
    }

    Widget tag(String s, {VoidCallback? onTap, IconData? icon}) =>
        GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: _TapArea(
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(17),
                color: icon == null
                    ? context.text.withValues(alpha: .085)
                    : context.dark
                    ? const Color(0xff344963)
                    : const Color(0xffe1ebf8),
              ),
              padding: EdgeInsets.symmetric(
                horizontal: icon == null ? 10 : 8,
                vertical: icon == null ? 7 : 5,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, color: context.text, size: 15),
                    const SizedBox(width: 5),
                  ],
                  Flexible(
                    child: fitText(
                      s,
                      type(
                        13,
                        color: icon == null ? context.secondary : context.text,
                        weight: icon == null ? FontWeight.w500 : semibold,
                      ),
                    ),
                  ),
                  if (icon == null)
                    Icon(
                      Icons.expand_more_rounded,
                      size: 15,
                      color: context.secondary,
                    ),
                ],
              ),
            ),
          ),
        );
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [tint, surface, surface],
          stops: const [0, .735, 1],
        ),
      ),
      child: SafeArea(
        bottom: false,
        // The cards alone usually fill the viewport. Mount each debt and
        // voucher as it approaches the screen instead of laying out the
        // entire ledger tail during the incoming tab's first frame.
        child: ListView(
          key: const PageStorageKey('classic-wallet'),
          controller: pages[4],
          physics: const ClampingScrollPhysics(),
          scrollCacheExtent: const ScrollCacheExtent.pixels(64),
          addAutomaticKeepAlives: false,
          addRepaintBoundaries: false,
          padding: EdgeInsets.only(bottom: bottom + 104),
          children: [
            // Keep the totals and their passes together while scrolling the
            // stack. Only the journal below it needs independent lifetimes.
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                view.keep(
                  _WalletPart.heading,
                  () => Padding(
                    padding: const EdgeInsets.fromLTRB(21, 10, 17, 0),
                    child: Row(
                      children: [
                        Expanded(
                          child: fitText(
                            context.uiLabel('钱包'),
                            type(
                              studio ? 31 : 33,
                              weight: studio ? strong : FontWeight.w900,
                            ),
                            alignment: Alignment.centerLeft,
                          ),
                        ),
                        if (studio) ...[
                          ActionIcon(
                            Icons.show_chart_rounded,
                            '余额推演',
                            () => cashView(),
                            key: const Key('g-outlook'),
                            raised: true,
                            fill: circle,
                            size: 22,
                          ),
                          const SizedBox(width: 11),
                        ],
                        if (studio ||
                            compact ||
                            MediaQuery.textScalerOf(context).scale(14) > 18)
                          ActionIcon(
                            Icons.manage_accounts_outlined,
                            '账户管理',
                            manage,
                            key: const Key('wallet-manage'),
                            raised: true,
                            fill: circle,
                            size: 22,
                          )
                        else
                          TextButton(
                            key: const Key('wallet-manage'),
                            onPressed: manage,
                            child: Text(
                              context.uiLabel('账户管理'),
                              style: type(
                                14,
                                color: context.link,
                                weight: semibold,
                              ),
                            ),
                          ),
                        const SizedBox(width: 8),
                        ActionIcon(
                          Icons.settings_outlined,
                          '设置',
                          settings,
                          raised: true,
                          fill: circle,
                          size: 22,
                        ),
                        const SizedBox(width: 11),
                        ActionIcon(
                          Icons.add_rounded,
                          '添加账户',
                          () => editAccount(),
                          raised: true,
                          fill: circle,
                          size: 25,
                        ),
                      ],
                    ),
                  ),
                ),
                view.keep(
                  _WalletPart.eye,
                  () => Padding(
                    padding: const EdgeInsets.fromLTRB(22, 0, 21, 0),
                    child: Row(
                      children: [
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => change(() => hidden = !hidden),
                          child: Semantics(
                            button: true,
                            label: hidden ? '显示金额' : '隐藏金额',
                            child: SizedBox(
                              height: 48,
                              child: FittedBox(
                                alignment: Alignment.centerLeft,
                                fit: BoxFit.scaleDown,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      context.uiLabel('净资产'),
                                      style: type(13, color: context.secondary),
                                    ),
                                    const SizedBox(width: 7),
                                    Icon(
                                      hidden
                                          ? Icons.visibility_off_outlined
                                          : Icons.visibility_outlined,
                                      size: 15,
                                      color: context.secondary,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (unveiled.isNotEmpty && cardFilm)
                          tag(
                            '贴回膜',
                            onTap: () => change(unveiled.clear, local: true),
                            icon: Icons.layers_outlined,
                          ),
                      ],
                    ),
                  ),
                ),
                view.keep(
                  _WalletPart.net,
                  () => Padding(
                    padding: const EdgeInsets.fromLTRB(22, 0, 21, 0),
                    child: Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: accountsPage,
                            child: SizedBox(
                              height: 48,
                              child: Amount(
                                net.abs(),
                                unit: book.base,
                                sign: net < 0 ? '−' : '',
                                size: 39,
                                hidden: hidden,
                                align: Alignment.centerLeft,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: compact ? 86 : 110,
                          ),
                          child: tag(
                            context.english
                                ? book.base
                                : '按${currencies[book.base] ?? book.base}算',
                            onTap: selectBase,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                view.keep(
                  _WalletPart.gaps,
                  () => studio
                      ? _StudioCapital(host: this)
                      : Semantics(
                          button: true,
                          child: GestureDetector(
                            key: const Key('wallet-accounts-status'),
                            behavior: HitTestBehavior.opaque,
                            onTap: gaps.isEmpty ? accountsPage : gapList,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 48),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  22,
                                  5,
                                  20,
                                  7,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Wrap(
                                        spacing: 12,
                                        runSpacing: 4,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            context.english
                                                ? '${accounts.length} ${accounts.length == 1 ? "account" : "accounts"}'
                                                : '${accounts.length} 个账户',
                                            style: type(
                                              13.5,
                                              color: context.secondary,
                                            ),
                                          ),
                                          if (gaps.isNotEmpty)
                                            Text(
                                              context.english
                                                  ? 'Low balance · ${gaps.length}'
                                                  : '${gaps.length} 张卡余额不足',
                                              style: type(
                                                13.5,
                                                color: context.secondary,
                                              ),
                                            ),
                                          if (gaps.isNotEmpty &&
                                              !hidden &&
                                              !gaps.keys.any(covered))
                                            FittedBox(
                                              fit: BoxFit.scaleDown,
                                              child: Text(
                                                context.english
                                                    ? 'Short ${book.showTotal(gapTotal())}'
                                                    : '缺 ${book.showTotal(gapTotal())}',
                                                style: type(
                                                  13.5,
                                                  weight: strong,
                                                  color: context.accent,
                                                ),
                                              ),
                                            ),
                                          if (sum.missing.isNotEmpty)
                                            Text(
                                              context.english
                                                  ? 'Not converted · ${sum.missing.join(", ")}'
                                                  : '${sum.missing.join('、')} 未折合',
                                              style: type(
                                                13,
                                                color: context.accent,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      size: 18,
                                      color: context.secondary,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                ),
                if (accounts.isEmpty)
                  note(
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      child: Column(
                        children: [
                          Icon(
                            Icons.credit_card_rounded,
                            size: 31,
                            color: context.secondary,
                          ),
                          const SizedBox(height: 13),
                          Text(
                            context.uiLabel('添加第一个账户'),
                            style: type(16, weight: strong),
                          ),
                        ],
                      ),
                    ),
                    open: () => editAccount(),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: _StackedAccounts(
                      key: ValueKey((
                        book,
                        accounts.map((a) => a.id).join('\x00'),
                      )),
                      owner: this,
                      cards: [for (final a in accounts) _AccountDesign(a)],
                      selected: selection,
                      choose: (id) {
                        if (id != null && id == account) {
                          view.choose(id);
                        } else if (accounts.length == 1) {
                          accountActions(accounts.first);
                        } else {
                          view.choose(id);
                          final scroll = pages[4];
                          if (scroll != null &&
                              scroll.hasClients &&
                              scroll.offset != 0) {
                            toTop(4);
                          }
                        }
                      },
                      hidden: hidden,
                      reduce: reduce,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            if (active != null)
              ..._selectedAccount(active, masked, view)
            else ...[
              if (debts.isNotEmpty)
                line(
                  '欠款',
                  '${debts.length} 笔  ·  还欠 ${_debtTotal(debts, compact: true)}',
                  debtPage,
                ),
              for (final a in debts.where((a) => a.type.receivableOrDebt))
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Builder(builder: (_) => debtRow(a)),
                ),
              if (owed.isNotEmpty) ...[
                line(
                  '别人欠我',
                  '${owed.length} 笔',
                  () => debtPage(receivable: true),
                ),
                for (final a in owed)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Builder(builder: (_) => debtRow(a)),
                  ),
              ],
              if (debts.isEmpty && owed.isEmpty)
                note(
                  Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: const Color(0x22e98445),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(
                          Icons.request_quote_outlined,
                          color: Color(0xffdf8846),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          context.uiLabel('记一笔欠款'),
                          style: type(16, weight: semibold),
                        ),
                      ),
                      Icon(Icons.add_rounded, color: context.secondary),
                    ],
                  ),
                  open: newDebt,
                ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> gapList() => panel<void>(
    context.uiLabel('账单缺口'),
    (_) => watchLedger((ctx) {
      final gaps = gapCards;
      return Column(
        children: [
          if (gaps.isEmpty)
            emptyMessage(ctx.english ? 'All bills covered' : '暂无缺口'),
          for (final gap in gaps.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _gapCard(ctx, gap.key, gap.value),
            ),
        ],
      );
    }),
  );

  Widget _gapCard(BuildContext ctx, Account card, Forecast f) {
    final en = ctx.english;
    final tone = ctx.dark ? const Color(0xffffa381) : const Color(0xffb23e0b);
    final short = f.firstShortage ?? 0;
    final date = en
        ? MaterialLocalizations.of(ctx).formatShortDate(dateAt(short))
        : shortDate(dateAt(short));
    final Entry? cause = f.initial < 0
        ? null
        : f.steps.where((s) => s.balance < 0).firstOrNull?.entry;
    final label = en ? 'First shortfall' : '首次不足';
    final masked = covered(card);
    final amount = hidden || masked ? '••••' : cash(f.gap, card.unit);
    final until = book.cardBillEnd;
    return _BillBlock([
      Semantics(
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          key: Key('gap-forecast-${card.id}'),
          onTap: () => forecastPage(card),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 15),
            child: Column(
              children: [
                Row(
                  children: [
                    _AccountEmblem(card, 36),
                    const SizedBox(width: 10),
                    Expanded(
                      child: fitText(
                        card.name,
                        type(16, weight: strong),
                        alignment: Alignment.centerLeft,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          fitText(
                            en ? 'Max shortfall' : '最大缺口',
                            type(12.5, color: ctx.secondary),
                            alignment: Alignment.centerRight,
                          ),
                          fitText(
                            amount,
                            type(
                              19,
                              color: hidden ? ctx.text : tone,
                              weight: strong,
                            ),
                            alignment: Alignment.centerRight,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 5),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: ctx.secondary,
                      size: 18,
                    ),
                  ],
                ),
                if (!hidden) ...[
                  if (masked)
                    KeyedSubtree(
                      key: Key('gap-plot-${card.id}'),
                      child: _WalletTrace(
                        f,
                        until,
                        masked: true,
                        credit: false,
                      ),
                    )
                  else ...[
                    const SizedBox(height: 12),
                    _BalanceTrail.forecast(
                      f,
                      until,
                      tone,
                      reduce: reduce,
                      key: Key('gap-plot-${card.id}'),
                      label: '$date $label · $amount',
                    ),
                  ],
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: fitText(
                          en ? 'Today' : '今天',
                          type(12, color: ctx.secondary),
                          alignment: Alignment.centerLeft,
                        ),
                      ),
                      Expanded(
                        child: fitText(
                          en
                              ? MaterialLocalizations.of(ctx)
                                    .formatShortDate(dateAt(until))
                              : shortDate(dateAt(until)),
                          type(12, color: ctx.secondary),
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
      ),
      Semantics(
        button: cause != null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          key: Key('gap-cause-${card.id}'),
          onTap: cause == null ? null : () => plannedDetail(cause),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                if (cause != null)
                  _EntryIcon(book, cause, size: 32)
                else
                  Icon(
                    Icons.account_balance_wallet_outlined,
                    size: 28,
                    color: tone,
                  ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 3,
                  child: fitText(
                    cause?.title ?? (en ? 'Current balance' : '当前余额'),
                    type(15, weight: semibold),
                    alignment: Alignment.centerLeft,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      fitText(
                        label,
                        type(12, color: ctx.secondary),
                        alignment: Alignment.centerRight,
                      ),
                      fitText(
                        date,
                        type(14, color: ctx.text, weight: semibold),
                        alignment: Alignment.centerRight,
                      ),
                    ],
                  ),
                ),
                if (cause != null) ...[
                  const SizedBox(width: 5),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: ctx.secondary,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          children: [
            Expanded(
              child: _Button(
                en ? 'View account' : '查看账户',
                () {
                  Navigator.pop(ctx);
                  showAccount(card);
                },
                key: Key('gap-card-${card.id}'),
                fill: true,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _Button(
                ctx.uiLabel('转入'),
                () {
                  Navigator.pop(ctx);
                  edit(startFlow: Flow.transfer, destination: card.id);
                },
                key: Key('gap-fund-${card.id}'),
                fill: true,
                primary: true,
                icon: Icons.south_west_rounded,
              ),
            ),
          ],
        ),
      ),
    ]);
  }

  Future<void> adjustCard(Account a) async {
    final debit = a.type.debtLike;
    final mask = covered(a);
    final value = await _billAmount(
      a.unit,
      mask
          ? 0
          : debit
          ? -book.balance(a.id)
          : book.balance(a.id),
      requireInput: mask,
      signed: true,
      label: '${a.name} 现在的${debit ? '欠款' : '余额'}',
      zero: true,
    );
    if (value == null || !mounted) return;
    Entry? e;
    try {
      if (!_validBalance(a, a, balance: debit ? -value : value)) {
        notice('账户余额超出可折算范围');
        return;
      }
      change(() => e = book.correct(a.id, debit ? -value : value));
    } on FormatException catch (error) {
      notice(error.message);
      return;
    }
    if (e != null) {
      notice(
        debit ? '欠款已调整' : '余额已调整',
        undo: () => change(() => book.remove(e!)),
      );
    }
  }

  List<Widget> _selectedAccount(Account a, bool masked, _WalletViewState view) {
    final credit = a.type.debtLike;
    final activity = book.cardActivity(a);
    final historical = activity.history, upcoming = activity.bills;
    final past = activity.postedCount, pending = activity.pendingCount;
    String shown(int n) => hidden ? '••••' : cash(n, a.unit);
    final due = a.dueDay > 0 ? nextCardDue(a.dueDay) : null;
    final used = !masked && a.limit > 0 ? book.outstanding(a) / a.limit : null;
    final shades = classicShadow;
    Widget paper(double radius, Widget child) => CustomPaint(
      painter: _PaperShadows(radius, shades.first, shades.last),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.surface,
          borderRadius: BorderRadius.circular(radius),
        ),
        child: child,
      ),
    );
    Widget card(Widget child) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: paper(
        24,
        Padding(padding: const EdgeInsets.all(16), child: child),
      ),
    );
    Widget cell(String name, String value) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 15,
            child: fitText(name, type(12.5, color: context.secondary)),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 19,
            child: fitText(value, type(15.5, weight: strong)),
          ),
        ],
      ),
    );
    return [
      view.keep(
        _WalletPart.actions,
        () => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              for (final action in <(IconData, String, VoidCallback)>[
                (Icons.add_rounded, '记一笔', () => edit(source: a.id, date: 0)),
                if (credit)
                  (Icons.credit_card_rounded, '还款', () => repayment(a))
                else
                  (
                    Icons.swap_horiz_rounded,
                    '转账',
                    () => edit(startFlow: Flow.transfer, source: a.id, date: 0),
                  ),
                if (a.track)
                  (
                    Icons.monetization_on_outlined,
                    credit ? '调欠款' : '调余额',
                    () => adjustCard(a),
                  ),
                (Icons.edit_outlined, '编辑', () => editAccount(old: a)),
              ])
                Expanded(
                  child: GestureDetector(
                    onTap: action.$3,
                    child: Padding(
                      padding: EdgeInsets.only(
                        right: action.$2 == '编辑' ? 0 : 7,
                      ),
                      child: paper(
                        19,
                        SizedBox(
                          height: 62,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(action.$1, size: 21),
                              const SizedBox(height: 4),
                              SizedBox(
                                height: 15,
                                child: fitText(
                                  action.$2,
                                  type(12.5, weight: semibold),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      if (credit)
        card(
          Column(
            children: [
              Row(
                children: [
                  cell(
                    '欠款',
                    masked ? '••••' : cash(book.outstanding(a), a.unit),
                  ),
                  cell(
                    '可用额度',
                    masked
                        ? '••••'
                        : a.limit == 0
                        ? '未设'
                        : cash(a.limit + book.balance(a.id), a.unit),
                  ),
                  cell(
                    '还款日',
                    due == null
                        ? '未设'
                        : '${shortDate(due)} · ${dayOffset(due) == 0 ? '今天' : '${dayOffset(due)} 天后'}',
                  ),
                ],
              ),
              if (used != null) ...[
                const SizedBox(height: 15),
                ExcludeSemantics(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: SizedBox(
                      width: double.infinity,
                      height: 6,
                      child: ColoredBox(
                        color: context.text.withValues(alpha: .085),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            key: const Key('credit-usage'),
                            widthFactor: used.clamp(0.0, 1.0),
                            heightFactor: 1,
                            child: ColoredBox(
                              color: used >= 1
                                  ? const Color(0xffe66343)
                                  : context.text,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '额度 ${symbolOf(a.unit)}${rawUnits(a.limit, places(a.unit), group: true, compact: true)} · 已用 ${(used * 100).round()}%',
                    style: type(12.5, color: context.secondary),
                  ),
                ),
              ],
            ],
          ),
        ),
      if (a.track && !hidden && (!credit || activity.next != null))
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          // A tall fan can keep this row outside the viewport through most
          // of the transition. Only project a balance when it enters cache.
          child: Builder(
            builder: (_) => _CashPreview(
              host: this,
              card: a,
              path: view.projection(a),
              masked: masked,
              end: studio ? 30 : view.billEnd,
            ),
          ),
        ),
      view.keep(
        _WalletPart.totals,
        () => card(
          Row(
            children: [
              cell('${today.month}月支出', shown(activity.spent)),
              cell('${today.month}月收入', shown(activity.earned)),
              cell('流水', '$past 笔'),
            ],
          ),
        ),
      ),
      if (upcoming.isNotEmpty) ...[
        const SizedBox(height: 16),
        group(
          '周期账单',
          context.english ? 'Next month end · $pending' : '截至下月底 · $pending 笔',
          () => browse(
            '${a.name} · ${context.uiLabel('周期账单')}',
            book.pendingCardBills(a),
          ),
        ),
        for (final e in upcoming) Builder(builder: (_) => voucher(e, page: 4)),
      ],
      const SizedBox(height: 17),
      group(
        '最近流水',
        '全部 $past 笔',
        () => browse(
          '${a.name} · 流水',
          book.all.where((e) => !e.planned && e.involves(a.id)).toList(),
        ),
      ),
      for (final e in historical) Builder(builder: (_) => voucher(e, page: 4)),
      if (historical.isEmpty) emptyMessage('还没有流水'),
      const SizedBox(height: 10),
      if (book.usable.length == 1) ...[
        group('欠款与借出', '管理', debtPage),
        for (final a in book.obligations.where(
          (a) => a.type.receivableOrDebt && book.outstanding(a) > 0,
        ))
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Builder(builder: (_) => debtRow(a)),
          ),
      ],
    ];
  }
}
