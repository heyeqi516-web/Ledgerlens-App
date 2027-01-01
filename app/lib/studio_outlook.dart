part of 'main.dart';

extension _StudioOutlook on _OverviewState {
  Future<void> cashView({
    Account? card,
    int period = 0,
    bool fromList = false,
  }) async {
    tick();
    await surface<void>(
      (_) => _CashPage(
        host: this,
        id: card?.id,
        initial: period,
        fromList: fromList,
      ),
      routeName: 'cash-outlook',
    );
  }
}

class _CashPreview extends StatelessWidget {
  const _CashPreview({
    required this.host,
    required this.card,
    required this.path,
    required this.masked,
    required this.end,
  });
  final _OverviewState host;
  final Account card;
  final Forecast path;
  final bool masked;
  final int end;

  @override
  Widget build(BuildContext context) {
    if (host.hidden || !card.track) return const SizedBox.shrink();
    final en = context.english;
    final title = en ? 'Balance outlook' : '余额推演';
    final issue = card.type.debtLike ? null : path.firstShortage;
    final risk = issue != null && !masked;
    final until = en
        ? MaterialLocalizations.of(context).formatShortDate(dateAt(end))
        : shortDate(dateAt(end));
    final changes = path.steps.isNotEmpty;
    final muted = context.secondary;
    final start = !changes
        ? (en ? 'No plans' : '暂无计划')
        : masked
        ? (en ? '${path.steps.length} planned' : '${path.steps.length} 笔计划')
        : risk
        ? (en
              ? 'Low · ${MaterialLocalizations.of(context).formatShortDate(dateAt(issue))}'
              : '${issue == 0 ? '今天' : _shortDay(issue)}不足')
        : '${en ? 'Now' : '现在'}  ${cash(path.initial, card.unit)}';
    final finish = masked
        ? '••••'
        : risk
        ? '${en ? 'Gap' : '最多差'}  ${cash(path.gap, card.unit)}'
        : '${en ? 'Est.' : '预计'}  ${cash(path.finalBalance, card.unit)}';
    return GestureDetector(
      key: const Key('forecast'),
      behavior: HitTestBehavior.opaque,
      onTap: () => host.forecastPage(card),
      child: _BillBlock(
        [
          Row(
            children: [
              Expanded(
                child: fitText(
                  title,
                  type(15.5, weight: strong),
                  alignment: Alignment.centerLeft,
                ),
              ),
              const SizedBox(width: 6),
              if (masked) ...[
                Icon(Icons.lock_outline_rounded, color: muted, size: 15),
                const SizedBox(width: 5),
              ],
              Expanded(
                child: fitText(
                  en ? 'To $until' : '至 $until',
                  type(13, color: muted),
                  alignment: Alignment.centerRight,
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: muted, size: 18),
            ],
          ),
          if (changes)
            _WalletTrace(path, end, masked: masked, credit: card.type.debtLike)
          else
            const SizedBox(height: 9),
          Row(
            children: [
              Expanded(
                child: fitText(
                  start,
                  type(13, color: risk ? _outlookWarn(context) : muted),
                  alignment: Alignment.centerLeft,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: fitText(
                  finish,
                  type(
                    15.5,
                    color: risk ? _outlookWarn(context) : context.text,
                    weight: strong,
                  ),
                  alignment: Alignment.centerRight,
                ),
              ),
            ],
          ),
        ],
        rules: false,
        padding: const EdgeInsets.all(16),
        fixedShadow: true,
      ),
    );
  }
}

// In film mode pass only changes to the painter. Translating every point by
// the same amount must produce the same plot, with no balance or zero line.
class _WalletTrace extends StatelessWidget {
  const _WalletTrace(
    this.path,
    this.end, {
    required this.masked,
    required this.credit,
    this.detail = false,
  });
  final Forecast path;
  final int end;
  final bool masked, credit, detail;

  Forecast get relative => Forecast(
    0,
    path.finalBalance - path.initial,
    path.minimum - path.initial,
    path.lowDay,
    null,
    [
      for (final step in path.steps)
        (entry: step.entry, balance: step.balance - path.initial),
    ],
  );

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          key: Key(masked ? 'forecast-relative' : 'forecast-curve'),
          size: Size(double.infinity, detail ? 104 : 66),
          painter: _CashCurve(
            _BalanceScale(masked ? relative : path, end),
            context.link,
            credit || masked ? context.link : _outlookWarn(context),
            context.text,
            null,
            relative: masked,
          ),
        ),
      ),
    ),
  );
}

