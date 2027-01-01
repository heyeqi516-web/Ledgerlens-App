part of 'main.dart';

class _AccountDesign {
  _AccountDesign(this.account) : style = account.style, icon = account.icon;
  final Account account;
  final int style, icon;
  String get name => account.id;
  String get subtitle => account.subtitle;
  Color get top => Color(_finishes[style % _finishes.length].$1);
  Color get bottom => Color(_finishes[style % _finishes.length].$2);
  Color get glint => Color(_finishes[style % _finishes.length].$3);
  IconData get symbol => _bankIcons[icon % _bankIcons.length];
}

extension _Pocket on _OverviewState {
  void toggleAccount(String? name) {
    meter.mark('切换账户');
    if (classic) {
      if (name != null) press();
    } else {
      tick();
    }
    change(() => account = name == account ? null : name, local: true);
  }

  Widget walletPage() {
    final rows = book.all.actual;
    final pending = book.nextBills.reversed.toList();
    final cards = [for (final card in book.usable) _AccountDesign(card)];
    final balances = {for (final c in cards) c.name: book.balance(c.name)};
    final finances = book.position();
    final net = finances.net, assets = finances.assets;
    final sel = cards.any((c) => c.name == account) ? account : null;
    final chosen = cards.indexWhere((c) => c.name == sel);
    final charges = pending
        .where((e) => sel == null || e.involves(sel))
        .toList();
    final historyRows = rows.where((e) => e.involves(sel ?? '')).toList();
    final posted = stats
        .rows(Period.month.at(0))
        .where((e) => e.account == sel)
        .toList();
    final selected = sel == null ? null : book.card(sel);
    final debts = book.obligations
        .where((a) => book.outstanding(a) > 0)
        .toList();
    final until = dayOffset(DateTime(today.year, today.month + 2, 0));
    final gaps = <Account, Forecast>{
      if (sel == null)
        for (final c in book.usable)
          if (c.track && !c.type.debtLike) c: book.forecast(c, until),
    }..removeWhere((c, f) => f.gap <= 0 || f.steps.isEmpty);
    String money(int n, [String? unit]) =>
        hidden ? '••••' : cash(n, unit ?? book.base);
    final surface = context.dark ? const Color(0xff121217) : context.sheet;
    final sky = chosen < 0 ? const Color(0xff5977bb) : cards[chosen].top;
    return AnimatedContainer(
      duration: Duration(milliseconds: reduce ? 0 : 370),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            mix(surface, sky, context.dark ? 0.225 : .18),
            surface,
            surface,
          ],
          stops: const [0, .61, 1],
        ),
      ),
      child: page(
        '钱包',
        [
          if (sel != null)
            _Button('全部账户', () => toggleAccount(null), small: true),
          if (sel == null)
            ActionIcon(Icons.tune_rounded, '账户管理', accountsPage)
          else
            ActionIcon(
              Icons.more_horiz_rounded,
              '账户选项',
              () => accountActions(book.card(sel)!),
            ),
          ActionIcon(
            Icons.add_rounded,
            '添加账户',
            () => editAccount(),
            fill: context.surface,
          ),
        ],
        [
          Padding(
            padding: const EdgeInsets.fromLTRB(21, 5, 21, 19),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('净资产', style: type(14, color: context.secondary)),
                    SizedBox(height: 36, child: eye()),
                    const Spacer(),
                    _Button(
                      book.base,
                      ratesPage,
                      small: true,
                      icon: Icons.currency_exchange_rounded,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                SizedBox(
                  height: 49,
                  child: Amount(
                    net,
                    unit: book.base,
                    size: 40,
                    sign: net < 0 ? '−' : '',
                    hidden: hidden,
                    align: Alignment.centerLeft,
                  ),
                ),
                const SizedBox(height: 6),
                fitText(
                  '资产 ${money(assets)}      负债 ${money(assets - net)}',
                  type(13, color: context.secondary),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: cards.isEmpty
                ? _Button(
                    '添加第一张账户卡',
                    () => editAccount(),
                    icon: Icons.add_rounded,
                    fill: true,
                    primary: true,
                  )
                : _StackedAccounts(
                    key: ValueKey(cards.map((c) => c.name).join('|')),
                    cards: cards,
                    selected: chosen,
                    choose: toggleAccount,
                    reduce: reduce,
                    balances: balances,
                    upcoming: pending,
                    hidden: hidden,
                  ),
          ),
          if (finances.missing.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
              child: fitText(
                '未计入 ${finances.missing.join("、")} · 待补报价',
                type(13, color: context.accent),
              ),
            ),
          const SizedBox(height: 16),
          AnimatedSwitcher(
            duration: Duration(milliseconds: reduce ? 0 : 245),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, motion) => FadeTransition(
              opacity: motion,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, .1),
                  end: Offset.zero,
                ).animate(motion),
                child: child,
              ),
            ),
            layoutBuilder: (child, old) => Stack(
              alignment: Alignment.topCenter,
              children: [
                for (final e in old) IgnorePointer(child: e),
                ?child,
              ],
            ),
            child: Column(
              key: ValueKey(sel),
              children: [
                if (sel != null) ...[
                  Row(
                    children: [
                      const SizedBox(width: 16),
                      for (final action in [
                        (Icons.add_rounded, '记一笔', () => edit()),
                        (
                          Icons.swap_horiz_rounded,
                          '转账',
                          () => edit(startFlow: Flow.transfer, source: sel),
                        ),
                        (
                          Icons.receipt_long_outlined,
                          '流水',
                          () => browse('${book.nameOf(sel)} · 流水', historyRows),
                        ),
                        (
                          Icons.schedule_rounded,
                          '计划',
                          () => browse('${book.nameOf(sel)} · 计划', charges),
                        ),
                      ])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: Material(
                              borderRadius: BorderRadius.circular(17),
                              color: context.surface,
                              child: InkWell(
                                onTap: action.$3,
                                borderRadius: BorderRadius.circular(17),
                                child: SizedBox(
                                  height: 66,
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        action.$1,
                                        size: 22,
                                        color: context.text,
                                      ),
                                      const SizedBox(height: 4),
                                      fitText(
                                        action.$2,
                                        type(12.5, color: context.text),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      const SizedBox(width: 16),
                    ],
                  ),
                  const SizedBox(height: 13),
                  panelPaper(
                    Row(
                      children: [
                        for (final pair in [
                          (
                            '${today.month} 月支出',
                            money(
                              book.postedTotal(
                                posted.where((e) => e.flow == Flow.expense),
                              ),
                            ),
                          ),
                          (
                            '${today.month} 月收入',
                            money(
                              book.postedTotal(posted.where((e) => e.income)),
                            ),
                          ),
                          ('笔数', '${posted.length} 笔'),
                        ])
                          Expanded(
                            flex: pair.$1 == '笔数' ? 2 : 3,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  fitText(
                                    pair.$1,
                                    type(12, color: context.secondary),
                                  ),
                                  const SizedBox(height: 6),
                                  SizedBox(
                                    height: 22,
                                    child: fitText(
                                      pair.$2,
                                      type(16, weight: strong),
                                      alignment: Alignment.centerLeft,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                    pad: 14,
                  ),
                  const SizedBox(height: 14),
                ],
                if (selected != null && selected.track) ...[
                  if (selected.type.debtLike)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: debtRow(selected),
                    )
                  else
                    flowForecast(selected),
                ],
                if (sel == null) ...[
                  if (!hidden && gaps.isNotEmpty) ...[
                    group('资金缺口', '到下月底', null),
                    for (final pair in gaps.entries)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: _Option(
                          pair.key.name,
                          () => forecastPage(pair.key),
                          icon: Icons.error_outline_rounded,
                          value:
                              '${dayName(pair.value.firstShortage ?? 0)} · ${cash(pair.value.gap, pair.key.unit)}',
                        ),
                      ),
                  ],
                  group(
                    '欠款与借出',
                    debts.isEmpty ? '管理' : '${debts.length} 笔',
                    debtPage,
                  ),
                  for (final c in debts.take(4))
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: debtRow(c),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: _Button(
                      '欠款、借出或垫付',
                      newDebt,
                      icon: Icons.add_rounded,
                      fill: true,
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                group('近期计划', '周期账单', plansPage),
                if (charges.isEmpty) emptyMessage('暂无收付计划'),
                for (final e in charges.take(12)) row(e, () => detail(e)),
                if (charges.length > 12)
                  _Button('全部计划', () => browse('全部计划', charges), small: true),
                const SizedBox(height: 12),
                if (sel != null) ...[
                  group(
                    '账户流水',
                    '全部',
                    () => browse('${book.nameOf(sel)} · 流水', historyRows),
                  ),
                  for (final e in historyRows.take(5)) row(e, () => detail(e)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// x is the inset fraction, y the vertical offset in units of card width.
// Poses are sampled before a retarget, including rapid reversals.
typedef _Pose = ({double x, double y, double h, double tilt, double depth});

class _StackedAccounts extends StatefulWidget {
  const _StackedAccounts({
    super.key,
    this.owner,
    required this.cards,
    required this.selected,
    required this.choose,
    this.balances = const {},
    this.upcoming = const [],
    required this.hidden,
    required this.reduce,
  });
  final _OverviewState? owner;
  final List<_AccountDesign> cards;
  final int selected;
  final bool hidden, reduce;
  final ValueChanged<String?> choose;
  final Map<String, int> balances;
  final Entries upcoming;
  @override
  State<_StackedAccounts> createState() => _StackedAccountsState();
}

class _PassOverlap extends CustomClipper<Rect> {
  const _PassOverlap(this.visible);
  final double visible;
  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, 0, size.width, visible.clamp(0.0, size.height));
  @override
  bool shouldReclip(_PassOverlap old) => old.visible != visible;
}

// Match the revealed edge to the next pass. A rectangular cutoff would
// otherwise lop off its corners until the final frame reorders the stack.
class _PassEdge extends CustomClipper<Path> {
  const _PassEdge(this.top, this.radius);
  final double top, radius;
  @override
  Path getClip(Size size) => Path()
    ..fillType = PathFillType.evenOdd
    ..addRect(Offset.zero & size)
    ..addRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, top, size.width, size.height),
        Radius.circular(radius),
      ),
    );
  @override
  bool shouldReclip(_PassEdge old) => top != old.top || radius != old.radius;
}

class _StackedAccountsState extends State<_StackedAccounts>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  List<_AccountDesign> get _accounts => widget.cards;
  late final controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 460),
    value: 1,
  );
  late List<_Pose> start = destinations(widget.selected);
  late List<_Pose> end = destinations(widget.selected);
  double? touch;
  int lift = -1, outgoing = -1;
  int dragged = -1, slot = -1;
  bool returning = false;
  bool folding = false;
  bool landing = false;
  SpringSimulation? _landing;
  double get cardOffset {
    final curve = _landing;
    if (curve == null || !landing) return travel.value;
    return settle.isCompleted
        ? (slot - dragged) * stride
        : curve.x(settle.value * .31);
  }

  // Neighbours give way as the moving card enters their slot. The detent
  // decides only the destination and haptic, never the visible position.
  double displacement(int index) {
    if (dragged < 0 || index == dragged) return 0;
    final distance = index - dragged;
    final progress = unit(
      1 -
          distance.abs() +
          distance.sign *
              (widget.reduce ? slot - dragged : cardOffset / stride),
    );
    return -distance.sign * stride * progress * progress * (3 - 2 * progress);
  }

  final travel = ValueNotifier<double>(0);
  late final pickup = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 185),
  );
  late final settle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 310),
  );
  late final flight = Listenable.merge([travel, pickup, settle]);
  double finger = 0, startY = 0, scrollStart = 0, stride = 0;
  // Freeze the exact pickup progress on release, even for a quick re-order.
  double get liftProgress => Curves.easeOutCubic.transform(pickup.value);
  late final Ticker autoScroll = createTicker(scrollFrame);
  double pixelsPerSecond = 0;
  Duration lastFrame = Duration.zero;
  void scrollFrame(Duration elapsed) {
    final pos = scrollPosition;
    if (landing || dragged < 0 || widget.owner?.tab != 4 || pos == null) {
      stopScroll();
      return;
    }
    final dt = (elapsed - lastFrame).inMicroseconds.clamp(0, 32000) / 1e6;
    lastFrame = elapsed;
    if (dt == 0) return;
    pos.jumpTo(
      (pos.pixels + pixelsPerSecond * dt).clamp(
        pos.minScrollExtent,
        pos.maxScrollExtent,
      ),
    );
    follow(finger);
  }

  int generation = 0;
  ScrollPosition? get scrollPosition =>
      Scrollable.maybeOf(context, axis: Axis.vertical)?.position;

  void grab(int i, double y, double step) {
    if (!controller.isCompleted || dragged >= 0 || step <= 0) return;
    generation++;
    stride = step;
    finger = startY = y;
    scrollStart = scrollPosition?.pixels ?? 0;
    settle.value = 0;
    travel.value = 0;
    widget.owner!.press();
    setState(() {
      dragged = slot = i;
      landing = false;
    });
    if (widget.reduce) {
      pickup.value = 1;
    } else {
      pickup.forward(from: 0);
    }
  }

  void follow(double y) {
    if (dragged < 0 || landing) return;
    finger = y;
    final pos = scrollPosition;
    final delta = y - startY + (pos == null ? 0 : pos.pixels - scrollStart);
    final max = _accounts.length - 1;
    final next = delta.clamp(-dragged * stride, (max - dragged) * stride);
    final target = dragged + (next / stride).round();
    // Small boundary hysteresis avoids alternating slots under a steady finger.
    if (target != slot && (next / stride + dragged - slot).abs() > .56) {
      widget.owner!.tick();
      slot = target;
    }
    final edgePull = delta - next;
    travel.value = widget.reduce
        ? next
        : next + edgePull / (2.4 + edgePull.abs() / 9);
    final safeBottom =
        MediaQuery.sizeOf(context).height -
        MediaQuery.paddingOf(context).bottom -
        92;
    final safeTop = MediaQuery.paddingOf(context).top + 52;
    final edge = y > safeBottom
        ? y - safeBottom
        : y < safeTop
        ? y - safeTop
        : 0.0;
    pixelsPerSecond = edge.clamp(-65.0, 65.0) * 8.75;
    if (edge == 0 ||
        pos == null ||
        (edge > 0 ? pos.extentAfter : pos.extentBefore) < .5 ||
        (edge > 0 && next >= (max - dragged) * stride) ||
        (edge < 0 && next <= -dragged * stride)) {
      stopScroll();
    } else if (!autoScroll.isActive) {
      lastFrame = Duration.zero;
      autoScroll.start();
    }
  }

  void stopScroll() {
    autoScroll.stop();
  }

  void cancelSort() {
    generation++;
    stopScroll();
    settle.stop();
    pickup.stop();
    landing = false;
    _landing = null;
    dragged = slot = -1;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) return;
    _queued = 0;
    _packetPointer = null;
    if (mounted && dragged >= 0) setState(cancelSort);
  }

  Future<void> drop(bool commit, [double speed = 0]) async {
    if (dragged < 0 || landing) return;
    stopScroll();
    pickup.stop();
    final from = dragged, to = commit ? slot : dragged, epoch = generation;
    setState(() {
      slot = to;
      landing = true;
    });
    if (!widget.reduce) {
      final target = (to - from) * stride;
      // Retain a bounded release velocity. Do not flick past the chosen
      // slot or continue dragging away from a cancelled destination.
      _landing = SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 540, damping: 36),
        travel.value,
        target,
        commit ? speed.clamp(-475.0, 475.0) : 0,
      );
      try {
        await settle.forward(from: 0).orCancel;
      } on TickerCanceled {
        return;
      }
    }
    if (!mounted || generation != epoch) return;
    setState(cancelSort);
    final owner = widget.owner;
    if (!commit ||
        from == to ||
        owner == null ||
        widget.selected >= 0 ||
        owner.tab != 4) {
      return;
    }
    final items = owner.book.usable;
    if (items.length != _accounts.length ||
        items.indexed.any((p) => p.$2 != _accounts[p.$1].account)) {
      return;
    }
    final slots = items.map(owner.book.accounts.indexOf).toList();
    items.insert(to, items.removeAt(from));
    owner.mutate(() {
      for (final (i, index) in slots.indexed) {
        owner.book.accounts[index] = items[i];
      }
    });
    owner.confirmHaptic();
  }

  // One live element per card, never a saved image of a customer's pass.
  final _faces = <int, ({Object stamp, Widget layer})>{};
  final _frames = <int, ({Object stamp, Transform child})>{};
  final _art = <int, ({Object stamp, _AccountPass child})>{};
  Object? _wallet;

  void checkWallet() {
    final owner = widget.owner;
    if (owner == null) return;
    final current = (
      owner,
      owner.book,
      owner.book.revision,
      today,
      owner.viewEpoch,
      owner.cardFilm,
      widget.hidden,
      widget.reduce,
    );
    if (current != _wallet) {
      _frames.clear();
      _faces.clear();
      _art.clear();
      _wallet = current;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    controller.addStatusListener(_rested);
    checkWallet();
  }

  // A rising card crosses the tap target of the next one. Keep the press
  // anchored to the packet underneath, without claiming drag/peel gestures.
  int? _packetPointer;
  int _queued = 0;
  void _packetDown(PointerDownEvent e, double width) {
    _packetPointer = null;
    if (widget.owner == null ||
        widget.selected < 0 ||
        !controller.isAnimating ||
        _accounts.length < 2) {
      return;
    }
    final firstEdge = .788 - .031 * math.min(3, _accounts.length - 2);
    if (e.localPosition.dy >= firstEdge * width &&
        e.localPosition.dy <= .978 * width) {
      _packetPointer = e.pointer;
    }
  }

  void _packetUp(PointerEvent e) {
    if (_packetPointer != e.pointer) return;
    // TapGestureRecognizer resolves this up in the same pointer dispatch.
    scheduleMicrotask(() {
      if (_packetPointer == e.pointer) _packetPointer = null;
    });
  }

  void _advance() {
    if (!controller.isAnimating || widget.reduce) {
      widget.choose(_accounts[(widget.selected + 1) % _accounts.length].name);
      return;
    }
    // Preserve the z-order handoff instead of restarting a different tween
    // halfway through two intersecting cards. A new tap shortens the tail.
    _queued = (_queued + 1) % _accounts.length;
    if (_queued == 1 && outgoing >= 0 && controller.value < .96) {
      controller.animateTo(
        1,
        duration: Duration(
          milliseconds: (315 * (1 - controller.value)).round(),
        ),
      );
    }
  }

  void _rested(AnimationStatus status) {
    if (status != AnimationStatus.completed || _queued == 0) return;
    scheduleMicrotask(() {
      if (!mounted || _queued == 0) return;
      final owner = widget.owner;
      if (owner == null ||
          owner.tab != 4 ||
          owner.interrupted ||
          widget.selected < 0 ||
          owner.account != _accounts[widget.selected].name) {
        _queued = 0;
        return;
      }
      _queued--;
      _advance();
    });
  }

  // Placement, clipping, and drag thresholds use the same exposed strip.
  // The pass itself keeps its full size while another pass moves over it.
  double get _stripRatio => widget.owner == null ? .222 : .215;

  List<_Pose> destinations(int selected) {
    if (widget.owner != null) {
      final count = _accounts.length;
      _Pose destination(int i) {
        if (selected < 0) {
          return (
            x: 0.0,
            y: _stripRatio * i,
            h: _passHeight,
            tilt: 0.0,
            depth: i.toDouble(),
          );
        }
        if (i == selected) {
          return (
            x: 0.0,
            y: 0.0,
            h: _passHeight,
            tilt: 0.0,
            depth: count + 5.0,
          );
        }
        final rank = (i - selected - 1) % count;
        final layer = math.min(rank, 3).toDouble();
        return (
          x: .03 + .011 * layer,
          y: .788 - .031 * layer,
          h: .19,
          tilt: 0.0,
          depth: 4.0 - rank,
        );
      }

      return List.generate(count, destination);
    }
    return [
      for (int i = 0; i < _accounts.length; i++)
        if (selected < 0)
          (x: 0.0, y: _stripRatio * i, h: .563, tilt: 0.0, depth: i.toDouble())
        else if (i == selected)
          (x: 0.0, y: 0.0, h: .563, tilt: 0.0, depth: _accounts.length + 2.0)
        else if (i == (selected + 1) % _accounts.length)
          (x: .014, y: .653, h: .176, tilt: 0.0, depth: 2.0)
        else
          (x: .044, y: .615, h: .182, tilt: 0.0, depth: 1.0),
    ];
  }

  // Analytic easing avoids a fresh curve search for each moving pass.
  double _phase(double progress, double a, double b) {
    final t = unit((progress - a) / (b - a));
    return t * t * (3 - 2 * t);
  }

  // The chosen pass clears the other headers before it moves to the
  // front. Reorder those headers only while the opaque pass covers them.
  // Closing follows exactly the same path, including midway reversals.
  List<_Pose> _fold(double p) {
    final fan = returning ? end : start;
    final packet = returning ? start : end;
    const clear = .58, tucked = .755;
    final gather = _phase(p, 0, clear);
    final tuck = _phase(p, clear, tucked);
    final arc = 4 * p * (1 - p);
    final liftArc = arc * arc;
    return List.generate(_accounts.length, (i) {
      final a = fan[i], b = packet[i];
      if (i == lift) {
        // Full-size pass, one light roll about the edge and a short settle.
        final rock = liftArc * (1 - 1.8 * _phase(p, .56, .94));
        return (
          x: -.008 * liftArc,
          y: a.y * (1 - gather) - .034 * rock,
          h: _passHeight * (1 + .016 * liftArc),
          tilt: .019 * rock,
          depth: p < clear ? a.depth : b.depth,
        );
      }
      // Give each neighbour a slight lead over the next, with a bounded
      // stagger so a long wallet does not prolong the gesture.
      final lag = .024 * math.min((i - lift).abs() - 1, 4);
      final gatherCard = _phase(p, lag, clear);
      final rank = (i - lift - 1) % _accounts.length;
      final spread = _phase(p, tucked + .014 * math.min(rank, 3), 1);
      double via(double from, double middle, double to) =>
          from + (middle - from) * gatherCard + (to - middle) * spread;
      final header = i > lift ? .665 - .215 * tuck : .45;
      return (
        x: via(a.x, .046, b.x),
        y: via(a.y, header, b.y),
        h: via(a.h, .19, b.h) - .052 * (tuck - spread),
        tilt: 0.0,
        depth: p < tucked ? a.depth : b.depth,
      );
    }, growable: false);
  }

  // The first printed header in the packet slides upward, extending into
  // its full face. Keep the rest of the packet at the bottom of the wallet.
  // The outgoing pass changes depth only while completely under its successor.
  // Swiping back retraces the same positions in the opposite direction.
  static const _underPass = .73;
  bool backwards = false;
  List<_Pose> _exchange(double time) {
    final p = backwards ? 1 - time : time;
    final from = backwards ? end : start, to = backwards ? start : end;
    final leaving = backwards ? lift : outgoing;
    final entering = backwards ? outgoing : lift;
    final rise = _phase(p, 0, .87);
    final bow = 4 * rise * (1 - rise);
    final tuck = _phase(p, .20, _underPass);
    final release = _phase(p, _underPass, 1);
    double tween(double x, double y, double t) => x + (y - x) * t;
    return List.generate(_accounts.length, (i) {
      final a = from[i], b = to[i];
      if (i == entering) {
        final x = tween(a.x, b.x, rise) - .009 * bow;
        final y = tween(a.y, b.y, rise) - .013 * bow;
        // Keep the pass rigid. Its lower edge stays behind the packet
        // until it clears the lip; soften only that point of contact.
        final full = _passHeight * (1 - 2 * x);
        final exposed = a.y + a.h - y;
        final blend = math.max(0.0, .065 - (full - exposed).abs());
        return (
          x: x,
          y: y,
          h: math.min(full, exposed) - blend * blend / .26,
          tilt: -.014 * bow,
          depth: b.depth,
        );
      }
      if (i == leaving) {
        double via(double x, double mid, double y) =>
            tween(x, mid, tuck) + (y - mid) * release;
        final x = via(a.x, .066, b.x);
        return (
          x: x,
          // Hold the old header until the handoff, so the space above
          // the cards never empties while the new face travels upward.
          y: tween(a.y, b.y, _phase(p, .50, 1)),
          h: tween(_passHeight * (1 - 2 * x), b.h, _phase(p, .48, .85)),
          tilt: .013 * 4 * tuck * (1 - tuck),
          depth: p < _underPass ? a.depth - 1 : b.depth,
        );
      }
      final rank = (i - entering - 1) % _accounts.length;
      final follow = _phase(p, .08 + .026 * math.min(3, rank), .79);
      return (
        x: tween(a.x, b.x, follow),
        y: tween(a.y, b.y, follow),
        h: tween(a.h, b.h, follow),
        tilt: 0.0,
        depth: b.depth,
      );
    }, growable: false);
  }

  List<_Pose> posesAtCurrentTime() {
    if (controller.isCompleted) return end;
    final progress = controller.value;
    if (folding) return _fold(returning ? 1 - progress : progress);
    if (outgoing >= 0) return _exchange(progress);
    final t = Curves.easeInOutCubicEmphasized.transform(progress);
    final rise = math.sin(math.pi * progress);
    double tween(double x, double y) => x + (y - x) * t;
    return List.generate(_accounts.length, (index) {
      final a = start[index], b = end[index];
      final bow = index == lift ? rise : 0.0;
      return (
        x: tween(a.x, b.x) - bow * .012,
        y: tween(a.y, b.y) - bow * .031,
        h: tween(a.h, b.h),
        tilt: tween(a.tilt, b.tilt) + bow * .024,
        depth: tween(a.depth, b.depth) + bow * 4,
      );
    }, growable: false);
  }

  @override
  void didUpdateWidget(_StackedAccounts old) {
    super.didUpdateWidget(old);
    checkWallet();
    if (widget.reduce ||
        widget.hidden != old.hidden ||
        widget.selected < 0 ||
        widget.selected != old.selected &&
            widget.selected != (old.selected + 1) % _accounts.length) {
      _queued = 0;
    }
    if (widget.selected != old.selected) {
      final fanChange =
          widget.owner != null && (widget.selected < 0 || old.selected < 0);
      final moving = widget.selected >= 0 ? widget.selected : old.selected;
      final retrace =
          widget.owner != null &&
          !fanChange &&
          outgoing == widget.selected &&
          old.selected == lift &&
          !controller.isCompleted;
      final reverse = fanChange && folding && lift == moving || retrace;
      final from = reverse ? 1 - controller.value : 0.0;
      start = reverse ? end : posesAtCurrentTime();
      folding = fanChange && (controller.isCompleted || reverse);
      outgoing =
          widget.owner != null &&
              !fanChange &&
              (controller.isCompleted || retrace)
          ? old.selected
          : -1;
      backwards = retrace
          ? !backwards
          : outgoing >= 0 && (outgoing + 1) % _accounts.length != moving;
      controller.duration = Duration(
        milliseconds: outgoing < 0
            ? 460
            : _queued == 0
            ? 400
            : 315,
      );
      returning = widget.selected < 0;
      cancelSort();
      lift = moving;
      end = destinations(widget.selected);
      if (!widget.reduce) controller.forward(from: from);
    }
    if (widget.reduce) controller.value = 1;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    cancelSort();
    autoScroll.dispose();
    settle.dispose();
    pickup.dispose();
    travel.dispose();
    _frames.clear();
    _faces.clear();
    _art.clear();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (ctx, box) {
      final w = box.maxWidth.clamp(0.0, 460.0);
      return Center(
        child: SizedBox(
          width: w,
          child: Listener(
            onPointerDown: (e) => _packetDown(e, w),
            onPointerUp: _packetUp,
            onPointerCancel: _packetUp,
            child: AnimatedBuilder(
              animation: controller,
              builder: (ctx, _) {
                final poses = posesAtCurrentTime();
                final stackOrder = List.generate(_accounts.length, (i) => i);
                if (widget.selected >= 0 || !controller.isCompleted) {
                  stackOrder.sort(
                    (a, b) => poses[a].depth.compareTo(poses[b].depth),
                  );
                }
                if (dragged >= 0) {
                  stackOrder.remove(dragged);
                  stackOrder.add(dragged);
                }
                double extent = 0;
                for (final p in poses) {
                  extent = math.max(extent, p.y + p.h);
                }
                // Keep the controls below the packet stationary while its
                // headers pass behind the chosen card.
                if ((folding || outgoing >= 0) && !controller.isCompleted) {
                  extent = math.max(extent, .978);
                }
                final height = extent * w;
                return SizedBox(
                  height: height,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      for (final (j, i) in stackOrder.indexed)
                        card(
                          i,
                          poses[i],
                          w,
                          j + 1 < stackOrder.length
                              ? poses[stackOrder[j + 1]]
                              : null,
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );
    },
  );
  // The next pass is opaque. Keep its neighbour's body out of layout only
  // when the full body fits within the next pass's guaranteed inner rect.
  // Reserve space for the corner arc, tap compression, rotation and AA.
  bool behind(_Pose p, _Pose? q, double width) {
    if (q == null || p.tilt != 0 || width < 248) return false;
    final h = p.h * width, w = (1 - 2 * p.x) * width;
    final frontW = (1 - 2 * q.x) * width, frontH = q.h * width;
    final margin =
        9.2 +
        math.max(frontW, frontH) * .0065 +
        (frontW + frontH) * q.tilt.abs() * .5;
    final top = math.min(_passHeight * w * .445, h - 45);
    return (p.x - q.x) * width + 18 >= margin &&
        (p.y - q.y) * width + top >= margin &&
        (q.y - p.y) * width + frontH - h >= margin;
  }

  Widget card(int i, _Pose p, double width, _Pose? above) {
    final card = _accounts[i];
    final selected = i == widget.selected;
    final motion = controller.value;
    final name = card.name;
    if (widget.owner case final _OverviewState owner) {
      final compact = p.h < .228;
      final inStack = widget.selected >= 0 && !selected;
      final next = inStack && i == (widget.selected + 1) % _accounts.length;
      final active =
          selected || widget.selected < 0 && i == _accounts.length - 1;
      // In the standard uncoated design the entire body is present under
      // its neighbour. Crossing that neighbour, or lifting the pass, can't
      // change its ink. Keep the face mounted and move just its hit region.
      final sealed = owner.covered(card.account);
      final lineBalance = owner.studio && card.account.track;
      final covered =
          (sealed || widget.hidden || lineBalance) &&
          dragged < 0 &&
          !active &&
          !compact &&
          behind(p, above, width);
      final faceActive =
          active && (lineBalance || owner.cardFilm && !widget.hidden);
      final shine =
          (sealed || owner.cardFilm && !widget.hidden) &&
          (i == lift || i == outgoing);
      // Changing the next-card hit area need not rebuild the name,
      // balance, logo and laminate on every other card in the stack.
      final design = (
        card.account,
        compact,
        covered,
        faceActive,
        shine,
        sealed,
      );
      // In the packet all but the first few passes have the same
      // bounds. Keep their elements alive, but paint the top copy only.
      // A fifth packet card ends completely behind its neighbour. Once
      // tucked under the active card, never flash it through the narrow gap.
      final stowed =
          outgoing >= 0 &&
          !controller.isCompleted &&
          _accounts.length >= 6 &&
          i == (backwards ? lift : outgoing) &&
          (backwards ? 1 - motion : motion) >= _underPass;
      final occluded =
          stowed ||
          compact &&
              inStack &&
              !next &&
              above != null &&
              p.tilt == 0 &&
              above.tilt == 0 &&
              p.x == above.x &&
              p.y == above.y &&
              p.h == above.h;
      final stamp = (design, inStack, next, occluded, _accounts.length > 1);
      // Tapping a sliver at the back advances the packet by exactly one
      // card, just like tapping the exposed header at the front.
      void activate() {
        final current = widget.selected;
        if (current >= 0 &&
            (_packetPointer != null || compact && i != current)) {
          _advance();
        } else {
          _queued = 0;
          widget.choose(name);
        }
      }

      Widget makeLayer() {
        final previous = _art[i];
        final art = previous != null && previous.stamp == design
            ? previous.child
            : _AccountPass(
                owner,
                card.account,
                compact: compact,
                occluded: covered,
                lift: shine ? controller : null,
                active: faceActive,
                pressed: activate,
              );
        _art[i] = (stamp: design, child: art);
        // Keep the same pass element as a card moves behind the selected one.
        // Changing its parent would tear down photo decoding and peel state.
        final face = Semantics(
          button: next ? true : null,
          label: next
              ? '下一张，${card.account.name}，第 ${i + 1} 张，共 ${_accounts.length} 张'
              : null,
          onTap: next ? activate : null,
          excludeSemantics: inStack,
          child: art,
        );
        return IgnorePointer(
          ignoring: inStack && !compact && !next,
          child: _PassGlide(
            owner: owner,
            account: card.account,
            canChange: _accounts.length > 1,
            move: (dir) {
              if (i < _accounts.length &&
                  _accounts[i].account == card.account) {
                final origin = compact && widget.selected >= 0
                    ? widget.selected
                    : i;
                widget.choose(
                  _accounts[(origin + dir) % _accounts.length].name,
                );
              }
            },
            child: Offstage(
              offstage: occluded,
              child: RepaintBoundary(child: face),
            ),
          ),
        );
      }

      final current = _faces[i];
      final layer = current != null && current.stamp == stamp
          ? current.layer
          : (_faces[i] = (stamp: stamp, layer: makeLayer())).layer;
      final step = width * _stripRatio;
      final canSort = widget.selected < 0 && _accounts.length > 1;
      final moving = dragged == i;
      // The stack animates geometry. Reuse the recognizers and drag
      // controllers when only the surrounding Positioned box moved.
      final frameKey = (layer, width, canSort, widget.reduce);
      final cached = _frames[i];
      Widget frame() {
        return GestureDetector(
          behavior: canSort
              ? HitTestBehavior.opaque
              : HitTestBehavior.deferToChild,
          onLongPressStart: !canSort
              ? null
              : (d) => grab(i, d.globalPosition.dy, step),
          onLongPressMoveUpdate: !canSort
              ? null
              : (d) {
                  if (dragged == i) follow(d.globalPosition.dy);
                },
          onLongPressEnd: !canSort
              ? null
              : (d) {
                  if (dragged == i) drop(true, d.velocity.pixelsPerSecond.dy);
                },
          onLongPressCancel: !canSort
              ? null
              : () {
                  if (dragged == i) drop(false);
                },
          child: AnimatedBuilder(
            animation: dragged >= 0
                ? flight
                : const AlwaysStoppedAnimation(0.0),
            child: layer,
            builder: (_, child) {
              if (dragged < 0 || !moving) {
                final y = displacement(i);
                return Transform.translate(offset: Offset(0, y), child: child);
              }
              final t = landing
                  ? Curves.easeOutCubic.transform(settle.value)
                  : 0.0;
              final lift = widget.reduce ? 0.0 : liftProgress * (1 - t);
              final y = cardOffset;
              // A moving pass stays fully open. Seat it at its destination
              // before restoring the overlap of the next card. A release
              // during pickup starts from the exact visible fraction.
              final initial = i < _accounts.length - 1 ? 1 - liftProgress : 0.0;
              final covered = slot < _accounts.length - 1 ? 1.0 : 0.0;
              final tuck = Curves.easeInOutCubic.transform(
                unit((settle.value - .48) / .52),
              );
              final cover = initial + (covered - initial) * tuck;
              final full = width * p.h;
              final top = full - (full - step) * cover;
              final radius = _passRadius(width) * cover;
              return Transform.translate(
                offset: Offset(0, y - 6 * lift),
                child: Transform.scale(
                  alignment: Alignment.topCenter,
                  scale: 1 + .021 * lift,
                  child: DecoratedBox(
                    key: const Key('wallet-lifted-pass'),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(_passRadius(width)),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: lift * .20),
                          blurRadius: 18,
                          offset: const Offset(0, 9),
                        ),
                      ],
                    ),
                    child: ClipRect(
                      clipper: _PassOverlap(top + radius),
                      child: ClipPath(
                        clipBehavior: cover == 0 ? Clip.none : Clip.antiAlias,
                        clipper: _PassEdge(top, radius),
                        child: child,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        );
      }

      Transform flat() => Transform.rotate(angle: 0, child: frame());
      final child = dragged >= 0
          ? flat()
          : cached != null && cached.stamp == frameKey
          ? cached.child
          : (_frames[i] = (stamp: frameKey, child: flat())).child;
      return Positioned(
        key: ValueKey('bank-$i'),
        top: p.y * width,
        left: p.x * width,
        right: p.x * width,
        height: p.h * width,
        // Rotate the intact frame. Its press and drag recognizers do not
        // depend on the changing angle of the selected card.
        child: p.tilt == 0
            ? child
            : Transform.rotate(angle: p.tilt, child: child.child),
      );
    }
    final shine = i == lift && controller.isAnimating
        ? math.sin(motion * math.pi)
        : 0.0;
    final amount = widget.balances[card.name]!;
    final due = widget.upcoming.where((e) => e.involves(card.name)).toList();
    final after = due.fold(amount, (n, e) => n + e.movement(card.name));
    final titleHeight = math.min(width * .175, 62.0);
    return Positioned(
      key: ValueKey('bank-$i'),
      top: p.y * width,
      left: p.x * width,
      right: p.x * width,
      height: p.h * width,
      child: Semantics(
        button: true,
        selected: selected,
        child: GestureDetector(
          onTap: () => widget.choose(name),
          behavior: HitTestBehavior.opaque,
          onHorizontalDragEnd: (v) {
            final speed = v.velocity.pixelsPerSecond.dx;
            if (_accounts.length > 1 && speed.abs() > 380) {
              widget.choose(
                _accounts[(i + (speed < 0 ? 1 : -1)) % _accounts.length].name,
              );
            }
          },
          onTapDown: (_) {
            if (!widget.reduce) setState(() => touch = i.toDouble());
          },
          onTapCancel: () {
            if (touch != null) setState(() => touch = null);
          },
          onTapUp: (_) {
            if (touch != null) setState(() => touch = null);
          },
          child: AnimatedScale(
            scale: touch == i ? 0.985 : 1,
            duration: Duration(milliseconds: widget.reduce ? 0 : 95),
            child: Transform.rotate(
              angle: p.tilt,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: context.dark ? 0.3 : .17,
                      ),
                      offset: Offset(0, 5 + 6 * shine),
                      blurRadius: 13 + 8 * shine,
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        left: 0,
                        top: 0,
                        right: 0,
                        height: width * .563,
                        child: RepaintBoundary(
                          child: CustomPaint(painter: _CardFinish(card, i)),
                        ),
                      ),
                      Positioned.fill(
                        child: CustomPaint(painter: _EdgeLight(shine, i)),
                      ),
                      Positioned(
                        top: 0,
                        left: 16,
                        right: 17,
                        height: titleHeight,
                        child: Row(
                          children: [
                            Container(
                              height: 31,
                              width: 31,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: .95),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                card.symbol,
                                size: 19,
                                color: card.bottom,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: fitText(
                                card.account.name,
                                type(18, color: Colors.white, weight: strong),
                                alignment: Alignment.centerLeft,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: fitText(
                                card.subtitle,
                                type(12.5, color: const Color(0xfff4f4ff)),
                                alignment: Alignment.centerRight,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (p.h > .31)
                        Positioned(
                          left: 18,
                          right: 18,
                          top: width * .235,
                          height: width * .29,
                          child: ExcludeSemantics(
                            excluding:
                                widget.selected < 0 &&
                                i != _accounts.length - 1,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                SizedBox(
                                  height: 16,
                                  child: fitText(
                                    card.account.track ? '可用余额' : '不跟踪余额',
                                    type(
                                      12,
                                      color: Colors.white.withValues(
                                        alpha: .86,
                                      ),
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  height: width * .116,
                                  child: Amount(
                                    amount,
                                    unit: card.account.unit,
                                    size: 31,
                                    color: Colors.white,
                                    hidden:
                                        widget.hidden || !card.account.track,
                                    sign: amount < 0 ? '−' : '',
                                    align: Alignment.centerLeft,
                                  ),
                                ),
                                Row(
                                  children: [
                                    Expanded(
                                      child: fitText(
                                        widget.hidden
                                            ? '待扣后  ••••'
                                            : due.isEmpty
                                            ? '暂无待扣'
                                            : '预计余额  ${cash(after, card.account.unit)}',
                                        type(12.5, color: Colors.white),
                                        alignment: Alignment.centerLeft,
                                      ),
                                    ),
                                    Text(
                                      card.account.unit,
                                      style: type(
                                        11.5,
                                        weight: strong,
                                        color: Colors.white,
                                        spacing: 1.3,
                                      ),
                                    ),
                                  ],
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
          ),
        ),
      ),
    );
  }
}

class _CardFinish extends CustomPainter {
  const _CardFinish(this.design, this.i);
  final _AccountDesign design;
  final int i;
  @override
  void paint(Canvas c, Size s) {
    final r = Offset.zero & s;
    final a = design.top, b = design.bottom, l = design.glint;
    c.drawRect(
      r,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [mix(a, l, .27), a, mix(a, b, .55), b],
          stops: const [0, .32, .78, 1],
        ).createShader(r),
    );
    c.drawRect(
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(.87, .84),
          radius: .82,
          colors: [l.withValues(alpha: .38), l.withValues(alpha: 0)],
        ).createShader(r),
    );
    // Hairline engravings. Each card has a separate pattern and light source.
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .5;
    c.save();
    c.scale(s.width / 360, s.height / 204);
    for (int n = 0; n < 36; n++) {
      final f = n / 35;
      pen.color = l.withValues(alpha: .16 + .25 * math.sin(f * math.pi));
      if (design.style % 3 == 0) {
        c.drawOval(
          Rect.fromCenter(
            center: Offset(294 + 40 * f, 183 - 51 * f),
            width: 304 - 148 * f,
            height: 211 - 89 * f,
          ),
          pen,
        );
      } else if (design.style % 3 == 1) {
        c.drawPath(
          Path()
            ..moveTo(60 + 94 * f, 220)
            ..cubicTo(245, -35 + 104 * f, 305, 270 - 189 * f, 386, 33 + 36 * f),
          pen,
        );
      } else {
        c.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(194 + f * 74, 75 + f * 49, 230, 166),
            Radius.circular(89 - 48 * f),
          ),
          pen,
        );
      }
    }
    c.restore();
    fibre(c, Path()..addRect(r), strength: .065);
  }

  @override
  bool shouldRepaint(_CardFinish old) =>
      old.i != i || old.design.style != design.style;
}

class _EdgeLight extends CustomPainter {
  const _EdgeLight(this.lift, this.i);
  final double lift;
  final int i;
  @override
  void paint(Canvas c, Size s) {
    final r = Offset.zero & s;
    final spec = LinearGradient(
      begin: const Alignment(-1, -.5),
      end: const Alignment(1, .55),
      colors: [
        Colors.transparent,
        const Color(0x1dffffff),
        const Color(0x0cffffff),
        Colors.transparent,
        const Color(0x04ffffff),
        const Color(0x33ffffff),
        const Color(0x0affffff),
        Colors.transparent,
      ],
      stops: const [0, .25, .31, .42, .658, .72, .76, 1],
    );
    c.drawRect(
      r,
      Paint()
        ..shader = spec.createShader(
          Rect.fromLTWH(
            s.width * (.037 * i - .26 * lift),
            0,
            s.width,
            s.width * .555,
          ),
        ),
    );
    c.drawRRect(
      RRect.fromRectAndRadius(r.deflate(.55), const Radius.circular(23.5)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomRight,
          colors: [Color(0xa9ffffff), Color(0x35ffffff), Color(0x65ffffff)],
        ).createShader(r),
    );
  }

  @override
  bool shouldRepaint(_EdgeLight old) => old.i != i || old.lift != lift;
}

// Keep drag motion outside the pass's paint boundary. The laminate still
// owns its own, inner gesture recognizer. A peel can never page the wallet.
class _PassGlide extends StatefulWidget {
  const _PassGlide({
    required this.owner,
    required this.account,
    required this.canChange,
    required this.move,
    required this.child,
  });
  final _OverviewState owner;
  final Account account;
  final bool canChange;
  final ValueChanged<int> move;
  final Widget child;
  @override
  State<_PassGlide> createState() => _PassGlideState();
}

class _PassGlideState extends State<_PassGlide>
    with SingleTickerProviderStateMixin {
  late final dx = AnimationController.unbounded(vsync: this);
  double travel = 0, start = 0, pivot = 0;
  Object? gesture;
  _OverviewState get host => widget.owner;
  bool get selected => host.account == widget.account.id;
  Object get stamp =>
      (host.book, host.book.revision, host.account, host.privacyEpoch.value);
  bool get valid =>
      widget.canChange &&
      host.mounted &&
      host.tab == 4 &&
      !host.interrupted &&
      host.activePointers.length <= 1 &&
      gesture == stamp;

  @override
  void dispose() {
    dx.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_PassGlide old) {
    super.didUpdateWidget(old);
    if (old.account != widget.account ||
        host.reduce ||
        !widget.canChange ||
        gesture != null && !valid) {
      gesture = null;
      dx.value = 0;
    }
  }

  void begin(DragStartDetails details) {
    travel = 0;
    gesture = stamp;
    if (!valid) return cancel();
    dx.stop();
    start = dx.value;
    final height = context.size?.height ?? 0;
    // A rotating card tracks the grip, not an imaginary hinge at the bottom.
    if (height > 0) {
      pivot = (details.localPosition.dy / height * 2 - 1).clamp(-1.0, 1.0);
    }
  }

  void slide(DragUpdateDetails details) {
    if (!valid) return cancel();
    travel += details.delta.dx;
    // Only move an expanded pass. A sideways gap in a closed stack could
    // expose a lower card's intentionally omitted content.
    if (!selected || host.reduce) return;
    final span = context.size?.width ?? 340;
    final free = span * .16;
    final raw = start + travel;
    final excess = math.max(0.0, raw.abs() - free);
    // Track the fingertip directly, then ease into a bounded edge pull.
    dx.value =
        raw.sign *
        (math.min(raw.abs(), free) + excess / (1 + excess / (span * .27)));
  }

  void cancel([double speed = 0]) {
    gesture = null;
    if (dx.value == 0 || dx.isAnimating) return;
    if (host.reduce) {
      dx.value = 0;
      return;
    }
    dx.animateWith(
      SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 610, damping: 39),
        dx.value,
        0,
        speed.clamp(-660.0, 660.0),
        snapToEnd: true,
        tolerance: const Tolerance(distance: .035, velocity: .25),
      ),
    );
  }

  void release(DragEndDetails e) {
    if (!valid) return cancel();
    final speed = e.primaryVelocity ?? 0;
    // A long drag can be deliberate even if the finger stops before release.
    // Returning to the starting point must not turn into an opposite fling.
    final arm = ((context.size?.width ?? 340) * .22).clamp(60.0, 86.0);
    final flick = speed.abs() >= 340;
    final accepted = flick
        ? travel.abs() >= 23 && speed.sign == travel.sign
        : travel.abs() >= arm;
    final intent = travel;
    cancel(accepted ? speed : 0);
    if (!accepted) return;
    widget.move(intent < 0 ? 1 : -1);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    excludeFromSemantics: true,
    dragStartBehavior: DragStartBehavior.down,
    onHorizontalDragStart: widget.canChange ? begin : null,
    onHorizontalDragUpdate: widget.canChange ? slide : null,
    onHorizontalDragEnd: widget.canChange ? release : null,
    onHorizontalDragCancel: widget.canChange ? cancel : null,
    child: AnimatedBuilder(
      animation: dx,
      child: widget.child,
      builder: (ctx, child) {
        final x = dx.value;
        return Transform(
          alignment: Alignment(0, pivot),
          transform: Matrix4.identity()
            ..translateByDouble(x, -x.abs() * .032, 0, 1)
            ..rotateZ(x * .00042),
          child: child,
        );
      },
    ),
  );
}
