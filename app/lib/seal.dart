part of 'main.dart';

const _plastics = [
  (Color(0xffe87684), Color(0xffa9334d)),
  (Color(0xff70da9e), Color(0xff19a257)),
  (Color(0xff73afff), Color(0xff1055d5)),
  (Color(0xff74727a), Color(0xff34323b)),
  (Color(0xff8694e5), Color(0xff3c4998)),
  (Color(0xffffa35b), Color(0xffbd4311)),
  (Color(0xffcce6fb), Color(0xffc0cdf5)),
  (Color(0xfffce7dc), Color(0xffd8d9f2)),
  (Color(0xff435ff8), Color(0xff0827b0)),
  (Color(0xff403e48), Color(0xff141318)),
];

// ID-1 card proportions. Only the full card follows this ratio, not the
// small account summary or the strip exposed by the card in front of it.
const _passHeight = 53.98 / 85.60;
double _passRadius(double width) => width * (3.18 / 85.60);

// A crop belongs to one card or one unsaved draft, never the public logo
// cache. Reuse its compressed bytes across reorder, lift and peel frames.
// Weak owners allow a replaced account or abandoned draft to be collected.
class _PassPhoto extends StatelessWidget {
  const _PassPhoto(this.owner, this.encoded);
  final Object owner;
  final String encoded;
  static final _photos = Expando<({String source, MemoryImage provider})>();

  @override
  Widget build(BuildContext context) {
    var photo = _photos[owner];
    if (photo == null || photo.source != encoded) {
      photo = (source: encoded, provider: MemoryImage(base64Decode(encoded)));
      _photos[owner] = photo;
    }
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xa306101e),
            Color(0x6806101e),
            Color(0x9206101e),
            Color(0xb806101e),
          ],
          stops: [0, .35, .54, 1],
        ),
      ),
      child: Image(
        key: const Key('pass-cover'),
        image: photo.provider,
        fit: BoxFit.cover,
        alignment: Alignment.topCenter,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xff354150)),
      ),
    );
  }
}

class _NetworkName extends StatelessWidget {
  const _NetworkName(this.network, this.ink, {this.inList = false});
  final CardNetwork network;
  final Color ink;
  final bool inList;

  // New square Amex artwork carries its own white lettering on brand blue.
  static bool imageIsLegacyAmex(Uint8List bytes) =>
      bytes.length >= 24 &&
      ByteData.sublistView(bytes).getUint32(16) !=
          ByteData.sublistView(bytes).getUint32(20);

  @override
  Widget build(BuildContext context) {
    final cache = _cacheOf(context);
    final fallback = inList
        ? Center(
            child: Icon(
              network == CardNetwork.none
                  ? Icons.block_rounded
                  : Icons.credit_card_rounded,
              color: ink,
              size: 20,
            ),
          )
        : fitText(
            context.uiLabel(network.label),
            type(15.2, color: ink, weight: strong),
            alignment: Alignment.centerRight,
          );
    if (cache == null || network == CardNetwork.none) return fallback;
    final mark = networkEmblems.firstWhere((e) => e.network == network);
    cache.request(mark);
    final darkSurface = inList ? context.dark : ink == Colors.white;
    return ValueListenableBuilder<Uint8List?>(
      valueListenable: cache.slot(mark),
      builder: (ctx, bytes, _) {
        if (bytes == null) return fallback;
        final image = Image.memory(
          bytes,
          key: Key('card-mark-${network.name}'),
          filterQuality: FilterQuality.high,
          width: inList ? 52 : 72,
          height: inList ? 32 : 36,
          fit: BoxFit.contain,
          alignment: inList ? Alignment.center : Alignment.centerRight,
          color: switch (network) {
            CardNetwork.amex when !darkSurface && imageIsLegacyAmex(bytes) =>
              const Color(0xff006fcf),
            CardNetwork.visa when darkSurface => Colors.white,
            _ => null,
          },
          excludeFromSemantics: inList,
          semanticLabel: ctx.uiLabel(network.label),
          errorBuilder: (_, _, _) => fallback,
        );
        return Align(
          alignment: inList ? Alignment.center : Alignment.centerRight,
          child: network == CardNetwork.discover && darkSurface
              ? ColorFiltered(
                  // Lift neutral letters to white without bleaching the
                  // orange (231,120,43) disc. Alpha is unchanged.
                  colorFilter: const ColorFilter.matrix([
                    -.13,
                    0,
                    .13,
                    0,
                    255,
                    -1.13,
                    1,
                    .13,
                    0,
                    255,
                    -1.13,
                    0,
                    1.13,
                    0,
                    255,
                    0,
                    0,
                    0,
                    1,
                    0,
                  ]),
                  child: image,
                )
              : image,
        );
      },
    );
  }
}

class _AccountEmblem extends StatelessWidget {
  const _AccountEmblem(
    this.card,
    this.size, {
    super.key,
    this.clipGlyph = true,
  });
  final Account card;
  final double size;
  final bool clipGlyph;
  @override
  Widget build(BuildContext context) {
    if (card.type.receivableOrDebt) {
      if (card.emblem.isNotEmpty) {
        return BrandTile.stored(card.emblem, size);
      }
      return _loanArt(context, card.name, _loanLook(card), size);
    }
    final style = card.style % _plastics.length;
    final ink = switch (style) {
      6 => const Color(0xff188afe),
      3 => const Color(0xffb12f38),
      4 => const Color(0xff282531),
      _ => _plastics[style].$2,
    };
    final bank = card.bank;
    if (bank != null &&
        bank.isNotEmpty &&
        card.icon == 33 &&
        card.emblem.isEmpty &&
        _bankIcon(bank) == 33) {
      return _BankLogo(bank, size);
    }
    // Only old cards used a name as a fallback for the issuing bank.
    // Explicitly choosing “None” must survive an issuer-like nickname.
    final separate = bank != null && (card.type.isBankCard || bank.isNotEmpty);
    final id = card.icon >= 16 || separate
        ? card.icon
        : _issuerMatch(card.name);
    return _Mark(
      id < 0 ? card.icon : id,
      size,
      photo: card.emblem,
      brandName: separate ? '' : card.name,
      tint: ink,
      clipGlyph: clipGlyph,
    );
  }
}