Color _outlookWarn(BuildContext c) =>
    c.dark ? const Color(0xffffa07e) : const Color(0xffb3391f);

class _CashPage extends StatefulWidget {
  const _CashPage({
    required this.host,
    required this.initial,
    this.id,
    required this.fromList,
  });
  final bool fromList;
  final _OverviewState host;
  final String? id;
  final int initial;
  @override
  State<_CashPage> createState() => _CashPageState();
}

class _CashPageState extends State<_CashPage> {
  _OverviewState get host => widget.host;
  LedgerBook get book => host.book;
  late int period = widget.initial;
  late String? picked = widget.id;
  void allAccounts() {
    if (widget.fromList) {
      Navigator.pop(context);
      return;
    }
    host.tick();
    setState(() => picked = null);
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  final scroll = ScrollController();
  late CashOutlook model;
  Object? source;
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void horizon(int i) {
    if (i == period) return;
    host.tick();
    setState(() => period = i);
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  bool shield(Account a) =>
      host.hidden ||
      (!a.archived && !a.type.receivableOrDebt && host.covered(a));
  bool short(Account a, Forecast x) =>
      !a.type.debtLike && !a.type.claim && x.gap > 0;
  String money(Account a, int v) => shield(a) ? '••••' : cash(v, a.unit);
  String when(int d) => d == 0
      ? '今天'
      : d < 0
      ? '${shortDate(dateAt(d))} · 逾期'
      : shortDate(dateAt(d));
  Future<void> inspect(Entry e) async {
    if (!mounted ||
        !host.mounted ||
        !book.pending(e) ||
        !book.plans.containsKey(e.id)) {
      return;
    }
    host.tick();
    await host.plannedDetail(e);
  }

  Widget number(
    String label,
    String value, {
    Color? color,
    bool leading = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        fitText(
          label,
          type(13, color: context.secondary),
          alignment: Alignment.centerLeft,
        ),
        const SizedBox(height: 5),
        SizedBox(
          height: leading ? 41 : 25,
          child: fitText(
            value,
            type(
              leading ? 32 : 18.5,
              weight: strong,
              color: color ?? context.text,
              spacing: leading ? -.85 : -.25,
            ),
            alignment: Alignment.centerLeft,
          ),
        ),
      ],
    );
  }

  Widget portfolio() {
    final origin = book.position();
    final omitted = {...origin.missing, ...model.missing};
    final hidden = host.hidden;
    final unit = book.base;
    final count = model.accounts.keys.where((c) => c.included).length;
    final booked = hidden
        ? '••••'
        : origin.missing.isNotEmpty
        ? '待补报价'
        : cash(origin.net, unit);
    return _BillBlock(
      [
        Row(
          children: [
            Expanded(
              child: fitText(
                '预计净资产',
                type(14.5, color: context.secondary),
                alignment: Alignment.centerLeft,
              ),
            ),
            Flexible(
              child: fitText(
                '到 ${stamp(dateAt(model.end)).replaceAll('-', '.')}',
                type(13, color: context.secondary),
                alignment: Alignment.centerRight,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 44,
          child: fitText(
            hidden
                ? '••••'
                : model.missing.isNotEmpty
                ? '待补报价'
                : cash(model.net, unit),
            type(33, color: context.text, weight: strong, spacing: -.86),
            alignment: Alignment.centerLeft,
          ),
        ),
        const SizedBox(height: 9),
        Row(
          children: [
            Expanded(
              flex: 2,
              child: fitText(
                '现在  $booked',
                type(14, color: context.secondary),
                alignment: Alignment.centerLeft,
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: fitText(
                '计入 $count 个账户',
                type(13, color: context.secondary),
                alignment: Alignment.centerRight,
              ),
            ),
          ],
        ),
        if (omitted.isNotEmpty && !hidden) ...[
          const SizedBox(height: 12),
          Text(
            '${omitted.join('、')} 缺少报价',
            style: type(13.5, color: _outlookWarn(context)),
          ),
        ],
      ],
      rules: false,
      padding: const EdgeInsets.all(18),
    );
  }

  Widget accountRow(Account a) {
    final x = model.accounts[a]!;
    final issue = short(a, x) && !shield(a);
    final detail = issue
        ? '${when(x.firstShortage!)} 首次不足  ·  最多差 ${cash(x.gap, a.unit)}'
        : host.covered(a) && !a.archived && !a.type.receivableOrDebt
        ? '已覆膜'
        : !a.included
        ? '不计入净资产'
        : x.steps.isEmpty
        ? '无变动'
        : '${x.steps.length} 笔  ·  现在 ${money(a, x.initial)}';
    return Semantics(
      button: true,
      child: GestureDetector(
        key: Key('cash-account-${a.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => host.cashView(card: a, period: period, fromList: true),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Row(
            children: [
              _AccountEmblem(a, 39),
              const SizedBox(width: 11),
              Expanded(
                flex: 5,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    fitText(
                      a.name,
                      type(16, weight: semibold, color: context.text),
                      alignment: Alignment.centerLeft,
                    ),
                    const SizedBox(height: 4),
                    fitText(
                      detail,
                      type(
                        12.6,
                        color: issue
                            ? _outlookWarn(context)
                            : context.secondary,
                      ),
                      alignment: Alignment.centerLeft,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 3,
                child: fitText(
                  money(a, x.finalBalance),
                  type(16, color: context.text, weight: strong),
                  alignment: Alignment.centerRight,
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: context.secondary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget planLine(Entry e, {Account? card, int? after}) {
    final obscured = host.hidden || card != null && shield(card);
    final move = card == null ? e.raw : e.movement(card.id);
    final positive = card == null ? e.intent == Flow.income : move > 0;
    final direction = e.transfer
        ? (card == null
              ? '转账'
              : positive
              ? '转入'
              : '转出')
        : positive
        ? '待收'
        : '待扣';
    final main = obscured ? '••••' : cash(after ?? move, card?.unit ?? e.unit);
    final subtitle = '${when(e.day)}  ${e.time}  ·  $direction';
    return Semantics(
      button: true,
      child: GestureDetector(
        key: Key('cash-plan-${e.occurrenceKey}'),
        onTap: () => inspect(e),
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 13),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: context.link.withValues(alpha: .085),
                ),
                child: Icon(
                  e.transfer
                      ? Icons.swap_horiz_rounded
                      : positive
                      ? Icons.south_west_rounded
                      : Icons.north_east_rounded,
                  color: context.link,
                  size: 17,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 5,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    fitText(
                      e.title,
                      type(15.5, color: context.text, weight: semibold),
                      alignment: Alignment.centerLeft,
                    ),
                    const SizedBox(height: 4),
                    fitText(
                      subtitle,
                      type(12.7, color: context.secondary),
                      alignment: Alignment.centerLeft,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    fitText(
                      main,
                      type(16, weight: semibold, color: context.text),
                      alignment: Alignment.centerRight,
                    ),
                    if (card != null && !obscured) ...[
                      const SizedBox(height: 3),
                      fitText(
                        '${move > 0 ? '+' : ''}${cash(move, card.unit)}',
                        type(
                          12.6,
                          color: positive
                              ? context.positive
                              : context.secondary,
                        ),
                        alignment: Alignment.centerRight,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget block(int count, IndexedWidgetBuilder child) {
    return SliverList.builder(
      itemCount: count,
      itemBuilder: (ctx, i) {
        final line = BorderSide(
          width: .7,
          color: ctx.text.withValues(alpha: .065),
        );
        return DecoratedBox(
          decoration: BoxDecoration(
            color: ctx.surface,
            borderRadius: BorderRadius.vertical(
              top: i == 0 ? const Radius.circular(21) : Radius.zero,
              bottom: i == count - 1 ? const Radius.circular(21) : Radius.zero,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(bottom: i < count - 1 ? line : BorderSide.none),
              ),
              child: child(ctx, i),
            ),
          ),
        );
      },
    );
  }

  SliverToBoxAdapter box(Widget child) => SliverToBoxAdapter(child: child);
  List<Widget> portfolioSlivers() {
    final ordered = model.accounts.keys
        .where((a) => !a.archived || model.accounts[a]!.steps.isNotEmpty)
        .toList();
    final needs = ordered.where((a) => short(a, model.accounts[a]!)).toSet();
    final cards = [...needs, ...ordered.where((a) => !needs.contains(a))];
    return [
      box(portfolio()),
      if (cards.isNotEmpty) ...[
        box(_BillHeading('期末余额', '${cards.length} 个账户')),
        block(cards.length, (ctx, i) => accountRow(cards[i])),
      ] else
        box(host.emptyMessage('还没有跟踪余额的账户')),
      for (final g in [('未绑定账户', model.unassigned), ('未跟踪余额', model.untracked)])
        if (g.$2.isNotEmpty) ...[
          box(_BillHeading(g.$1, '${g.$2.length} 笔')),
          block(g.$2.length, (ctx, i) => planLine(g.$2[i])),
        ],
      box(
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 14, 6, 4),
          child: Text(
            '含到期未入账的计划。转账分别计入两边，未绑定的计划单列。',
            style: type(12.5, color: context.secondary, height: 1.55),
          ),
        ),
      ),
    ];
  }

  List<Widget> detailSlivers(Account a, Forecast forecast) {
    final safe = shield(a);
    final risk = !safe && short(a, forecast);
    final unit = a.unit;
    final closing = shortDate(dateAt(model.end));
    return [
      box(
        _BillBlock(
          [
            number(
              '${a.type.debtLike ? '账户余额' : '预计余额'}  ·  $closing',
              money(a, forecast.finalBalance),
              leading: true,
            ),
            if (safe && !host.hidden && forecast.steps.isNotEmpty)
              _WalletTrace(
                forecast,
                model.end,
                masked: true,
                credit: a.type.debtLike,
                detail: true,
              ),
            if (!safe && forecast.steps.isNotEmpty)
              _CashGraph(
                key: ValueKey((forecast, unit)),
                path: forecast,
                end: model.end,
                open: inspect,
                unit: unit,
                host: host,
                credit: a.type.debtLike,
              ),
            const SizedBox(height: 13),
            Row(
              children: [
                Expanded(child: number('当前余额', money(a, forecast.initial))),
                const SizedBox(width: 16),
                Expanded(
                  child: number(
                    '最低余额',
                    money(a, forecast.minimum),
                    color: risk ? _outlookWarn(context) : null,
                  ),
                ),
              ],
            ),
            if (a.type.debtLike && !safe) ...[
              const SizedBox(height: 11),
              Text('负数表示待还款', style: type(13, color: context.secondary)),
            ],
            if (!host.hidden && shield(a)) ...[
              const SizedBox(height: 9),
              Text('揭膜后显示金额', style: type(13, color: context.secondary)),
            ],
            if (risk) ...[
              const SizedBox(height: 18),
              Container(height: .7, color: context.text.withValues(alpha: .09)),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: number('首次不足', when(forecast.firstShortage!)),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: number(
                      '最大缺口',
                      cash(forecast.gap, unit),
                      color: _outlookWarn(context),
                    ),
                  ),
                ],
              ),
              if (!a.archived && book.usable.any((v) => v != a && v.track)) ...[
                const SizedBox(height: 14),
                _Button(
                  '转入',
                  () => host.edit(startFlow: Flow.transfer, destination: a.id),
                  primary: true,
                  fill: true,
                ),
              ],
            ],
          ],
          rules: false,
          padding: const EdgeInsets.all(18),
        ),
      ),
      if (forecast.steps.isNotEmpty) ...[
        box(_BillHeading('每笔之后的余额', '${forecast.steps.length} 笔')),
        block(forecast.steps.length, (ctx, i) {
          final row = forecast.steps[i];
          return planLine(row.entry, card: a, after: row.balance);
        }),
      ] else
        box(host.emptyMessage('这段时间没有待入账计划')),
    ];
  }

  @override
  Widget build(BuildContext context) => host.watchLedger((ctx) {
    final end = [
      30,
      dayOffset(DateTime(today.year, today.month + 2, 0)),
      90,
      365,
    ][period];
    final key = (book, book.base, book.revision, today, end);
    if (key != source) {
      model = book.outlook(end);
      source = key;
    }
    final id = picked;
    final card = id == null ? null : book.card(id);
    final forecast = model.accounts[card];
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: ctx.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: ctx.sheet,
        body: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.center,
              colors: [
                ctx.dark ? const Color(0xff142437) : const Color(0xffebf3fc),
                ctx.sheet,
              ],
            ),
          ),
          child: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 620),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 7, 12, 2),
                      child: Row(
                        children: [
                          ActionIcon(
                            Icons.arrow_back_ios_new_rounded,
                            '返回',
                            () => Navigator.pop(ctx),
                            fg: ctx.link,
                            size: 20,
                            key: const Key('g-cash-back'),
                          ),
                          Expanded(
                            child: fitText(
                              card?.name ?? '余额推演',
                              type(20, weight: strong, color: ctx.text),
                            ),
                          ),
                          if (id == null)
                            const SizedBox(width: 44)
                          else
                            ActionIcon(
                              Icons.account_balance_wallet_outlined,
                              '全部账户',
                              allAccounts,
                              fg: ctx.link,
                              size: 20,
                              key: const Key('cash-all'),
                            ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 9, 16, 14),
                      child: _Segments(
                        const ['30 天', '下月底', '90 天', '一年'],
                        period,
                        horizon,
                        reduce: host.reduce,
                        key: const Key('g-cash-period'),
                      ),
                    ),
                    Expanded(
                      child: CustomScrollView(
                        controller: scroll,
                        key: const Key('cash-list'),
                        slivers: [
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
                            sliver: SliverMainAxisGroup(
                              slivers: id == null
                                  ? portfolioSlivers()
                                  : card == null || forecast == null
                                  ? [box(host.emptyMessage('账户已更改'))]
                                  : detailSlivers(card, forecast),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  });
}

/// Date is horizontal, the balance after an occurrence is vertical. Overdue
/// entries share the leading edge; the list keeps their exact posting order.
class _BalanceScale {
  _BalanceScale(this.path, this.end) {
    final n = path.steps.length;
    for (int i = 0; i < n; i++) {
      final row = path.steps[i], entry = row.entry;
      high = math.max(high, row.balance);
      final clock = entry.time.split(':');
      final minute = clock.length == 2
          ? (int.tryParse(clock.first) ?? 0) * 60 +
                (int.tryParse(clock.last) ?? 0)
          : 0;
      final x = entry.day < 0 ? 0.0 : (entry.day + minute / 1440) / (end + 1);
      xs.add(x.clamp(0.0, 1.0));
      if (row.balance < path.steps[low].balance) low = i;
    }
  }
  final Forecast path;
  final int end;
  final xs = <double>[];
  late int high = path.initial;
  int low = 0;
  double level(int amount, Size size) {
    if (high == path.minimum) return size.height * .5;
    return 9 + (size.height - 18) * (high - amount) / (high - path.minimum);
  }

  Offset point(int i, Size s) =>
      Offset(9 + (s.width - 18) * xs[i], level(path.steps[i].balance, s));
  int nearest(Offset p, Size s, {bool horizontal = false}) {
    var best = double.infinity;
    int index = 0;
    for (int i = 0; i < xs.length; i++) {
      final point = this.point(i, s);
      final dx = p.dx - point.dx, dy = p.dy - point.dy;
      final cost = dx * dx + dy * dy * (horizontal ? .006 : 1);
      if (cost < best) {
        best = cost;
        index = i;
      }
    }
    return index;
  }
}

class _CashGraph extends StatefulWidget {
  const _CashGraph({
    super.key,
    required this.path,
    required this.end,
    required this.open,
    required this.unit,
    required this.host,
    required this.credit,
  });
  final Forecast path;
  final int end;
  final bool credit;
  final String unit;
  final Future<void> Function(Entry) open;
  final _OverviewState host;
  @override
  State<_CashGraph> createState() => _CashGraphState();
}

class _CashGraphState extends State<_CashGraph> {
  late final plot = _BalanceScale(widget.path, widget.end);
  late int focus = plot.low;
  void choose(int i) {
    if (i == focus) return;
    widget.host.tick();
    setState(() => focus = i);
  }

  @override
  Widget build(BuildContext context) {
    final steps = widget.path.steps;
    final selected = steps[focus], e = selected.entry;
    String summary(int i) {
      final item = steps[i];
      return '${_longDay(item.entry.day)} ${item.entry.title}，余额 ${cash(item.balance, widget.unit)}';
    }

    return Column(
      children: [
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (ctx, box) {
            final size = Size(box.maxWidth, 137);
            void follow(Offset p) =>
                choose(plot.nearest(p, size, horizontal: true));
            void open() {
              widget.open(e);
            }

            return Semantics(
              slider: true,
              label: '按计划查看余额',
              value: summary(focus),
              onTap: open,
              decreasedValue: focus > 0 ? summary(focus - 1) : null,
              increasedValue: focus + 1 < steps.length
                  ? summary(focus + 1)
                  : null,
              onDecrease: focus > 0 ? () => choose(focus - 1) : null,
              onIncrease: focus + 1 < steps.length
                  ? () => choose(focus + 1)
                  : null,
              child: GestureDetector(
                key: const Key('g-cash-curve'),
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTapUp: (tap) {
                  final i = plot.nearest(tap.localPosition, size);
                  if (i != focus) setState(() => focus = i);
                  widget.open(steps[i].entry);
                },
                onHorizontalDragStart: (e) => follow(e.localPosition),
                onHorizontalDragUpdate: (e) => follow(e.localPosition),
                onLongPressStart: (e) => follow(e.localPosition),
                onLongPressMoveUpdate: (e) => follow(e.localPosition),
                child: RepaintBoundary(
                  child: CustomPaint(
                    size: size,
                    painter: _CashCurve(
                      plot,
                      ctx.link,
                      widget.credit ? ctx.link : _outlookWarn(ctx),
                      ctx.text,
                      focus,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        Row(
          children: [
            Text('今天', style: type(12, color: context.secondary)),
            const Spacer(),
            Text(
              shortDate(dateAt(widget.end)),
              style: type(12, color: context.secondary),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Semantics(
          button: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            key: const Key('cash-selected-plan'),
            onTap: () => widget.open(e),
            child: Container(
              height: 49,
              padding: const EdgeInsets.only(left: 10, right: 5),
              decoration: BoxDecoration(
                color: context.link.withValues(alpha: .075),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: fitText(
                      '${shortDate(dateAt(e.day))}  ${e.title}',
                      type(13.5, color: context.text, weight: semibold),
                      alignment: Alignment.centerLeft,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    flex: 2,
                    child: fitText(
                      cash(selected.balance, widget.unit),
                      type(
                        14.5,
                        color: selected.balance < 0 && !widget.credit
                            ? _outlookWarn(context)
                            : context.link,
                        weight: strong,
                      ),
                      alignment: Alignment.centerRight,
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: context.link,
                    size: 18,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CashCurve extends CustomPainter {
  const _CashCurve(
    this.scale,
    this.tone,
    this.negative,
    this.ink,
    this.selection, {
    this.relative = false,
  });
  final bool relative;
  final _BalanceScale scale;
  final Color tone, negative, ink;
  final int? selection;
  @override
  void paint(Canvas canvas, Size size) {
    final initial = scale.level(scale.path.initial, size);
    final line = Path()..moveTo(1, initial);
    final points = [
      for (int i = 0; i < scale.xs.length; i++) scale.point(i, size),
    ];
    double level = initial;
    for (final p in points) {
      line
        ..lineTo(p.dx, level)
        ..lineTo(p.dx, p.dy);
      level = p.dy;
    }
    line.lineTo(size.width - 1, level);
    final zero = relative || scale.path.minimum >= 0
        ? size.height
        : scale.high <= 0
        ? 0.0
        : scale.level(0, size);
    final area = Path.from(line)
      ..lineTo(size.width - 1, size.height)
      ..lineTo(1, size.height)
      ..close();
    final pen = Paint()
      ..color = ink.withValues(alpha: .12)
      ..strokeWidth = .8;
    if (zero > 0 && zero < size.height) {
      for (var x = 0.0; x < size.width; x += 7) {
        canvas.drawLine(
          Offset(x, zero),
          Offset(math.min(x + 3.5, size.width), zero),
          pen,
        );
      }
    }
    void trace(Color color, double top, double bottom) {
      if (top >= bottom) return;
      canvas.save();
      canvas.clipRect(Rect.fromLTRB(0, top, size.width, bottom));
      canvas.drawPath(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              color.withValues(alpha: .158),
              color.withValues(alpha: .015),
            ],
          ).createShader(Offset.zero & size),
      );
      canvas.drawPath(
        line,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round
          ..strokeWidth = selection == null ? 1.8 : 2.35
          ..color = color,
      );
      canvas.restore();
    }

    trace(tone, 0, zero);
    trace(negative, zero, size.height);
    if (selection == null && points.isNotEmpty) {
      final firstLow = relative || scale.path.initial < 0
          ? -1
          : scale.path.steps.indexWhere((v) => v.balance < 0);
      final point = firstLow < 0 ? points.last : points[firstLow];
      final ink = point.dy > zero ? negative : tone;
      canvas.drawCircle(
        point,
        5.5,
        Paint()..color = ink.withValues(alpha: .20),
      );
      canvas.drawCircle(point, 3, Paint()..color = ink);
    }
    if (selection case final int at) {
      if (points.length < 42) {
        for (final pt in points) {
          canvas.drawCircle(pt, 3, pen..color = pt.dy > zero ? negative : tone);
        }
      }
      final p = points[at], color = p.dy > zero ? negative : tone;
      canvas.drawLine(
        Offset(p.dx, 0),
        Offset(p.dx, size.height),
        pen
          ..color = color.withValues(alpha: .4)
          ..strokeWidth = 1,
      );
      canvas.drawCircle(p, 9, pen..color = color.withValues(alpha: .19));
      canvas.drawCircle(p, 5.3, pen..color = color);
      canvas.drawCircle(p, 2.4, pen..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(_CashCurve old) =>
      old.scale != scale ||
      old.tone != tone ||
      old.ink != ink ||
      old.negative != negative ||
      old.relative != relative ||
      old.selection != selection;
}