class _AccountPass extends StatefulWidget {
  const _AccountPass(
    this.owner,
    this.card, {
    this.compact = false,
    this.occluded = false,
    this.small = false,
    this.active = true,
    this.lift,
    required this.pressed,
  });
  final _OverviewState owner;
  final Account card;
  final bool compact, occluded, active, small;
  final Animation<double>? lift;
  final VoidCallback pressed;
  @override
  State<_AccountPass> createState() => _AccountPassState();
}

class _AccountPassState extends State<_AccountPass>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  AnimationController? _curl;
  final pull = _FilmPull();
  AnimationController get curl => _curl ??= AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
    value: locked ? 0 : 1,
  );
  final touched = ValueNotifier<bool>(false);
  bool interrupted = false, dragging = false;
  int lastNotch = 0;
  // Allow a little travel to engage the tab before the first of six stops.
  // Only direct finger movement can advance it, never the settling spring.
  int get notch => ((curl.value - .06) / .12).floor().clamp(0, 6);
  bool settlingOpen = false;
  _OverviewState get host => widget.owner;
  Account get a => widget.card;
  bool get locked => host.covered(a);
  bool get enabled =>
      host.cardFilm && !host.hidden && widget.active && !widget.compact;
  bool get credit => a.type.debtLike;
  // The amount is typeset once per accepted drag. Never put its glyphs in
  // the shared card skin, a Text widget, the semantics tree or a bitmap.
  TextPainter? _ink;
  int _generation = 0;
  Object? _gesture;
  ModalRoute<dynamic>? _route;
  Object get _identity => (
    host.book,
    host.book.revision,
    host.privacyEpoch.value,
    a,
    host.account,
    today,
  );
  bool get _canTrack =>
      mounted &&
      host.mounted &&
      !interrupted &&
      !host.interrupted &&
      enabled &&
      locked &&
      !widget.occluded &&
      host.tab == (widget.small ? 0 : 4) &&
      (widget.small || host.account == null || host.account == a.id) &&
      switch (WidgetsBinding.instance.lifecycleState) {
        null || AppLifecycleState.resumed => true,
        _ => false,
      };
  bool get _currentDrag =>
      dragging &&
      _canTrack &&
      _route?.isCurrent == true &&
      _gesture == _identity;
  TextPainter? _visibleInk(int generation) =>
      _generation == generation &&
          _currentDrag &&
          host.activePointers.length == 1 &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed
      ? _ink
      : null;

  // The lifted card changes its shine and constraints on every tick. Keep
  // the same emblem (and MemoryImage) for those frames only. Snapshot the
  // mutable style fields so editing/replacing it drops the old image state.
  Object? _markStamp;
  late _AccountEmblem _mark;
  Widget emblem() {
    final stamp = (a, a.name, a.icon, a.style, a.emblem, widget.small);
    if (stamp != _markStamp) {
      _markStamp = stamp;
      _mark = _AccountEmblem(
        a,
        widget.small ? 28 : 34,
        key: UniqueKey(),
        clipGlyph: widget.small,
      );
    }
    return _mark;
  }

  @override
  void didUpdateWidget(_AccountPass old) {
    super.didUpdateWidget(old);
    if (!enabled || old.card != a || host.reduce || dragging && !_currentDrag) {
      stopDrag(rebuild: false);
      pull.reset();
      _curl?.value = locked ? 0 : 1;
    } else if (!dragging &&
        _curl != null &&
        (curl.isAnimating
            ? settlingOpen == locked
            : curl.value != (locked ? 0 : 1))) {
      settle(!locked);
    }
  }

  // Register only for the duration of an active drag. A system interruption
  // must invalidate the gesture, even if it ends after the user comes back.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _interrupt();
  }

  void _otherPointer(PointerEvent event) {
    if (event is PointerDownEvent) _interrupt();
  }

  void _interrupt({bool rebuild = true}) {
    if (!dragging) return;
    interrupted = true;
    stopDrag(rebuild: rebuild);
    pull.reset();
    curl.value = 0;
  }

  void stopDrag({bool rebuild = true}) {
    if (!dragging) return;
    dragging = false;
    WidgetsBinding.instance.removeObserver(this);
    WidgetsBinding.instance.pointerRouter.removeGlobalRoute(_otherPointer);
    _gesture = null;
    _route = null;
    _generation++;
    _ink?.dispose();
    _ink = null;
    if (rebuild) setState(() {});
  }

  @override
  void dispose() {
    stopDrag(rebuild: false);
    touched.dispose();
    _curl?.dispose();
    super.dispose();
  }

  void settle(bool open) {
    settlingOpen = open;
    if (open) {
      pull.detach(curl.value);
    } else if (pull.leaving) {
      pull.reset();
    }
    final dest = open ? 1.0 : 0.0;
    if (host.reduce) {
      curl.value = dest;
      return;
    }
    curl.animateTo(
      dest,
      duration: Duration(
        milliseconds: open
            ? (widget.small ? 460 : 605)
            : (190 + 180 * curl.value).round(),
      ),
      curve: open ? Curves.linear : Curves.easeInOutCubic,
    );
  }

  void toggle(bool open) {
    stopDrag();
    if (!enabled) return;
    settle(open);
    host.sealCard(a, open);
  }

  void cancel() {
    if (!dragging) return;
    stopDrag();
    settle(!locked);
  }

  @override
  Widget build(BuildContext context) {
    // The wallet remains mounted when a sheet or a different tab covers it.
    // Listen to these inherited changes only for the pass being peeled.
    if (dragging &&
        (!TickerMode.valuesOf(context).enabled ||
            ModalRoute.isCurrentOf(context) != true ||
            !_currentDrag)) {
      _interrupt(rebuild: false);
    }
    final style = a.style % _plastics.length;
    final bottom = _plastics[style].$2;
    final photo = a.cardImage.isNotEmpty && !host.hidden;
    final light = !photo && _palePlastic(style), small = widget.small;
    final fg = light ? const Color(0xff24354b) : Colors.white;
    final secondary = fg.withValues(alpha: light ? .68 : .82);
    final radius = small
        ? 23.0
        : _passRadius(math.min(460, MediaQuery.sizeOf(context).width - 32));
    final activity = host.book.cardActivity(a);
    final amount = a.track ? host.book.balance(a.id) : -activity.spent;
    final gap = host.gapCards[a];
    final next = activity.next;
    final label = !a.track
        ? '本月经此支出'
        : credit
        ? '欠款'
        : '余额';
    final blocked = locked || host.hidden;
    final alert = gap?.firstShortage;
    // Only tracked, non-debt accounts participate in fundingGaps. A card
    // activity can also be a transfer, income or a bill beyond that horizon.
    final coveredBills =
        a.track &&
        !credit &&
        !a.archived &&
        !a.type.receivableOrDebt &&
        next != null &&
        next.intent == Flow.expense &&
        activity.pendingCount > 0 &&
        !(next.settleCny && next.fen == 0);
    final status = alert != null
        ? '${shortDate(dateAt(alert))}不足'
        : credit && a.dueDay > 0
        ? '${shortDate(nextCardDue(a.dueDay))}还款'
        : coveredBills
        ? '账单够扣到下月底'
        : next != null
        ? switch (next.intent) {
            Flow.income => '下笔待收',
            Flow.transfer => next.to == a.id ? '下笔转入' : '下笔转出',
            _ => '下笔待扣',
          }
        : !a.track
        ? '不计余额'
        : credit
        ? '暂无待办'
        : '余额正常';
    String detail() => next == null
        ? host.hidden
              ? '金额已隐藏'
              : locked
              ? '保护膜已覆盖$label'
              : '本月支出 ${cash(activity.spent, a.unit)}'
        : alert != null
        ? '下一笔  ${next.title}'
        : '下一笔 ${shortDate(dateAt(next.day))} · ${next.title}';
    final cut = BorderRadius.circular(radius);
    final sign = amount < 0 && !credit
        ? '−'
        : credit && amount > 0
        ? '+'
        : '';
    // Balances have today's value. On a pass without a balance this line
    // describes earlier purchases instead, valued at their posting dates.
    String? conversion() {
      final book = host.book;
      if (blocked || small || a.unit == book.base) return null;
      int? value;
      bool estimate = false;
      if (a.track) {
        value = book.convert(amount, a.unit, book.base);
      } else {
        final month = Period.month.at(0);
        final charges = [
          for (int day = month.start; day <= month.end; day++)
            for (final e in book.postedOn(day))
              if (e.account == a.id && e.flow == Flow.expense) e,
        ];
        if (charges.any((e) => book.postedValue(e) == null)) return '未折合';
        estimate = charges.any(book.estimatesPosted);
        value = book.postedTotal(charges);
      }
      if (value == null) return '未折合';
      return '${estimate ? '估算' : '≈'} $sign${cash(value.abs(), book.base)}';
    }

    late final converted = conversion();
    // The deck changes constraints on every tick. Only recompute the geometry
    // in LayoutBuilder. Reuse text, photo, paint and controls until pass data
    // changes, and never mount the concealed body in the resting fan.
    final nested = !small && widget.compact;
    // Six or more cards can fold on the same frame. A shared faint
    // shadow lets all of them use one nine-slice texture at that point.
    final shadow = nested
        ? const BoxShadow(
            color: Color(0x0c142038),
            blurRadius: 9,
            offset: Offset(0, 3),
          )
        : BoxShadow(
            color: bottom.withValues(alpha: context.dark ? .27 : .24),
            blurRadius: small ? 13 : 22,
            offset: Offset(0, small ? 6 : 10),
          );
    final coated = !small && !photo && (locked || enabled);
    final plastic = Positioned.fill(
      child: coated
          ? CustomPaint(
              painter: _WalletShell(
                style,
                shadow,
                radius,
                enabled ? curl : null,
                widget.lift,
                pull,
              ),
            )
          : CustomPaint(
              // A pass shrinks on every animation tick. Use the same
              // fixed nine-patch as the coated pass rather than rasterising
              // a new shadow for each intermediate height.
              painter: small
                  ? _PaperShadows(radius, shadow, null)
                  : _PassShadow(shadow),
              child: photo
                  ? ClipRRect(
                      borderRadius: cut,
                      child: _PassPhoto(a, a.cardImage),
                    )
                  : DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: _plasticGradient(style),
                        borderRadius: cut,
                      ),
                    ),
            ),
    );
    final rim = Positioned.fill(
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: cut,
            border: Border.all(
              width: .82,
              color: Colors.white.withValues(alpha: light ? .48 : .43),
            ),
          ),
        ),
      ),
    );
    Widget laminate(double corner) => Positioned.fill(
      child: CustomPaint(
        painter: _Laminate(
          enabled ? curl : null,
          widget.lift,
          light,
          radius: corner,
          pull: pull,
        ),
      ),
    );
    late final roundedFilm = laminate(radius);
    late final clippedFilm = laminate(0);
    final lineBalance = host.studio && !small && !widget.active && a.track;
    final header = Row(
      children: [
        emblem(),
        SizedBox(width: small ? 7 : 11),
        Expanded(
          flex: 3,
          child: fitText(
            a.name,
            type(small ? 16 : 18.4, color: fg, weight: strong),
            alignment: Alignment.centerLeft,
          ),
        ),
        if (!small) ...[
          const SizedBox(width: 5),
          Expanded(
            flex: lineBalance ? 3 : 2,
            child: fitText(
              lineBalance
                  ? blocked
                        ? '••••'
                        : '${a.unit == host.book.base ? '' : '${a.unit}  '}${credit && amount < 0 ? '欠 ' : sign}${cash(amount.abs(), a.unit)}'
                  : _accountSubtitle(a),
              lineBalance
                  ? type(16.4, weight: semibold, color: fg)
                  : type(12.5, color: secondary),
              alignment: Alignment.centerRight,
            ),
          ),
        ],
      ],
    );
    late final caption = Row(
      children: [
        Text(label, style: type(12.5, color: secondary)),
        if (a.network != CardNetwork.none) const SizedBox(width: 8),
        if (a.network != CardNetwork.none)
          Expanded(child: _NetworkName(a.network, fg)),
      ],
    );
    late final money = Align(
      alignment: Alignment.centerLeft,
      child: blocked
          ? fitText('••••', type(small ? 21 : 25, color: fg))
          : GestureDetector(
              onTap: enabled && small ? () => toggle(false) : null,
              child: Amount(
                amount.abs(),
                unit: a.unit,
                sign: sign,
                size: small ? 19 : 33,
                hidden: false,
                color: fg,
                align: Alignment.centerLeft,
              ),
            ),
    );
    Widget grip(double w, double height) {
      final span = height * (small ? .68 : .76);
      final edge = small ? w * .47 + 8 : 52.0;
      final edgeHeight = small ? span : math.min(82.0, span);
      void begin(DragStartDetails d, {bool vertical = false}) {
        if (dragging ||
            !_canTrack ||
            host.activePointers.length != 1 ||
            !TickerMode.valuesOf(context).enabled ||
            ModalRoute.isCurrentOf(context) != true) {
          return;
        }
        _route = ModalRoute.of(context);
        _gesture = _identity;
        if (WidgetsBinding.instance.lifecycleState ==
            AppLifecycleState.resumed) {
          _ink = _balanceInk(context, amount, sign, a.unit, small, fg);
        }
        dragging = true;
        WidgetsBinding.instance.addObserver(this);
        WidgetsBinding.instance.pointerRouter.addGlobalRoute(_otherPointer);
        curl.stop();
        final reach = vertical ? span : edgeHeight;
        pull.begin(d.localPosition, height, reach, curl.value, vertical);
        lastNotch = notch;
        setState(() {});
      }

      void update(DragUpdateDetails d) {
        if (!_currentDrag) return _interrupt();
        curl.value = pull.update(d.localPosition, w, height);
        if (notch > lastNotch) {
          lastNotch = notch;
          host.tick();
        }
      }

      void finish(DragEndDetails d) {
        if (!_currentDrag) return _interrupt();
        final speed = d.primaryVelocity ?? 0;
        final opening = pull.vertical ? speed * pull.direction : -speed;
        if (curl.value >= .60 || (curl.value > .26 && opening > 950)) {
          toggle(true);
        } else {
          cancel();
        }
      }

      // The right side accepts pulls in either vertical direction. Only the
      // physical tab owns a sideways peel, so a normal swipe across the face
      // still turns the pass. The centre and left scroll the page freely.
      return Positioned(
        right: small ? -8 : 0,
        top: (height - span) / 2,
        width: small ? edge : math.max(edge, w * .43),
        height: span,
        child: Semantics(
          button: true,
          label: '撕开保护膜查看$label',
          onTap: () => toggle(true),
          child: GestureDetector(
            excludeFromSemantics: true,
            behavior: HitTestBehavior.opaque,
            dragStartBehavior: DragStartBehavior.down,
            onVerticalDragStart: (d) => begin(d, vertical: true),
            onVerticalDragUpdate: update,
            onVerticalDragEnd: finish,
            onVerticalDragCancel: () {
              if (pull.vertical) cancel();
            },
            child: Align(
              alignment: Alignment.centerRight,
              child: SizedBox(
                width: edge,
                height: edgeHeight,
                child: GestureDetector(
                  key: Key('peel-${a.id}'),
                  excludeFromSemantics: true,
                  behavior: HitTestBehavior.opaque,
                  dragStartBehavior: DragStartBehavior.down,
                  onHorizontalDragStart: begin,
                  onHorizontalDragUpdate: update,
                  onHorizontalDragEnd: finish,
                  onHorizontalDragCancel: () {
                    if (!pull.vertical) cancel();
                  },
                ),
              ),
            ),
          ),
        ),
      );
    }

    final statusInk = alert != null && light ? const Color(0xffa64537) : fg;
    late final footer = Row(
      children: [
        Expanded(
          flex: 5,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: small
                  ? EdgeInsets.zero
                  : const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: BoxDecoration(
                color: small ? null : Colors.white.withValues(alpha: .15),
                borderRadius: BorderRadius.circular(14),
              ),
              child: small
                  ? fitText(
                      status,
                      type(12.7, color: secondary, weight: semibold),
                    )
                  : FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            alert != null
                                ? Icons.warning_amber_rounded
                                : coveredBills || (next == null && !credit)
                                ? Icons.check_circle_outline_rounded
                                : Icons.schedule_rounded,
                            color: statusInk,
                            size: 14,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            status,
                            style: type(
                              12.3,
                              color: statusInk,
                              weight: semibold,
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ),
        ),
        if (!small) ...[
          const SizedBox(width: 6),
          Expanded(
            flex: 3,
            child: Semantics(
              label: detail(),
              excludeSemantics: true,
              child: fitText(
                next == null
                    ? detail()
                    : !host.hidden && next.day == alert
                    ? next.title
                    : shortDate(dateAt(next.day)),
                type(12.5, color: secondary),
                alignment: Alignment.centerRight,
              ),
            ),
          ),
        ],
      ],
    );
    // In the fan and packet most passes have only an issuer strip. Keep
    // its widget tree across layout ticks. The render objects still receive
    // the exact changing constraints, including those for photos and shadows.
    Widget? strip;
    (bool, bool)? stripMode;
    return Listener(
      onPointerDown: (_) => interrupted = false,
      onPointerCancel: (_) {
        interrupted = true;
        cancel();
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.pressed,
        onLongPress: widget.small ? () => host.accountActions(a) : null,
        onTapDown: (_) => touched.value = !host.reduce,
        onTapCancel: () => touched.value = false,
        onTapUp: (_) => touched.value = false,
        // A press changes only the transform. Keep the balance, laminate
        // and photo in place until the actual card state changes.
        child: ValueListenableBuilder<bool>(
          valueListenable: touched,
          builder: (_, down, face) => AnimatedScale(
            duration: Duration(milliseconds: host.reduce ? 0 : 115),
            scale: down && !host.reduce ? .987 : 1,
            child: face,
          ),
          child: LayoutBuilder(
            builder: (ctx, box) {
              final w = box.maxWidth, h = box.maxHeight;
              final height = small ? h : w * _passHeight;
              // Slide the printed face behind the packet, retaining the
              // footer baseline. Anchoring it to the *visible* height would
              // sweep the badge up through the balance mid-transition.
              final clip =
                  small ||
                  w < 248 ||
                  (widget.compact ? h < 60 : h < height - .5);
              final fullHeader = small || h >= 67;
              final body =
                  !widget.compact &&
                  h > (small ? 77 : height * .445 + 28) &&
                  !(widget.occluded && (lineBalance || blocked));
              // Reveal the printed details a line at a time as they clear
              // the packet lip. No extra opacity layers at rest.
              Widget printed(Widget row, double bottom) {
                if (small) return row;
                final visible = h >= height - .5 || h >= bottom + 12;
                if (!visible && h <= bottom) return const SizedBox.shrink();
                return _PassPrint(
                  visible ? 255 : ((h - bottom) * 255 / 12).round(),
                  row,
                );
              }

              final headerOnly = !small && !enabled && !body;
              final mode = (clip, fullHeader);
              if (headerOnly && stripMode == mode) return strip!;
              late final moneyOrigin = Offset(
                small ? 14 : 19,
                height * (small ? .45 : .543),
              );
              final generation = _generation;
              final window = _ink != null
                  ? _InkWindow(curl, pull, Size(w, h), moneyOrigin)
                  : null;
              final face = Stack(
                clipBehavior: Clip.none,
                children: [
                  plastic,
                  Positioned.fill(
                    child: ClipRRect(
                      borderRadius: cut,
                      clipBehavior: clip ? Clip.antiAlias : Clip.none,
                      child: Stack(
                        children: [
                          if (!coated && (enabled || locked))
                            clip ? clippedFilm : roundedFilm,
                          Positioned(
                            // Keep the photograph mounted when the separate
                            // moving film is inserted before the header.
                            key: const ValueKey('pass-header'),
                            left: small ? 14 : 19,
                            right: small ? 10 : 19,
                            top: 0,
                            height: small
                                ? 54
                                : fullHeader
                                ? 67
                                : null,
                            bottom: fullHeader ? null : 0,
                            child: header,
                          ),
                          if (widget.occluded && lineBalance)
                            Positioned.fill(
                              child: Semantics(label: '$label · $status'),
                            )
                          else if (widget.occluded && blocked)
                            // Retain the spoken description without laying out
                            // paragraphs and controls behind the next card.
                            Positioned.fill(
                              child: Semantics(
                                label: '$label\n••••\n$status\n${detail()}',
                              ),
                            )
                          else if (body) ...[
                            if (!small)
                              Positioned(
                                left: 19,
                                right: 19,
                                top: height * .445 - 6,
                                height: 34,
                                child: printed(caption, height * .445 + 28),
                              ),
                            Positioned(
                              left: moneyOrigin.dx,
                              right: converted != null
                                  ? w * .415
                                  : (small ? 10 : 19),
                              top: moneyOrigin.dy,
                              height: small ? 29 : 39,
                              child: window == null
                                  ? printed(money, moneyOrigin.dy + 39)
                                  : CustomPaint(
                                      key: const Key('film-preview'),
                                      willChange: true,
                                      painter: _ExposedInk(
                                        window,
                                        () => _visibleInk(generation),
                                        !small && a.unit != host.book.base
                                            ? w * .585 - moneyOrigin.dx
                                            : w,
                                      ),
                                      child: ClipPath(
                                        clipper: window,
                                        clipBehavior: Clip.hardEdge,
                                        child: money,
                                      ),
                                    ),
                            ),
                            if (converted != null && h > moneyOrigin.dy + 39)
                              Positioned(
                                top: height * .57,
                                height: 24,
                                left: w * .601,
                                right: 19,
                                child: fitText(
                                  converted,
                                  type(12.3, color: secondary),
                                  alignment: Alignment.centerRight,
                                ),
                              ),
                            if (small || h > height - 17)
                              Positioned(
                                left: small ? 14 : 19,
                                right: small ? 11 : 19,
                                top: small ? h - 32 : height - 45,
                                height: small ? 19 : 28,
                                child: printed(footer, height - 17),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  rim,
                  if (enabled)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(
                          key: const Key('protective-sheet'),
                          painter: _FoldedFilm(curl, pull, light, small),
                        ),
                      ),
                    ),
                  if (enabled && locked) grip(w, height),
                ],
              );
              if (headerOnly) {
                stripMode = mode;
                strip = face;
              }
              return face;
            },
          ),
        ),
      ),
    );
  }
}

// Keep a line in its existing element as it starts or finishes fading.
// Inserting an Opacity widget only for the fade remounts every paragraph,
// emblem and amount together. At full opacity draw directly into the pass.
class _PassPrint extends SingleChildRenderObjectWidget {
  const _PassPrint(this.alpha, Widget row) : super(child: row);
  final int alpha;

  @override
  _RenderPassPrint createRenderObject(BuildContext context) =>
      _RenderPassPrint(alpha);

  @override
  void updateRenderObject(BuildContext context, _RenderPassPrint renderObject) {
    renderObject.alpha = alpha;
  }
}

class _RenderPassPrint extends RenderProxyBox {
  _RenderPassPrint(this._alpha);
  int _alpha;
  set alpha(int value) {
    if (_alpha == value) return;
    final composited = alwaysNeedsCompositing;
    _alpha = value;
    if (composited != alwaysNeedsCompositing) markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => _alpha > 0 && _alpha < 255;

  @override
  void paint(context, Offset offset) {
    if (_alpha == 255) {
      super.paint(context, offset);
    } else if (_alpha > 0) {
      context.pushOpacity(offset, _alpha, super.paint);
    }
  }
}

// Match Amount's type and fitted baseline, without ever mounting an Amount
// before the user has confirmed the peel. Only the original unit is printed.
TextPainter _balanceInk(
  BuildContext context,
  int amount,
  String sign,
  String currency,
  bool small,
  Color color,
) {
  final size = small ? 19.0 : 33.0;
  final decimals = places(currency);
  final parts = rawUnits(
    amount.abs(),
    decimals,
    group: true,
    compact: decimals > 2,
  ).split('.');
  return TextPainter(
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
    locale: Localizations.localeOf(context),
    text: TextSpan(
      style: DefaultTextStyle.of(context).style.merge(
        type(
          size,
          weight: strong,
          spacing: -size * (small ? .037 : .003),
          height: 1.1,
          color: color,
        ),
      ),
      children: [
        TextSpan(
          text: '$sign${symbolOf(currency)}',
          style: TextStyle(fontSize: size * .56, letterSpacing: -.55),
        ),
        TextSpan(text: ' ${parts.first}'),
        if (parts.length > 1)
          TextSpan(
            text: '.${parts.last}',
            style: TextStyle(
              fontSize: size * .57,
              letterSpacing: small ? -.7 : -.16,
            ),
          ),
      ],
    ),
  )..layout();
}

// Split the hint (attached, left) and the ink (exposed, right) along the
// very same crease used to reflect the sheet. Coordinates are row-local.
class _InkWindow extends CustomClipper<Path> {
  _InkWindow(this.peel, this.pull, this.card, this.origin)
    : super(reclip: peel);
  final Animation<double> peel;
  final _FilmPull pull;
  final Size card;
  final Offset origin;

  Path _half(Size size, {required bool exposed}) {
    final fold = pull.crease(card, peel.value);
    final slope = math.tan(fold.angle);
    final top = fold.x - origin.dx + slope * (fold.y - origin.dy);
    final bottom = top - slope * size.height;
    final edge = (card.width + card.height) * (exposed ? 2 : -2);
    return Path()
      ..moveTo(top, 0)
      ..lineTo(bottom, size.height)
      ..lineTo(edge, size.height)
      ..lineTo(edge, 0)
      ..close();
  }

  @override
  Path getClip(Size size) => _half(size, exposed: false);
  @override
  bool shouldReclip(_InkWindow old) =>
      old.card != card ||
      old.origin != origin ||
      old.peel != peel ||
      old.pull != pull;
}

class _ExposedInk extends CustomPainter {
  _ExposedInk(this.window, this.read, this.available)
    : super(repaint: window.peel);
  final _InkWindow window;
  final TextPainter? Function() read;
  final double available;

  @override
  void paint(Canvas c, Size size) {
    if (size.isEmpty || available <= 0 || window.peel.value <= 0) return;
    final text = read();
    if (text == null || text.size.isEmpty) return;
    final scale = math.min(
      1.0,
      math.min(
        math.min(size.width, available) / text.width,
        size.height / text.height,
      ),
    );
    c.save();
    c.clipRect(Offset.zero & size);
    c.clipPath(window._half(size, exposed: true), doAntiAlias: false);
    c.translate(0, (size.height - text.height * scale) / 2);
    c.scale(scale);
    text.paint(c, Offset.zero);
    c.restore();
  }

  @override
  bool shouldRepaint(_ExposedInk old) =>
      old.window != window || old.available != available || old.read != read;
}

/// The horizontal recognizer keeps vertical scrolling available at rest.
/// Once it wins the gesture, localPosition still has both coordinates. Model
/// the crease normal from the displacement, not the last pointer velocity.
class _FilmPull {
  Offset down = Offset.zero;
  bool vertical = false;
  double direction = 0;
  double start = 0, slope = 0, grip = .5, release = 1;
  bool get leaving => release < 1;

  void reset() {
    slope = start = 0;
    grip = .5;
    release = 1;
  }

  void begin(
    Offset position,
    double height,
    double span,
    double progress,
    bool alongEdge,
  ) {
    down = position;
    grip = unit(.5 + (position.dy - span / 2) / height);
    start = progress;
    release = 1;
    vertical = alongEdge;
    direction = 0;
  }

  double update(Offset position, double width, double height) {
    final d = position - down;
    direction = d.dy.sign;
    // Retain the displacement of the dominant axis for this drag. Pulling
    // back towards the starting point physically lays the film down again.
    final distance = vertical
        ? math.max(d.dy.abs() * width / (.74 * height), -d.dx)
        : -d.dx;
    final travel = start * width + distance;
    slope = (d.dy / math.max(.12 * width, travel)).clamp(-1.22, 1.22);
    // Leave space on the controller for the flight after release.
    return (travel / width).clamp(0.0, .98);
  }

  void detach(double progress) => release = math.min(progress, .98);

  // Once released, the coating leaves the plastic first. The unsupported
  // sheet is still visible as it unfurls. Use one controller to keep these
  // two phases in sync, with no widget builds in between.
  double flight(double p) => leaving ? unit((p - release) / (1 - release)) : 0;
  double attached(double p) {
    if (!leaving) return p;
    final t = unit(flight(p) / (release < .2 ? .52 : .34));
    return release + (1 - release) * (1 - (1 - t) * (1 - t));
  }

  ({double x, double y, double angle}) crease(Size size, double p) {
    final w = size.width, h = size.height;
    // Take up the slack at the pull tab, then follow the touch. Near the
    // far edge let the last corner leave the card without a discontinuity.
    final engagement = unit((p - .025) / .12) * unit((1 - p) * 9);
    return (
      x: w * (1 - p + .048 * engagement),
      y: h * (.5 + (grip - .5) * .62),
      angle: -math.atan(slope * engagement),
    );
  }
}

/// Paint only the free sheet above the printed face. Its outline is the
/// unpeeled rectangle reflected about the moving fold, foreshortened in
/// the surface normal. It never contains a photograph, text or balance.
class _FoldedFilm extends CustomPainter {
  _FoldedFilm(this.peel, this.pull, this.light, this.small)
    : super(repaint: peel);
  final Animation<double> peel;
  final _FilmPull pull;
  final bool light, small;

  static const _frost = [
    Color(0x85ced9ed),
    Color(0x99aac1e0),
    Color(0xa9a1b9d9),
    Color(0xacdde6f3),
    Color(0xa6a7bbdc),
    Color(0xd7e5ecf7),
    Color(0xedffffff),
    Color(0xdda3b3cb),
    Color(0xee475977),
    Color(0xd67a8da9),
    Color(0xf5ffffff),
    Color(0xfff8fbff),
    Color(0x90bbcce8),
  ];
  static const _reflection = [
    0.0,
    .18,
    .305,
    .44,
    .53,
    .706,
    .798,
    .819,
    .85,
    .948,
    .968,
    .991,
    1.0,
  ];
  static const _sheen = [
    Color(0x00061335),
    Color(0x28446589),
    Color(0x32ffffff),
    Color(0x070b3665),
    Color(0x0cffffff),
    Color(0x52ffffff),
    Color(0x0f193355),
  ];
  static const _lines = [0.0, .19, .36, .48, .61, .77, 1.0];

  @override
  void paint(Canvas c, Size size) {
    final p = peel.value;
    if (p >= 1 || size.isEmpty) return;
    final w = size.width, h = size.height;
    final tab = Size(small ? 9 : 16, small ? 20 : 25);
    if (p == 0) {
      c.save();
      c.translate(w - 1, (h - tab.height) / 2);
      drawTab(c, tab, 1);
      c.restore();
      return;
    }
    final flight = pull.flight(p);
    final lift = unit(flight / .46);
    final free = lift * lift * (3 - 2 * lift);
    final fading = unit((flight - .36) / .64);
    final opacity = 1 - fading * fading;
    final initial = pull.leaving ? pull.release : p;
    // Keep the tangent continuous at release. The angle follows the last
    // vertical displacement. A nearly horizontal flick falls to the left.
    final fold = pull.crease(size, initial);
    final spin = pull.slope < -.19 ? 1.0 : -1.0;
    final fall = flight * flight;
    final edge = w + h;
    final radius = small ? 23.0 : _passRadius(w);
    final pressed = .75 + .07 * math.sin(initial * math.pi);
    final compression = pressed + (.995 - pressed) * free;
    final reflection = Matrix4.identity()
      ..scaleByDouble(-compression, 1, 1, 1)
      ..rotateZ(-fold.angle)
      ..translateByDouble(-fold.x, -fold.y, 0, 1);
    final sheet =
        (Path()..addRRect(
              RRect.fromRectAndRadius(
                Offset.zero & size,
                Radius.circular(radius),
              ),
            ))
            .transform(reflection.storage);
    c.save();
    final catchUp = math.max(0.0, .42 - initial) * 1.28;
    c.translate(
      fold.x +
          w * (.075 * math.sin(math.pi * flight) - .43 * fall - catchUp * free),
      fold.y + h * (.29 * fall - spin * .056 * free),
    );
    c.rotate(
      fold.angle * (1 - .58 * free) + spin * (.12 * flight + .69 * fall),
    );
    c.save();
    if (free < 1) {
      c.clipRect(Rect.fromLTRB(-edge, -edge, free * edge * .75, edge));
    }
    final gleam = (small ? 45 : 74) * (.92 + .15 * math.cos(2 * fold.angle));
    final right = (.78 * w + gleam) * free;
    // Two specular bands on the frost follow the normal and the sheet
    // respectively. Both draw straight to the canvas, without a blur layer.
    c.drawPath(
      sheet,
      Paint()
        ..color = Colors.white.withValues(alpha: opacity)
        ..shader = ui.Gradient.linear(
          Offset(right - gleam, 0),
          Offset(right, 0),
          _frost,
          _reflection,
        ),
    );
    c.drawPath(
      sheet,
      Paint()
        ..color = Colors.white.withValues(alpha: opacity)
        ..shader = ui.Gradient.linear(
          Offset(-w * (.52 - .17 * free), -h * .58),
          Offset(.25 * w, .69 * h - pull.slope * h * .27),
          _sheen,
          _lines,
        ),
    );
    c.drawPath(
      sheet,
      Paint()
        ..color = Colors.white.withValues(alpha: .59 * opacity)
        ..strokeWidth = .82
        ..style = PaintingStyle.stroke,
    );
    c.restore();
    if (initial > .015 || !pull.leaving) {
      c.scale(1 - (1 + compression) * unit(p / .08), 1);
      c.rotate(-fold.angle);
      c.translate(w - 1 - fold.x, (h - tab.height) / 2 - fold.y);
      drawTab(c, tab, opacity);
    }
    c.restore();
  }

  void drawTab(Canvas c, Size size, double opacity) {
    final w = size.width, h = size.height;
    final path = Path()
      ..moveTo(0, 0)
      ..cubicTo(w * .3, h * .18, w, h * .08, w, h * .5)
      ..cubicTo(w, h * .92, w * .3, h * .82, 0, h)
      ..close();
    c.drawPath(
      path,
      Paint()
        ..color = (light ? const Color(0xffaed0fd) : Colors.white).withValues(
          alpha: (light ? .69 : .39) * opacity,
        ),
    );
    c.drawPath(
      path,
      Paint()
        ..color = Colors.black.withValues(alpha: .12 * opacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = .7,
    );
    for (int i = 0; i < 3; i++) {
      final x = (.21 + i * .19) * w;
      c.drawLine(
        Offset(x, .315 * h),
        Offset(x, .685 * h),
        Paint()
          ..color = const Color(0xff5570a1).withValues(alpha: .5 * opacity)
          ..strokeWidth = .94,
      );
    }
  }

  @override
  bool shouldRepaint(_FoldedFilm old) =>
      old.peel != peel ||
      old.pull != pull ||
      old.light != light ||
      old.small != small;
}

// Fixed nine-patch is used only for the soft shadow, never the card edge.
const _shadowCorner = 13.5;
bool _palePlastic(int style) => style == 6 || style == 7;
LinearGradient _plasticGradient(int style) => LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [_plastics[style].$1, _plastics[style].$2],
);

/// A palette maps position in the base gradient (x) and position in the
/// reflective stripe (y) to the composed colour. Even while the two move
/// independently it needs only one texture lookup, with no account data.
/// The ten fixed maps total under 1.6 MiB. Corners stay at screen resolution.
class _PassShadow extends CustomPainter {
  const _PassShadow(this.shadow);
  final BoxShadow shadow;
  @override
  void paint(Canvas canvas, Size size) {
    if (!size.isEmpty) {
      _WalletShell.shadowFor(canvas, Offset.zero & size, shadow);
    }
  }

  @override
  bool shouldRepaint(_PassShadow old) => shadow != old.shadow;
}

class _WalletShell extends CustomPainter {
  _WalletShell(
    this.style,
    this.shadow,
    this.radius,
    this.peel,
    this.lift,
    this.pull,
  ) : super(repaint: _filmMotion(peel, lift));
  final int style;
  final BoxShadow shadow;
  final double radius;
  final _FilmPull pull;
  final Animation<double>? peel, lift;
  // This mask has no card contents. Nine-slicing a fixed, modest
  // tile avoids a full-size gaussian blur per card per motion frame.
  static final _shades = <BoxShadow, ui.Image>{};
  static void shadowFor(Canvas canvas, Rect area, BoxShadow shadow) {
    final pad = (shadow.blurSigma * 3).ceilToDouble();
    final span = (_shadowCorner + pad).ceilToDouble() * 2 + 4;
    final tile = Size.square(span + pad * 2);
    final mask = _shades.putIfAbsent(
      shadow,
      () => _materialTexture(tile, 1, (c) {
        final shape = RRect.fromRectAndRadius(
          (Offset(pad, pad) & Size.square(span)),
          const Radius.circular(_shadowCorner),
        );
        c.drawRRect(shape, shadow.toPaint());
      }),
    );
    if (_shades.length > 24) _shades.remove(_shades.keys.first)?.dispose();
    canvas.drawImageNine(
      mask,
      Rect.fromCenter(center: tile.center(Offset.zero), width: 2, height: 2),
      area.shift(shadow.offset).inflate(pad),
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  static const _size = Size(256, 161);
  static final _plates = <int, ui.Image>{};

  static void clear() {
    _disposeTextures(_plates);
    _disposeTextures(_shades);
  }

  static ui.Image _sample(int style) => _materialTexture(_size, 1, (canvas) {
    final rect = Offset.zero & _size;
    final base = _plasticGradient(style);
    final stripe = _stripe(Alignment.topCenter, Alignment.bottomCenter);
    canvas.drawRect(
      rect,
      Paint()..shader = LinearGradient(colors: base.colors).createShader(rect),
    );
    canvas.drawRect(rect, _whiteGlaze(_palePlastic(style)));
    canvas.drawRect(rect, Paint()..shader = stripe.createShader(rect));
  });

  static Matrix4 _transform(Size size, double shine) {
    final w = size.width, h = size.height;
    // Each gradient evaluates dot(point - start, axis) / dot(axis, axis).
    // The material runs corner to corner. The band starts a little before
    // the card's left edge and advances by 35% of its width at mid-lift.
    final base = _size.width / (w * w + h * h);
    final dx = 1.05 * w, dy = .54 * h;
    final stripe = _size.height / (dx * dx + dy * dy);
    final offset = dx * w * (.05 - .35 * shine) - dy * h * .23;
    // ImageShader expects image-to-canvas rather than canvas-to-image.
    return Matrix4.identity()
      ..setEntry(0, 0, w * base)
      ..setEntry(0, 1, h * base)
      ..setEntry(1, 0, dx * stripe)
      ..setEntry(1, 1, dy * stripe)
      ..setEntry(1, 3, offset * stripe)
      ..invert();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final area = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    shadowFor(canvas, rect, shadow);
    // A lifted flap exposes the uncoated plastic, so it needs the actual
    // fold and shadow rather than a lookup in the fully coated material.
    if ((peel?.value ?? 0) > 0) {
      canvas.drawRRect(
        area,
        Paint()..shader = _plasticGradient(style).createShader(rect),
      );
      _Laminate(
        peel,
        lift,
        _palePlastic(style),
        radius: radius,
        pull: pull,
      ).paint(canvas, size);
      return;
    }
    final image = _plates.putIfAbsent(style, () => _sample(style));
    final shader = ui.ImageShader(
      image,
      TileMode.clamp,
      TileMode.clamp,
      _transform(size, _glint(lift)).storage,
      filterQuality: FilterQuality.low,
    );
    canvas.drawRRect(area, Paint()..shader = shader);
    shader.dispose();
  }

  @override
  bool shouldRepaint(_WalletShell old) =>
      old.radius != radius ||
      old.style != style ||
      old.shadow != shadow ||
      old.pull != pull ||
      old.peel != peel ||
      old.lift != lift;
}

Listenable? _filmMotion(Animation<double>? peel, Animation<double>? lift) =>
    peel != null && lift != null
    ? Listenable.merge([peel, lift])
    : peel ?? lift;
double _glint(Animation<double>? lift) {
  final progress = lift?.value ?? 1;
  return progress == 1 ? 0.0 : math.sin(progress * math.pi);
}

Paint _whiteGlaze(bool light) =>
    Paint()..color = Colors.white.withValues(alpha: light ? .20 : .126);
LinearGradient _stripe(Alignment begin, Alignment end) => LinearGradient(
  begin: begin,
  end: end,
  colors: const [
    Color(0x24ffffff),
    Color(0x0701204c),
    Color(0x30ffffff),
    Color(0x03ebf4ff),
    Color(0x0201306f),
    Color(0x1404224d),
    Color(0x43ffffff),
    Color(0x0c012961),
    Color(0x07042754),
  ],
  stops: const [0, .218, .307, .464, .652, .711, .784, .844, 1],
);

class _Laminate extends CustomPainter {
  _Laminate(this.peel, this.lift, this.light, {this.radius = 0, this.pull})
    : super(repaint: _filmMotion(peel, lift));
  final Animation<double>? peel, lift;
  final bool light;
  final double radius;
  final _FilmPull? pull;
  @override
  void paint(Canvas c, Size size) {
    final curl = pull?.attached(peel?.value ?? 0) ?? (peel?.value ?? 0);
    if (curl >= 1) return;
    final shine = _glint(lift);
    final rect = Offset.zero & size;
    final film = _stripe(
      Alignment(-1.1 + shine * .7, -.54),
      Alignment(1 + shine * .7, .54),
    );
    final glaze = _whiteGlaze(light);
    final gloss = Paint()..shader = film.createShader(rect);
    // Keep the attached coating inside the card. Its boundary is exactly
    // the half-plane against which the free sheet above the text reflects.
    if (curl > 0) {
      final fold = pull!.crease(size, curl);
      final edge = size.width + size.height;
      c.save();
      c.translate(fold.x, fold.y);
      c.rotate(fold.angle);
      c.clipRect(Rect.fromLTRB(-edge, -edge, 0, edge));
      c.rotate(-fold.angle);
      c.translate(-fold.x, -fold.y);
    }
    if (radius > 0) {
      final area = RRect.fromRectAndRadius(rect, Radius.circular(radius));
      c.drawRRect(area, glaze);
      c.drawRRect(area, gloss);
    } else {
      c.drawRect(rect, glaze);
      c.drawRect(rect, gloss);
    }
    if (curl > 0) c.restore();
  }

  @override
  bool shouldRepaint(_Laminate old) =>
      old.peel != peel ||
      old.lift != lift ||
      old.pull != pull ||
      old.light != light ||
      old.radius != radius;
}
