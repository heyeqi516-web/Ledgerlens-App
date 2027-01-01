part of 'main.dart';

// Shared chrome for a scheduled item and an outstanding balance. The paper
// keeps one size across both routes so the cutout sits above the amount.
class _BillPage extends StatelessWidget {
  const _BillPage(
    this.body, {
    this.title = '',
    this.tint,
    this.edit,
    this.add,
    this.gutter = 16,
  });
  final String title;
  final Color? tint;
  final VoidCallback? edit, add;
  final List<Widget> body;
  final double gutter;
  @override
  Widget build(BuildContext context) {
    final dark = context.dark;
    final top = tint ?? context.sheet;
    final gradient = tint != null && top.computeLuminance() < .62;
    final vivid = gradient && !dark;
    final pinned = body.firstOrNull is _BillTicket;
    final middle = mix(top, const Color(0xff76829a), dark ? 0.62 : .47);
    final colors = gradient
        ? dark
              ? [
                  mix(middle, context.sheet, .91),
                  mix(middle, context.sheet, .61),
                  mix(middle, context.sheet, .83),
                  context.sheet,
                ]
              : [
                  mix(middle, const Color(0xff29394d), .61),
                  mix(middle, const Color(0xff648bc3), .29),
                  mix(middle, context.sheet, .47),
                  context.sheet,
                ]
        : [top, context.sheet, context.sheet, context.sheet];
    final safe = MediaQuery.paddingOf(context);
    Widget action(String text, IconData icon, VoidCallback tap) => vivid
        ? _CalendarControl(text, tap, icon: icon)
        : ActionIcon(
            icon,
            text,
            tap,
            fill: dark
                ? context.surface.withValues(alpha: .78)
                : context.surface,
            raised: true,
            size: icon == Icons.add_rounded ? 25 : 21,
          );
    final header = Row(
      children: [
        action('返回', Icons.arrow_back_rounded, () => Navigator.pop(context)),
        const SizedBox(width: 14),
        Expanded(
          child: fitText(
            title,
            type(
              21,
              weight: FontWeight.w800,
              color: vivid ? Colors.white : context.text,
            ),
            alignment: Alignment.centerLeft,
          ),
        ),
        if (edit != null) action('编辑', Icons.edit_outlined, edit!),
        if (add != null)
          action(title == '周期账单' ? '添加周期账单' : '添加', Icons.add_rounded, add!),
      ],
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark || vivid
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: context.sheet,
        body: DefaultTextStyle.merge(
          style: TextStyle(color: context.text),
          child: Stack(
            children: [
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: colors,
                      stops: const [0, .42, .71, .87],
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: SafeArea(
                  top: false,
                  bottom: false,
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 660),
                      child: SingleChildScrollView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: EdgeInsets.fromLTRB(
                          gutter,
                          safe.top + (pinned ? 76 : 8),
                          gutter,
                          safe.bottom + 26,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (!pinned)
                              Padding(
                                padding: EdgeInsets.fromLTRB(
                                  16 - gutter,
                                  0,
                                  16 - gutter,
                                  20,
                                ),
                                child: header,
                              ),
                            ...body,
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: Container(
                    height: safe.top + 12,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          colors.first,
                          colors.first.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (pinned)
                Positioned(
                  top: safe.top + 8,
                  left: 16 + safe.left,
                  right: 16 + safe.right,
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 628),
                      child: header,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BillBlock extends StatelessWidget {
  const _BillBlock(
    this.children, {
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
    this.shade = true,
    this.fixedShadow = false,
    this.rules = true,
    this.radius = 24,
  });
  final List<Widget> children;
  final EdgeInsets padding;
  final bool rules, shade, fixedShadow;
  final double radius;
  static const _shadows = [
    BoxShadow(color: Color(0x09040512), offset: Offset(0, 5), blurRadius: 22),
    BoxShadow(color: Color(0x06040512), offset: Offset(0, 1), blurRadius: 3),
  ];
  @override
  Widget build(BuildContext context) {
    final visible = shade && !context.dark;
    final body = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: visible && !fixedShadow ? _shadows : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (int i = 0; i < children.length; i++) ...[
            if (i > 0 && rules) _rule(context),
            children[i],
          ],
        ],
      ),
    );
    if (!fixedShadow || !visible) return body;
    return CustomPaint(
      painter: _PaperShadows(radius, _shadows.first, _shadows.last),
      child: body,
    );
  }
}

class _BillHeading extends StatelessWidget {
  const _BillHeading(this.text, [this.trailing = '', this.small = false]);
  final String text, trailing;
  final bool small;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      small ? 8 : 4,
      small ? 21 : 25,
      8,
      small ? 9 : 12,
    ),
    child: Row(
      children: [
        Expanded(
          child: fitText(
            text,
            type(
              small ? 13.5 : 18,
              weight: strong,
              color: small ? context.secondary : context.text,
            ),
            alignment: Alignment.centerLeft,
          ),
        ),
        if (trailing.isNotEmpty)
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: fitText(
                trailing,
                type(13, color: context.secondary),
                alignment: Alignment.centerRight,
              ),
            ),
          ),
      ],
    ),
  );
}

class _BillLine extends StatelessWidget {
  const _BillLine(this.label, this.value, {this.tap, this.icon});
  final String label, value;
  final VoidCallback? tap;
  final Widget? icon;
  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: tap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 49),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Flexible(child: Text(label, style: type(14.5, color: context.secondary))),
            const SizedBox(width: 9),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: Container(
                  decoration: icon == null
                      ? null
                      : BoxDecoration(
                          color: mix(context.surface, context.text, .069),
                          borderRadius: BorderRadius.circular(18),
                        ),
                  padding: icon == null
                      ? null
                      : const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon != null) ...[icon!, const SizedBox(width: 6)],
                      Flexible(
                        child: Text(
                          value,
                          textAlign: TextAlign.end,
                          style: type(icon == null ? 15 : 13, weight: semibold),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (tap != null)
              Icon(
                Icons.chevron_right_rounded,
                size: 16,
                color: context.secondary,
              ),
          ],
        ),
      ),
    ),
  );
}

class _BillNotch extends CustomClipper<Path> {
  const _BillNotch();
  @override
  Path getClip(Size s) {
    const r = 11.0;
    final h = s.height * .63;
    final base = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(32)),
      );
    final cuts = Path()
      ..addOval(Rect.fromCircle(center: Offset(0, h), radius: r))
      ..addOval(Rect.fromCircle(center: Offset(s.width, h), radius: r));
    return Path.combine(PathOperation.difference, base, cuts);
  }

  @override
  bool shouldReclip(_BillNotch old) => false;
}

class _BillTicket extends StatelessWidget {
  const _BillTicket({
    required this.logo,
    required this.title,
    required this.subtitle,
    required this.raw,
    required this.code,
    required this.hidden,
    this.detail = '',
  });
  final Widget logo;
  final String title, subtitle, detail, code;
  final int raw;
  final bool hidden;
  @override
  Widget build(BuildContext context) {
    return Center(
      child: PhysicalShape(
        elevation: 10,
        shadowColor: Colors.black.withValues(alpha: .36),
        clipper: const _BillNotch(),
        color: context.surface,
        clipBehavior: Clip.antiAlias,
        child: Container(
          width: 200,
          height: 306,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: context.dark
                  ? const [Color(0xff35353a), Color(0xff1f1f23)]
                  : const [Color(0xfffcfcfd), Color(0xfff4f5fa)],
            ),
          ),
          child: Column(
            children: [
              SizedBox(
                height: 192,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Column(
                    children: [
                      const SizedBox(height: 26),
                      logo,
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 28,
                        child: fitText(title, type(21, weight: semibold)),
                      ),
                      const SizedBox(height: 2),
                      SizedBox(
                        height: 22,
                        child: fitText(
                          subtitle,
                          type(16, color: context.secondary),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (int i = 0; i < 15; i++)
                    Container(
                      width: 7,
                      height: 1.1,
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      color: context.secondary.withValues(alpha: .42),
                    ),
                ],
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 17),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Amount(raw, size: 37, unit: code, hidden: hidden),
                      if (detail.isNotEmpty && !hidden) ...[
                        const SizedBox(height: 6),
                        fitText(detail, type(16, color: context.secondary)),
                      ],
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
}

class _BillStrip extends StatelessWidget {
  const _BillStrip(this.status, this.actions, {this.tap});
  final String status;
  final List<(String, IconData, VoidCallback)> actions;
  final VoidCallback? tap;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      const SizedBox(height: 16),
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: tap,
        child: Container(
          height: 35,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: BoxDecoration(
            color: context.surface.withValues(alpha: .85),
            borderRadius: BorderRadius.circular(22),
          ),
          child: fitText(status, type(14.5, weight: semibold)),
        ),
      ),
      if (actions.isNotEmpty) ...[
        const SizedBox(height: 22),
        Row(
          children: [
            for (int i = 0; i < actions.length; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(
                child: Builder(
                  builder: (ctx) {
                    final (name, icon, go) = actions[i];
                    final color = name == '取消账单' || name == '删除'
                        ? ctx.accent
                        : ctx.text;
                    return Semantics(
                      button: true,
                      child: GestureDetector(
                        key: switch (name) {
                          '还一笔' || '收一笔' => const Key('repay'),
                          '撤销本期' => const Key('reverse-receipt'),
                          '标记已扣' ||
                          '标记已收' ||
                          '确认转账' ||
                          '撤销已扣' ||
                          '撤销已收' ||
                          '撤销转账' => const Key('confirm-due'),
                          _ => null,
                        },
                        behavior: HitTestBehavior.opaque,
                        onTap: go,
                        child: Container(
                          height: 64,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          decoration: BoxDecoration(
                            color: ctx.surface,
                            borderRadius: BorderRadius.circular(19),
                            boxShadow: ctx.dark
                                ? null
                                : const [
                                    BoxShadow(
                                      color: Color(0x0b030517),
                                      offset: Offset(0, 4),
                                      blurRadius: 14,
                                    ),
                                  ],
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(icon, color: color, size: 21),
                              const SizedBox(height: 4),
                              Flexible(
                                child: fitText(name, type(13, color: color)),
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
          ],
        ),
      ],
      const SizedBox(height: 16),
    ],
  );
}

String _when(int day) => switch (day) {
  0 => '今天',
  1 => '明天',
  2 => '后天',
  -1 => '昨天',
  < 0 => '逾期 ${-day} 天',
  _ => '$day 天后',
};
String _longDay(int day) => '${dateAt(day).year}年${shortDate(dateAt(day))}';
String _shortDay(int day) => shortDate(dateAt(day));
String _conciseCash(int amount, String currency) {
  final digits = places(currency);
  return '${symbolOf(currency)}${rawUnits(amount, digits, group: true, compact: true)}';
}

String _cycle(Repeat cycle, [int everyDays = 0]) =>
    cycle == Repeat.daily && everyDays > 1
    ? '每 $everyDays 天'
    : cycle == Repeat.quarterly
    ? '每季度'
    : cycle.label;

// Generic local symbols. No third-party game art, logos or online lookups.
(Color, IconData) _billSymbol(String name) {
  const specific = <String, (Color, IconData)>{
    '1Password': (Color(0xff3277e5), Icons.key_rounded),
    '中国移动': (Color(0xff0e9cb7), Icons.wifi_rounded),
    '中国电信': (Color(0xff3189e0), Icons.router_outlined),
    'Claude': (Color(0xffdc7956), Icons.wb_sunny_outlined),
    'ChatGPT': (Color(0xff292931), Icons.bubble_chart_outlined),
    'Google AI': (Color(0xff4985e6), Icons.auto_awesome_outlined),
    'Gemini': (Color(0xff4985e6), Icons.auto_awesome_outlined),
    'YouTube': (Color(0xfff32143), Icons.play_circle_outline_rounded),
    'Telegram': (Color(0xff0c97c9), Icons.send_rounded),
    'Spotify': (Color(0xff169956), Icons.graphic_eq_rounded),
    'iCloud': (Color(0xff4baff4), Icons.cloud_outlined),
    'X 订阅': (Color(0xff22232a), Icons.tag_rounded),
    'Copilot': (Color(0xff394250), Icons.code_rounded),
    'Firecrawl': (Color(0xffec6723), Icons.local_fire_department_outlined),
    'Workers': (Color(0xfff18422), Icons.cloud_queue_rounded),
    '原神': (Color(0xff655f9b), Icons.star_border_rounded),
    '崩坏': (Color(0xffc3709a), Icons.rocket_launch_outlined),
    '鸣潮': (Color(0xff3683ac), Icons.waves_rounded),
    '绝区零': (Color(0xffed8621), Icons.bolt_rounded),
  };
  for (final e in specific.entries) {
    if (name.startsWith(e.key)) return e.value;
  }
  final title = name.split(' · ').first;
  final index = _gameList.indexOf(
    _membershipSources[title] ?? title.replaceFirst(RegExp(r' 月卡$'), ''),
  );
  if (index >= 0) {
    const gameIcons = [
      Icons.diamond_outlined,
      Icons.shield_outlined,
      Icons.bolt_outlined,
      Icons.sports_esports_outlined,
      Icons.auto_awesome_rounded,
      Icons.rocket_launch_outlined,
      Icons.ac_unit_rounded,
      Icons.forest_outlined,
    ];
    return (
      _receiptPalette[(index * 13 + 2) % 17],
      gameIcons[index % gameIcons.length],
    );
  }
  const symbols = [
    Icons.auto_awesome_outlined,
    Icons.code_rounded,
    Icons.movie_outlined,
    Icons.music_note_outlined,
    Icons.sports_esports_outlined,
    Icons.cloud_outlined,
    Icons.dns_outlined,
    Icons.phone_android_rounded,
    Icons.forum_outlined,
    Icons.edit_calendar_outlined,
    Icons.menu_book_outlined,
    Icons.house_outlined,
  ];
  for (int i = 0; i < _serviceGroups.length; i++) {
    if (_serviceGroups[i].$2.any(name.startsWith)) {
      return (
        _receiptPalette[name.codeUnits.fold<int>(0, (a, b) => a + b) % 17],
        symbols[i],
      );
    }
  }
  return (const Color(0xff797982), Icons.receipt_long_outlined);
}

class _BillIcon extends StatelessWidget {
  const _BillIcon(this.name, this.size, {this.framed = false});
  final String name;
  final double size;
  final bool framed;
  @override
  Widget build(BuildContext context) {
    final result = _fallback(context);
    return autoMark(context, name, size, result) ?? result;
  }

  Widget _fallback(BuildContext context) {
    final look = _billSymbol(name);
    if (framed && look.$1 != const Color(0xff797982)) {
      return _ReceiptEmblem(look, size: size);
    }
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * .075),
      decoration: BoxDecoration(
        color: context.dark ? const Color(0xff323238) : Colors.white,
        boxShadow: context.dark
            ? null
            : [
                BoxShadow(
                  color: const Color(0x12000000),
                  blurRadius: size * .17,
                  offset: Offset(0, size * .04),
                ),
              ],
        borderRadius: BorderRadius.circular(size * .25),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: look.$1,
          borderRadius: BorderRadius.circular(size * .19),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [mix(look.$1, Colors.white, .16), look.$1],
          ),
        ),
        child: Center(
          child: look.$1 == const Color(0xff797982)
              ? Text(
                  '自',
                  style: type(size * .40, weight: strong, color: Colors.white),
                )
              : Icon(look.$2, size: size * .50, color: Colors.white),
        ),
      ),
    );
  }
}

// Because all displayed amounts come from actual occurrences, yearly billing,
// months with fewer than 31 days, skipped periods and finite plans all agree
// with the report even when a user changes an existing plan.
extension _BillRoutes on _OverviewState {
  Iterable<Entry> _annualCharges(Entry p) {
    if (p.paused || p.transfer || p.repeat == Repeat.once) {
      return const <Entry>[];
    }
    final from = dayOffset(DateTime(today.year, today.month + 1));
    final end = math.min(
      lastDay,
      dayOffset(DateTime(today.year + 1, today.month + 1)) - 1,
    );
    return book.occurrences(p, from, end);
  }

  bool get _billingEnabled =>
      book.options['postDue'] == true ||
      (book.options['postDue'] == null &&
          !book.plans.values.any((p) => p.auto));

  Future<void> _changeBilling(bool enable) async {
    if (enable &&
        !await archiveConfirm('开启到期自动记账？', '从今天起，开启自动记账的账单到期时会记入流水。', '开启')) {
      return;
    }
    if (!mounted) return;
    mutate(() {
      book.options['postDue'] = enable;
      if (enable) book.options['autoFrom'] = stamp(today);
    });
    if (enable) checkClock();
    tick();
  }

  Future<void> _billingPage() async {
    await surface<void>(
      (context) => StatefulBuilder(
        builder: (ctx, redraw) {
          Future<void> run(Future<void> Function() go) async {
            await go();
            if (ctx.mounted) redraw(() {});
          }

          final byCreation = <String, int>{};
          int ordinal = 0;
          for (final p in book.plans.values) {
            byCreation[p.id] = ordinal++;
          }
          final active = <Entry>[],
              incomes = <Entry>[],
              transfers = <Entry>[],
              paused = <Entry>[],
              past = <Entry>[];
          final paidPlans = <Entry>[];
          for (final p in book.plans.values.where(
            (e) => e.settlementId == null,
          )) {
            if (p.paused) {
              paused.add(p);
              continue;
            }
            final next = book.nextDue(p);
            if (next == null) {
              past.add(p);
              continue;
            }
            if (p.intent == Flow.expense) {
              active.add(next);
              paidPlans.add(p);
            } else if (p.transfer) {
              transfers.add(next);
            } else {
              incomes.add(next);
            }
          }
          final annualItems = paidPlans.expand(_annualCharges);
          final annual = book.costOf(annualItems, target: book.base);
          final monthlyCost = book.costOf(
            annualItems,
            target: book.base,
            divisor: 12,
          );
          for (final list in [active, incomes, transfers, paused, past]) {
            list.sort((a, b) {
              final date = a.day.compareTo(b.day);
              if (date != 0) return date;
              final time = a.time.compareTo(b.time);
              if (time != 0) return time;
              return byCreation[a.id]!.compareTo(byCreation[b.id]!);
            });
          }
          Widget item(Entry e, String group) {
            final sub = group == '已暂停' || group == '已结束'
                ? '${_cycle(e.repeat, e.everyDays)} · $group'
                : '${_cycle(e.repeat, e.everyDays)}  ·  下次 ${_shortDay(e.day)}（${_when(e.day)}）';
            return GestureDetector(
              key: Key('bill-row-${e.id}'),
              behavior: HitTestBehavior.opaque,
              onTap: () => run(() => plannedDetail(e)),
              child: SizedBox(
                height: 69,
                child: Row(
                  children: [
                    const SizedBox(width: 14),
                    _EntryIcon(book, e, size: 40),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 7,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            e.title,
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                            style: type(15.7, weight: semibold),
                          ),
                          const SizedBox(height: 5),
                          fitText(
                            sub,
                            type(
                              12.5,
                              color: e.day < 0 ? ctx.accent : ctx.secondary,
                            ),
                            alignment: Alignment.centerLeft,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      flex: 4,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            fitText(
                              visibleCash(e.raw, e.unit),
                              type(14.5, weight: strong),
                            ),
                            const SizedBox(height: 5),
                            fitText(
                              book.nameOf(e.account),
                              type(12.3, color: ctx.secondary),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                  ],
                ),
              ),
            );
          }

          final enabled = _billingEnabled;
          return _BillPage(
            [
              _BillBlock([
                Padding(
                  padding: const EdgeInsets.fromLTRB(1, 16, 0, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('每月固定支出', style: type(14, color: ctx.secondary)),
                      const SizedBox(height: 4),
                      Amount(
                        monthlyCost,
                        unit: book.base,
                        size: 33,
                        hidden: hidden,
                        align: Alignment.centerLeft,
                      ),
                      const SizedBox(height: 5),
                      fitText(
                        '${active.length} 个在扣  ·  一年约 ${hidden ? '••••' : book.displayUnits(annual)}',
                        type(13, color: ctx.secondary),
                      ),
                    ],
                  ),
                ),
                Semantics(
                  toggled: enabled,
                  child: GestureDetector(
                    key: const Key('bill-auto'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => run(() => _changeBilling(!enabled)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '到期自动记一笔',
                                  style: type(15, weight: semibold),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '每一期到了日期，自动记成一笔支出或收入（从开始记账那天算起）',
                                  style: type(
                                    12.6,
                                    height: 1.4,
                                    color: ctx.secondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 16),
                          _Toggle(enabled),
                        ],
                      ),
                    ),
                  ),
                ),
              ]),
              if (book.plans.values.every((p) => p.settlementId != null))
                Padding(
                  padding: const EdgeInsets.only(top: 29),
                  child: Column(
                    children: [
                      emptyMessage('还没有周期账单'),
                      _Button(
                        '添加周期账单',
                        () => run(servicePicker),
                        primary: true,
                        fill: true,
                        icon: Icons.add_rounded,
                      ),
                    ],
                  ),
                ),
              for (final (heading, list) in [
                ('在扣', active),
                ('待收', incomes),
                ('待转', transfers),
                ('已暂停', paused),
                ('已结束', past),
              ])
                if (list.isNotEmpty) ...[
                  _BillHeading(heading, '${list.length} 个', true),
                  _BillBlock(
                    [for (final e in list) item(e, heading)],
                    padding: EdgeInsets.zero,
                    shade: false,
                  ),
                ],
              const SizedBox(height: 18),
              if (active.isNotEmpty) ...[
                recurringSummary(),
                const SizedBox(height: 18),
              ],
              _BillBlock([
                _BillLine('账单提醒', reminderLabel, tap: () => run(reminderPage)),
                if (enabled && !book.demo)
                  _BillLine(
                    '开始记账',
                    book.options['autoFrom'] ?? '今天',
                    tap: () => run(_autoStart),
                  ),
              ]),
            ],
            title: '周期账单',
            add: () => run(servicePicker),
          );
        },
      ),
      routeName: 'plans',
    );
  }

  Future<void> _autoStart() async {
    final result = await chooseDay(
      parseDate(book.options['autoFrom'] ?? '') ?? 0,
      '00:00',
      title: '从哪天开始',
    );
    if (result == null || !mounted) return;
    final eligible = book
        .upcoming(result.$1, 0, autoOnly: true)
        .where(
          (e) =>
              !book.autoHolds.contains(e.occurrenceKey) &&
              (!e.settleCny || book.billDebitFen(e, e.day) != null) &&
              (e.day < 0 || e.time.compareTo(clockTime()) <= 0),
        )
        .length;
    if (eligible > 0 &&
        !await archiveConfirm('补记 $eligible 笔？', '已确认的账单不会重复入账。', '补记')) {
      return;
    }
    if (!mounted) return;
    mutate(() {
      book.options['postDue'] = true;
      book.options['autoFrom'] = stamp(dateAt(result.$1));
      if (!book.demo) book.postDue(start: result.$1);
    });
  }

  Future<void> _billDetails(Entry requested) async {
    // The selected ticket is a preview. Only the earliest unsettled
    // occurrence shown in the status strip can be applied or skipped.
    // This sheet owns the just-posted occurrence. The next due date may
    // advance, but this sheet never silently starts operating on that date.
    ({Entry ticket, Entry charge, Entry posted})? confirmation;
    // A quiet page may not render any frames between two separate taps.
    // Use elapsed time instead of the timestamp of the most recent frame.
    Timer? cooldown;
    bool guardingSkip = false;
    bool acceptTap({bool skipping = false}) {
      if (cooldown?.isActive == true && guardingSkip == skipping) return false;
      cooldown?.cancel();
      guardingSkip = skipping;
      cooldown = Timer(const Duration(milliseconds: 380), () {});
      return true;
    }

    bool paying = false;
    await surface<void>(
      (context) => watchLedger((ctx) {
        final p = book.plans[requested.id];
        if (p == null) return _BillPage([emptyMessage('账单已移出')]);
        final first = book.nextDue(p);
        final ended = !p.paused && first == null;
        final pinned = confirmation;
        final posted =
            pinned != null &&
                book.linked.containsKey(pinned.charge.occurrenceKey)
            ? pinned
            : null;
        final due =
            posted?.ticket ??
            book.occurrences(p, requested.day, requested.day).firstOrNull ??
            first ??
            (p.paused ? p.copy(day: requested.day) : p);
        final preview = first != null && due.day != first.day;
        final history = book.chargeHistory(p);
        final split = history.rows.length > history.count;
        final redirected =
            posted != null &&
            (book.linked[posted.charge.occurrenceKey] != posted.posted.id ||
                book.records[posted.posted.id]?.advanceId != null);
        final totals = [
          if (hidden)
            '••••'
          else ...[
            if (history.unpriced == 0 || history.unpriced < history.rows.length)
              '${history.estimated ? '约 ' : ''}${book.displayUnits(history.total)}',
            if (history.unpriced > 0) '${history.unpriced} 笔未折合',
          ],
          if (split) '${history.count} 期',
          '${history.rows.length} 笔',
        ].join('  ·  ');
        Future<void> openHistory() async {
          await browse('确认记录', history.rows);
        }

        final cost = book.convert(p.raw, p.unit, book.base);
        final different = p.unit != book.base && cost != null;
        final acct = book.card(p.account);
        final income = p.intent == Flow.income;
        final flow = income
            ? '收入'
            : p.transfer
            ? '转账'
            : '支出';
        final label = income
            ? '标记已收'
            : p.transfer
            ? '确认转账'
            : '标记已扣';
        final undoLabel = income
            ? '撤销已收'
            : p.transfer
            ? '撤销转账'
            : '撤销已扣';
        final isLoan = p.settlementId != null;
        final obligation = isLoan ? book.card(p.settlementId!) : null;
        final date = first == null ? due.day : first.day;
        final status = ended
            ? '已结束'
            : p.paused
            ? '已暂停'
            : '下次${income
                  ? '收款'
                  : p.transfer
                  ? '转账'
                  : '扣款'} ${_shortDay(date)}  ·  ${_when(date)}';
        bool canApply({bool skipping = false}) {
          if (first == null ||
              !ctx.mounted ||
              ModalRoute.of(ctx)?.isCurrent == false ||
              paying ||
              posted != null) {
            return false;
          }
          final current = book.plans[p.id];
          if (current != p ||
              book.nextDue(p)?.occurrenceKey != first.occurrenceKey) {
            return false;
          }
          return acceptTap(skipping: skipping);
        }

        Future<void> editPlan() async {
          if (obligation != null) {
            await _loanTerms(obligation, existing: p);
            if (ctx.mounted && book.plans[p.id] == null) {
              Navigator.pop(ctx);
              return;
            }
          } else if (p.transfer) {
            await edit(original: p, makePlan: true, source: p.account);
          } else {
            await _billForm(original: p);
          }
        }

        void undoCharge(Entry row, Entry charge, {bool quick = false}) {
          if (!mounted ||
              confirmation?.posted != row ||
              book.linked[charge.occurrenceKey] != row.id) {
            return;
          }
          // Never remove a transaction someone has edited in another sheet.
          if (!identical(book.records[row.id], row)) {
            notice('这笔记录已修改，请在流水中核对');
            return;
          }
          if (!quick &&
              (!ctx.mounted ||
                  ModalRoute.isCurrentOf(ctx) == false ||
                  !acceptTap())) {
            return;
          }
          change(() {
            book.withdraw(row);
            confirmation = null;
          });
          if (quick) cooldown?.cancel();
          tick();
          notice('${_shortDay(charge.day)}这一期撤销了');
        }

        Future<void> post() async {
          if (first == null || !canApply()) return;
          if (obligation != null) {
            paying = true;
            try {
              await _payLoan(
                obligation,
                due: first,
                onPosted: (row) {
                  // Keep this ticket on the exact occurrence the user paid.
                  // A separate partial prepayment has no occurrence to undo.
                  if (row.occurrence == first.occurrenceKey) {
                    confirmation = (ticket: due, charge: first, posted: row);
                  }
                },
              );
            } finally {
              paying = false;
            }
          } else {
            int? debit;
            if (first.settleCny) {
              final ledger = book;
              final day = first.day < 0 ? first.day : 0;
              final suggested = ledger.billDebitFen(first, day);
              paying = true;
              try {
                debit = await _billAmount(
                  'CNY',
                  suggested ?? 0,
                  label: suggested == null
                      ? '无当日汇率 · 填写实扣人民币'
                      : '实扣人民币 · 可按银行账单修改',
                  done: '确认入账',
                );
              } finally {
                paying = false;
              }
              if (debit == null ||
                  !ctx.mounted ||
                  !mounted ||
                  !identical(ledger, book)) {
                return;
              }
              if (!identical(book.plans[p.id], p) ||
                  book.nextDue(p)?.occurrenceKey != first.occurrenceKey) {
                notice('账单已变化，请重新核对');
                return;
              }
            }
            Entry? actual;
            try {
              change(() {
                actual = book.confirm(first, settledFen: debit);
                if (actual != null) {
                  confirmation = (ticket: due, charge: first, posted: actual!);
                }
              });
            } on FormatException catch (e) {
              notice(e.message);
              return;
            }
            if (actual == null) {
              notice('这一期已处理');
              return;
            }
            tick();
            final row = actual!;
            final value = book.postedValue(row);
            final amount = value == null
                ? cash(row.raw, row.unit)
                : book.displayUnits(value);
            notice(
              '${_shortDay(first.day)}这一期记下了 · ${hidden ? '••••' : amount}',
              undo: classic ? null : () => undoCharge(row, first, quick: true),
            );
          }
        }

        void pause() {
          change(() => book.replace(p, p.copy(paused: !p.paused)));
          tick();
          notice('${p.paused ? '已恢复' : '已暂停'} ${p.title}');
        }

        Future<void> cancel() async {
          if (!await archiveConfirm(
                '取消这项账单？',
                '已记入的流水将保留，之后不再提醒或自动入账。',
                '取消账单',
                caution: true,
              ) ||
              !ctx.mounted) {
            return;
          }
          change(() => book.remove(p));
          Navigator.pop(ctx);
          notice(
            '已取消 ${p.title}',
            undo: () {
              if (!book.plans.containsKey(p.id) &&
                  (obligation == null ||
                      book.paymentPlan(obligation) == null)) {
                change(() => book.add(p));
              }
            },
          );
        }

        void skip() {
          if (first == null || !canApply(skipping: true)) return;
          final key = first.occurrenceKey;
          mutate(() => book.pausedAuto.add(key));
          notice(
            preview ? '已跳过 ${_shortDay(first.day)} 账单' : '已跳过本期',
            undo: () {
              mutate(() => book.pausedAuto.remove(key));
              cooldown?.cancel();
            },
          );
        }

        String display = hidden ? '••••' : cash(p.raw, p.unit);
        if (different && !hidden) display += '   ≈ ${cash(cost, book.base)}';
        final cashValue =
            posted != null && posted.charge.occurrenceKey == due.occurrenceKey
            ? book.postedValue(posted.posted)
            : due.raw == p.raw && due.unit == p.unit
            ? cost
            : book.convert(due.raw, due.unit, book.base);
        final tint = _billSymbol(p.title).$1;
        return _BillPage(
          [
            _BillTicket(
              logo: _EntryIcon(book, due, size: 80, large: true),
              title: p.title,
              subtitle: '${_shortDay(due.day)}  ${week(dateAt(due.day))}',
              raw: cashValue ?? due.raw,
              code: cashValue == null ? due.unit : book.base,
              hidden: hidden,
              detail: different
                  ? cash(due.raw, due.unit)
                  : cashValue == null
                  ? '未折合'
                  : '',
            ),
            _BillStrip(status, [
              if (redirected)
                ('查看记录', Icons.receipt_long_rounded, openHistory)
              else if (posted != null)
                (
                  undoLabel,
                  Icons.undo_rounded,
                  () => undoCharge(posted.posted, posted.charge),
                )
              else if (!p.paused && !ended)
                (label, Icons.verified_outlined, post),
              if (!ended)
                (
                  p.paused ? '恢复' : '暂停',
                  p.paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                  pause,
                ),
              if (!p.paused) ('取消账单', Icons.cancel_outlined, cancel),
            ]),
            _BillBlock([
              _BillLine('类型', isLoan ? '分期$flow' : '周期$flow'),
              _BillLine('金额', display),
              if (p.settleCny)
                _BillLine(
                  posted == null ? '人民币结算' : '本期实扣',
                  posted != null
                      ? visibleCash(posted.posted.raw, 'CNY')
                      : first != null &&
                            first.day <= 0 &&
                            book.billDebitFen(first, first.day) == null
                      ? '待核对实扣金额'
                      : '按扣款日汇率',
                  tap: posted == null ? ratesPage : null,
                ),
              _BillLine('周期', _cycle(p.repeat, p.everyDays)),
              if (!p.transfer && p.repeat != Repeat.once && !p.paused)
                _BillLine(
                  '月均',
                  hidden
                      ? '••••'
                      : cost == null
                      ? '未折合'
                      // A prepaid month reduces the forecast, not the
                      // contractual monthly price shown on a bill.
                      : book.displayUnits(
                          p.repeatInterval > 0
                              ? book.costOf(
                                  [p],
                                  divisor: p.repeatInterval,
                                  target: book.base,
                                )
                              : book.costOf(
                                  _annualCharges(p),
                                  divisor: 12,
                                  target: book.base,
                                ),
                        ),
                ),
              _BillLine(
                income ? '收款方式' : '支付方式',
                book.nameOf(p.account),
                icon: acct == null ? null : _AccountEmblem(acct, 17),
              ),
              if (p.transfer) _BillLine('转入', book.nameOf(p.to)),
              if (!p.transfer)
                _BillLine(
                  '分类',
                  p.subtype.isNotEmpty
                      ? p.subtype
                      : book.category(p.categoryId)?.name ?? p.kind.label,
                ),
              if (!p.transfer && p.title.trim().isNotEmpty)
                titleMarkRow(p.title),
              _BillLine('开始于', _longDay(p.day)),
              if (p.limit > 0)
                _BillLine('期数', '${history.count} / ${p.limit} 期'),
              _BillLine(
                history.rows.any((row) => row.advanceId != null)
                    ? '已付款'
                    : '已记录的$flow',
                totals,
                tap: history.rows.isEmpty ? null : openHistory,
              ),
              _BillLine(
                '自动记账',
                p.auto ? (_billingEnabled ? '到期自动记一笔' : '全局已关闭') : '手动确认',
              ),
              _BillLine(
                '提醒',
                !p.remind
                    ? '不提醒'
                    : p.reminderLead == 0
                    ? '当天'
                    : '提前 ${p.reminderLead} 天',
              ),
              if (p.note.isNotEmpty) _BillLine('备注', p.note),
            ]),
            if (posted == null &&
                !p.paused &&
                !ended &&
                p.repeat != Repeat.once &&
                !isLoan)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: _Button('跳过本期', skip, small: true),
              ),
            if (p.paused)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: _Button('取消账单', cancel, small: true, danger: true),
              ),
          ],
          tint: tint,
          edit: editPlan,
        );
      }),
      routeName: 'plan-details',
    ).whenComplete(() => cooldown?.cancel());
  }
}

class _BillChoice extends StatelessWidget {
  const _BillChoice(
    this.title,
    this.tap, {
    this.active = false,
    this.logo,
    this.dark = false,
    this.big = false,
    this.accent,
    super.key,
  });
  final String title;
  final VoidCallback tap;
  final Color? accent;
  final bool active, dark, big;
  final Widget? logo;
  @override
  Widget build(BuildContext context) {
    final ink = active ? (dark ? context.surface : Colors.white) : context.text;
    return Semantics(
      button: true,
      selected: active,
      child: GestureDetector(
        onTap: tap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: Duration(
            milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 130,
          ),
          constraints: BoxConstraints(minHeight: big ? 56 : 40),
          padding: EdgeInsets.symmetric(
            horizontal: logo == null ? 14 : 9,
            vertical: 9,
          ),
          decoration: BoxDecoration(
            color: active
                ? (dark ? context.text : accent ?? const Color(0xff045adb))
                : mix(
                    context.surface,
                    context.text,
                    context.dark ? 0.075 : 0.058,
                  ),
            borderRadius: BorderRadius.circular(big ? 32 : 22),
            boxShadow: big && active
                ? const [
                    BoxShadow(
                      blurRadius: 18,
                      offset: Offset(0, 6),
                      color: Color(0x24004afa),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: big ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (logo != null) ...[logo!, const SizedBox(width: 6)],
              Flexible(
                child: fitText(
                  title,
                  type(
                    big ? 17 : 14.3,
                    color: ink,
                    weight: big ? strong : semibold,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BillOptions extends StatelessWidget {
  const _BillOptions(this.title, this.children, {this.narrow = false});
  final String title;
  final List<Widget> children;
  final bool narrow;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: narrow ? 12 : 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 3, bottom: 11),
          child: Text(
            title,
            style: type(13.5, color: context.secondary, weight: strong),
          ),
        ),
        Wrap(spacing: 8, runSpacing: 8, children: children),
      ],
    ),
  );
}

class _BillField extends StatelessWidget {
  const _BillField(
    this.hint,
    this.change, {
    this.value = '',
    this.limit = 48,
    this.hero = false,
    this.sub = false,
    this.revision = 0,
    super.key,
  });
  final int revision;
  final String hint, value;
  final ValueChanged<String> change;
  final int limit;
  final bool hero, sub;
  @override
  Widget build(BuildContext context) {
    final header = hero || sub;
    final style = type(
      hero ? 23 : 14.5,
      weight: hero ? strong : FontWeight.w500,
      color: header ? Colors.white : context.text,
    );
    return TextFormField(
      key: ValueKey(revision),
      initialValue: value,
      maxLength: limit,
      onChanged: change,
      style: style,
      textAlign: header ? TextAlign.center : TextAlign.start,
      textInputAction: TextInputAction.done,
      cursorColor: header ? Colors.white : context.link,
      decoration: InputDecoration(
        isDense: true,
        counterText: '',
        hintText: hint,
        hintStyle: style.copyWith(
          color: hero
              ? Colors.white54
              : sub
              ? Colors.white.withValues(alpha: .87)
              : context.secondary.withValues(alpha: .81),
        ),
        filled: !header,
        fillColor: mix(context.surface, context.text, .076),
        border: OutlineInputBorder(
          borderSide: BorderSide.none,
          borderRadius: BorderRadius.circular(15),
        ),
        contentPadding: header
            ? const EdgeInsets.symmetric(horizontal: 8, vertical: 7)
            : const EdgeInsets.all(16),
      ),
    );
  }
}

extension _BillEditing on _OverviewState {
  Future<int?> _billAmount(
    String code,
    int amount, {
    String label = '金额',
    String done = '完成',
    bool zero = false,
    bool signed = false,
    bool requireInput = false,
  }) async {
    final decimals = places(code);
    String value = amount == 0 || hidden
        ? ''
        : rawUnits(amount.abs(), decimals);
    bool negative = !hidden && amount < 0;
    bool writing = false;
    return receiptPanel<int>(
      (context) => StatefulBuilder(
        builder: (ctx, redraw) {
          final shown = value.isEmpty ? '0' : value;
          final masked = hidden && !writing && value.isNotEmpty;
          void strike(String key) {
            tick();
            redraw(() {
              if (!writing) value = '';
              if (masked) negative = false;
              writing = true;
              value = enterKey(value, key, decimals);
            });
          }

          return SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    key: const Key('money-close'),
                    button: true,
                    label: '关闭',
                    onTap: () {
                      if (ModalRoute.isCurrentOf(ctx) == true) {
                        Navigator.pop(ctx);
                      }
                    },
                    child: const SizedBox.square(
                      dimension: 48,
                      child: _ReceiptGrip(),
                    ),
                  ),
                  Text(label, style: type(14, color: ctx.secondary)),
                  SizedBox(
                    height: 98,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: GestureDetector(
                        key: const Key('amount-sign'),
                        behavior: HitTestBehavior.opaque,
                        onTap: signed && !masked
                            ? () {
                                tick();
                                redraw(() {
                                  negative = !negative;
                                });
                              }
                            : null,
                        child: Semantics(
                          label: signed && !masked ? '切换正负' : null,
                          child: AnimatedContainer(
                            key: const Key('amount-selection'),
                            duration: Duration(milliseconds: reduce ? 0 : 120),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: !writing && value.isNotEmpty
                                  ? (ctx.dark
                                        ? const Color(0xff32415c)
                                        : const Color(0xffd9e8ff))
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Text.rich(
                              TextSpan(
                                style: type(
                                  50,
                                  weight: strong,
                                  spacing: -1.1,
                                  color: ctx.text,
                                ),
                                children: [
                                  TextSpan(
                                    text: negative && !masked
                                        ? '−${symbolOf(code)}'
                                        : symbolOf(code),
                                    style: type(25, weight: semibold),
                                  ),
                                  TextSpan(text: masked ? '••••' : shown),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  for (final row in [
                    ['1', '2', '3'],
                    ['4', '5', '6'],
                    ['7', '8', '9'],
                    ['.', '0', '⌫'],
                  ])
                    Row(
                      children: [
                        for (final key in row)
                          Expanded(
                            child: Padding(
                              padding: EdgeInsets.only(
                                right: key == row.last ? 0 : 9,
                                bottom: 9,
                              ),
                              child: GestureDetector(
                                key: Key('amount-$key'),
                                behavior: HitTestBehavior.opaque,
                                onTap: () => strike(key),
                                onLongPress: key == '⌫'
                                    ? () => strike('clear')
                                    : null,
                                child: Container(
                                  height: 59,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(17),
                                    color: mix(ctx.surface, ctx.text, .071),
                                  ),
                                  child: key == '⌫'
                                      ? const Icon(
                                          Icons.backspace_outlined,
                                          size: 20,
                                          semanticLabel: '退格',
                                        )
                                      : fitText(
                                          key,
                                          type(
                                            25,
                                            weight: semibold,
                                            color: key == '.' && decimals == 0
                                                ? ctx.secondary
                                                : ctx.text,
                                          ),
                                        ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  const SizedBox(height: 5),
                  _BillChoice(
                    done,
                    () {
                      if (ModalRoute.of(ctx)?.isCurrent != true) return;
                      // A second finger may confirm before the keyboard has
                      // rendered the last digit. Always read the live buffer.
                      final latest = value.isEmpty ? '0' : value;
                      final parsed = parseUnits(
                        latest.endsWith('.')
                            ? latest.substring(0, latest.length - 1)
                            : latest,
                        decimals,
                      );
                      if (parsed == null || parsed == 0 && !zero) return;
                      if ((hidden || requireInput) && !writing) {
                        Navigator.pop(ctx);
                        return;
                      }
                      Navigator.pop(ctx, negative ? -parsed : parsed);
                    },
                    active: true,
                    dark: true,
                    big: true,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<int?> _billInterval(int initial, int anchor) {
    var value = initial.toString(), writing = false;
    return receiptPanel<int>(
      (context) => StatefulBuilder(
        builder: (ctx, redraw) {
          final days = int.tryParse(value) ?? 0;
          final following = anchor + days;
          void typeKey(String key) {
            tick();
            redraw(() {
              if (!writing) value = '';
              writing = true;
              if (key == '清空') {
                value = '';
              } else if (key == '⌫') {
                if (value.isNotEmpty) {
                  value = value.substring(0, value.length - 1);
                }
              } else if (value.length < 4 && (key != '0' || value.isNotEmpty)) {
                value += key;
              }
            });
          }

          return SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const _ReceiptGrip(),
                  Text(
                    '按天重复',
                    style: type(14, color: ctx.secondary, weight: semibold),
                  ),
                  const SizedBox(height: 13),
                  Row(
                    children: [
                      for (final delta in [-1, 0, 1])
                        if (delta == 0)
                          Expanded(
                            child: SizedBox(
                              height: 62,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text.rich(
                                  TextSpan(
                                    style: type(
                                      21,
                                      weight: semibold,
                                      color: ctx.text,
                                    ),
                                    children: [
                                      const TextSpan(text: '每 '),
                                      TextSpan(
                                        text: value.isEmpty ? '—' : value,
                                        style: type(
                                          49,
                                          weight: strong,
                                          spacing: -.8,
                                        ),
                                      ),
                                      const TextSpan(text: ' 天'),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          )
                        else
                          IconButton.filledTonal(
                            key: Key('interval-step-$delta'),
                            tooltip: delta == 1 ? '增加一天' : '减少一天',
                            onPressed:
                                (days + delta).clamp(1, 9999) != days + delta
                                ? null
                                : () {
                                    tick();
                                    redraw(() {
                                      value = '${days + delta}';
                                      writing = false;
                                    });
                                  },
                            style: IconButton.styleFrom(
                              backgroundColor: ctx.sheet,
                              foregroundColor: ctx.text,
                            ),
                            icon: Icon(
                              delta == 1
                                  ? Icons.add_rounded
                                  : Icons.remove_rounded,
                            ),
                          ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  Text(
                    days == 0
                        ? '请输入间隔天数'
                        : following > lastDay
                        ? '下期超出日期范围'
                        : '${shortDate(dateAt(anchor))}   →   ${shortDate(dateAt(following))}',
                    style: type(14, color: ctx.secondary),
                  ),
                  const SizedBox(height: 20),
                  for (final keys in const [
                    ['1', '2', '3'],
                    ['4', '5', '6'],
                    ['7', '8', '9'],
                    ['清空', '0', '⌫'],
                  ])
                    Row(
                      children: [
                        for (final key in keys)
                          Expanded(
                            child: Padding(
                              padding: EdgeInsets.only(
                                right: key == keys.last ? 0 : 9,
                                bottom: 9,
                              ),
                              child: Material(
                                color: mix(ctx.surface, ctx.text, .071),
                                borderRadius: BorderRadius.circular(17),
                                child: InkWell(
                                  key: Key('interval-$key'),
                                  borderRadius: BorderRadius.circular(17),
                                  onTap: () => typeKey(key),
                                  onLongPress: key == '⌫'
                                      ? () => typeKey('清空')
                                      : null,
                                  child: SizedBox(
                                    height: 58,
                                    child: Center(
                                      child: key == '⌫'
                                          ? const Icon(
                                              Icons.backspace_outlined,
                                              size: 21,
                                              semanticLabel: '退格',
                                            )
                                          : fitText(
                                              key,
                                              type(
                                                key == '清空' ? 15 : 24,
                                                color: ctx.text,
                                                weight: semibold,
                                              ),
                                            ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  const SizedBox(height: 5),
                  _BillChoice(
                    '完成',
                    () {
                      final current = int.tryParse(value) ?? 0;
                      if (ModalRoute.of(ctx)?.isCurrent == true &&
                          current > 0 &&
                          anchor + current <= lastDay) {
                        Navigator.pop(ctx, current);
                      }
                    },
                    active: days > 0 && following <= lastDay,
                    dark: true,
                    big: true,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<bool> _billForm({
    Entry? original,
    String service = '',
    String? catalogName,
    String group = '其他',
    String note = '',
    int amount = 0,
    String code = 'CNY',
    bool income = false,
    Repeat cycle = Repeat.monthly,
  }) async {
    final existing = original != null;
    String? selectedMark;
    String title = original?.title ?? service;
    final aliasBreak = title.indexOf(' · ');
    String alias = aliasBreak < 0 ? '' : title.substring(aliasBreak + 3);
    if (aliasBreak >= 0) title = title.substring(0, aliasBreak);
    final next = existing ? book.nextDue(original)?.day : null;
    int start = original?.day ?? 0;
    int date = next ?? start;
    String time = original?.time ?? '07:00';
    int lead = original == null
        ? (defaultPlanReminder ? defaultLead : -1)
        : original.remind
        ? original.reminderLead
        : -1;
    bool auto = original?.auto ?? true;
    int limit = original?.limit ?? 0;
    int everyDays = original?.everyDays ?? 0;
    bool more = false;
    String? error;
    if (existing) {
      income = original.intent == Flow.income;
      code = original.unit;
      amount = original.raw;
      group = original.subtype.isNotEmpty
          ? original.subtype
          : _serviceGroups
                    .where((g) => g.$2.any(title.startsWith))
                    .firstOrNull
                    ?.$1 ??
                '其他';
      note = original.note;
      cycle = original.repeat;
    }
    if (group == '生活') group = '其他';
    String categoryKey =
        original?.categoryId ??
        (income ? 'pay' : _billCategory(service, group));
    bool accepts(Account a) =>
        a.unit == code || !income && canBillInCny(code) && a.unit == 'CNY';
    List<Account> compatible() => book.usable.where(accepts).toList();
    String suggested() =>
        [
              account,
              book.options['recent'],
              sourceAccount,
              ...compatible().map((c) => c.id),
            ]
            .whereType<String>()
            .where(
              (id) =>
                  book.card(id)?.unit == code &&
                  compatible().any((c) => c.id == id),
            )
            .firstOrNull ??
        '';
    final source =
        catalogName ??
        (income ? null : _catalogService(title, amount, code, group));
    final memberships = source == null
        ? const <_ServiceOffer>[]
        : _membershipOptions(source);
    final offers = memberships.isNotEmpty
        ? memberships
        : _catalogOffers[source] ?? const <_ServiceOffer>[];
    final passLabels =
        _gamePrices[source]?.groups['月卡'] ?? const <(int, String)>[];
    String accountId = original?.account ?? suggested();
    bool picked = original != null;
    void syncPayment() {
      if (picked &&
          (accountId.isEmpty || compatible().any((a) => a.id == accountId))) {
        return;
      }
      picked = false;
      accountId = suggested();
    }

    int presetRevision = 0;
    Object snapshot() => (
      title,
      alias,
      amount,
      code,
      cycle,
      everyDays,
      date,
      time,
      auto,
      lead,
      limit,
      group,
      income,
      accountId,
      categoryKey,
      note,
    );
    final initial = snapshot();
    bool submitted = false;
    Future<bool> present() async {
      final result = await surface<bool>(
        (context) => StatefulBuilder(
          builder: (ctx, redraw) {
            final dueLabel = income ? '下次收款' : '下次扣款';
            final foreground = ctx.dark
                ? const Color(0xff2b2c33)
                : const Color(0xff515a77);
            final available = compatible();
            void update(VoidCallback fn) {
              if (ctx.mounted) {
                redraw(() {
                  error = null;
                  fn();
                });
              }
            }

            void currency(String unit) {
              if (code == unit) return;
              final text = rawUnits(amount, places(code));
              code = unit;
              amount = parseUnits(text, places(code)) ?? 0;
              syncPayment();
            }

            void offer(int i) {
              FocusScope.of(ctx).unfocus();
              final selected = offers[i];
              update(() {
                if (passLabels.isNotEmpty &&
                    passLabels.any((v) => v.$2 == note)) {
                  note = passLabels[i].$2;
                }
                title = selected.$1;
                amount = selected.$2;
                if (code != selected.$3) {
                  code = selected.$3;
                  syncPayment();
                }
                cycle = selected.$4;
                everyDays = 0;
                presetRevision++;
              });
            }

            void setType(bool incoming) {
              if (income == incoming) return;
              income = incoming;
              syncPayment();
              categoryKey = income ? 'pay' : _billCategory(service, group);
            }

            Future<void> editDate() async {
              final result = await chooseDay(date, time, title: dueLabel);
              if (result != null) {
                update(() {
                  date = result.$1;
                  time = result.$2;
                });
              }
            }

            void save() {
              if (submitted || ModalRoute.isCurrentOf(ctx) == false) return;
              FocusScope.of(ctx).unfocus();
              final name = title.trim();
              final interval = cycle == Repeat.daily ? everyDays : 0;
              final sameCycle =
                  original?.repeat == cycle && original?.everyDays == interval;
              final when = date == next && sameCycle ? start : date;
              final cat =
                  book.category(categoryKey) ??
                  book.categories
                      .where(
                        (c) =>
                            c.income == income && !c.hidden && c.parent.isEmpty,
                      )
                      .firstOrNull;
              String? problem;
              if (name.isEmpty) {
                problem = '请填写账单名称';
              } else if (amount <= 0) {
                problem = '请填写金额';
              } else if (cat == null || cat.income != income) {
                problem = '请选择分类';
              } else if (!existing && book.plans.length >= 2000) {
                problem = '账单过多，请先整理已结束的账单';
              }
              final value = book.convert(amount, code);
              final settleCny =
                  !income &&
                  canBillInCny(code) &&
                  book.card(accountId)?.unit == 'CNY';
              if (problem == null && value == null && !settleCny) {
                problem = '请先在汇率设置中添加 $code 报价';
              }
              if (problem == null &&
                  settleCny &&
                  value != null &&
                  value > maxUnits) {
                problem = '折合金额超出范围';
              }
              if (problem != null || cat == null) {
                redraw(() => error = problem);
                return;
              }
              final p = Entry(
                when,
                time,
                alias.trim().isEmpty ? name : '$name · ${alias.trim()}',
                value ?? 0,
                cat.icon,
                account: accountId,
                settleCny: settleCny,
                categoryId: cat.id,
                flow: Flow.planned,
                plannedFlow: income ? Flow.income : Flow.expense,
                unit: code,
                nativeAmount: amount,
                note: note.trim(),
                repeat: cycle,
                everyDays: interval,
                paused: original?.paused ?? false,
                auto: auto,
                excludeBudget: !income && original?.excludeBudget == true,
                remind: lead >= 0,
                reminderLead: math.max(0, lead),
                subtype: income ? '' : group,
                limit: cycle == Repeat.once ? 0 : limit,
              );
              final enable = book.options['postDue'] == null && _billingEnabled;
              try {
                change(() {
                  final prior = book.titleMarks[p.title];
                  if (selectedMark != null) book.setTitleMark(p.title, selectedMark!);
                  try {
                    if (existing) {
                      book.replace(original, p);
                    } else {
                      book.add(p);
                    }
                  } catch (_) {
                    if (selectedMark != null) book.setTitleMark(p.title, prior ?? '');
                    rethrow;
                  }
                  if (enable) {
                    book.options['postDue'] = true;
                    book.options['autoFrom'] = stamp(today);
                  }
                });
                submitted = true;
                tick();
                Navigator.pop(ctx, true);
                notice('${existing ? '已更新' : '已添加'} $name');
                if (auto) checkClock();
              } on FormatException catch (e) {
                redraw(() => error = e.message);
              }
            }

            final options = _receiptCategories(book, income);
            final weekdays = [
              if (date < 0 || date > 20) date,
              for (int i = 0; i <= math.min(20, lastDay); i++) i,
            ];
            final hold = [Repeat.daily, Repeat.every30Days];
            const types = [
              'AI 工具',
              '开发',
              '视频',
              '音乐',
              '游戏',
              '云与存储',
              '服务器与代理',
              '通讯',
              '社交',
              '效率',
              '学习',
              '其他',
            ];
            final badge = source ?? (existing ? original.title : service);
            final chosen = book.card(accountId);
            final syncRates =
                prefs['ratesAuto'] == true && online.enabled(Online.fiat);
            final fixedRate = book.rates[code]?.manual == true;
            final tint = _billSymbol(badge).$1;
            final color = badge.isEmpty ? foreground : tint;
            final accent = source == null
                ? const Color(0xff045adb)
                : color.computeLuminance() > .27
                ? mix(color, Colors.black, .30)
                : color;
            final converted = code == 'CNY' || amount <= 0
                ? null
                : book.convert(amount, code);
            String offerLabel(_ServiceOffer offer) {
              final suffix = offer.$4 == Repeat.yearly ? '/年' : '';
              return '${offer.$1} · ${cash(offer.$2, offer.$3)}$suffix';
            }

            return _BillPage(
              [
                Center(child: _BillIcon(badge, 76, framed: true)),
                const SizedBox(height: 14),
                _BillField(
                  '账单名称',
                  (v) => title = v,
                  value: title,
                  hero: true,
                  revision: presetRevision,
                  limit: 95,
                  key: const Key('bill-name'),
                ),
                const SizedBox(height: 3),
                _BillField(
                  '账号 / 备注名（可不填）',
                  (v) => alias = v,
                  value: alias,
                  sub: true,
                  limit: 40,
                ),
                const SizedBox(height: 8),
                Center(
                  child: GestureDetector(
                    key: const Key('bill-amount'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () async {
                      final result = await _billAmount(code, amount);
                      if (result != null) update(() => amount = result);
                    },
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 130),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 22,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(28),
                        color: Colors.black.withValues(alpha: .16),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: .28),
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x1d000000),
                            blurRadius: 20,
                            offset: Offset(0, 7),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Amount(
                            amount,
                            unit: code,
                            size: 44,
                            hidden: hidden && existing,
                            color: Colors.white,
                          ),
                          const SizedBox(height: 3),
                          fitText(
                            converted == null || existing && hidden
                                ? '点按修改金额'
                                : '≈ ${cash(converted, 'CNY')} · 点按修改',
                            type(13, color: Colors.white70),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                _BillBlock(
                  [
                    if (offers.isNotEmpty && !income)
                      _BillOptions('常见套餐', [
                        for (final (i, option) in offers.indexed)
                          _BillChoice(
                            offerLabel(option),
                            () => offer(i),
                            key: Key('bill-package-$i'),
                            accent: accent,
                            active: (title, amount, code, cycle) == option,
                          ),
                      ]),
                    if (source == null || existing)
                      _BillOptions('类型', [
                        _BillChoice(
                          '周期支出',
                          () => update(() => setType(false)),
                          active: !income,
                        ),
                        _BillChoice(
                          '周期收入',
                          () => update(() => setType(true)),
                          active: income,
                        ),
                      ]),
                    _BillOptions('币种', [
                      for (final unit in [
                        'CNY',
                        'USD',
                        if (!['CNY', 'USD'].contains(code)) code,
                      ])
                        _BillChoice(
                          '${symbolOf(unit).trim()} ${currencies[unit]}',
                          () => update(() => currency(unit)),
                          accent: accent,
                          active: unit == code,
                        ),
                      _BillChoice('更多币种', () async {
                        final value = await selectCurrency(current: code);
                        if (value != null) update(() => currency(value));
                      }),
                    ]),
                    _BillOptions('周期', [
                      for (final item in [
                        Repeat.monthly,
                        Repeat.quarterly,
                        Repeat.yearly,
                        Repeat.weekly,
                        Repeat.halfYearly,
                        if (cycle == Repeat.once) Repeat.once,
                      ])
                        _BillChoice(
                          _cycle(item),
                          () => update(() => cycle = item),
                          accent: accent,
                          active: cycle == item,
                        ),
                      _BillChoice(
                        hold.contains(cycle)
                            ? _cycle(cycle, everyDays)
                            : '按天重复',
                        () async {
                          FocusScope.of(ctx).unfocus();
                          final initial = cycle == Repeat.every30Days
                              ? 30
                              : everyDays > 0
                              ? everyDays
                              : cycle == Repeat.daily
                              ? 1
                              : 30;
                          final n = await _billInterval(initial, date);
                          if (n != null) {
                            update(() {
                              cycle = n == 30
                                  ? Repeat.every30Days
                                  : Repeat.daily;
                              everyDays = n == 1 || n == 30 ? 0 : n;
                            });
                          }
                        },
                        accent: accent,
                        active: hold.contains(cycle),
                        logo: Icon(
                          Icons.repeat_rounded,
                          size: 15,
                          color: hold.contains(cycle) ? Colors.white : ctx.text,
                        ),
                      ),
                    ]),
                    const SizedBox(height: 18),
                    GestureDetector(
                      onTap: editDate,
                      behavior: HitTestBehavior.opaque,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(3, 0, 3, 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                dueLabel,
                                style: type(
                                  13.5,
                                  weight: strong,
                                  color: ctx.secondary,
                                ),
                              ),
                            ),
                            Text(
                              '${_shortDay(date)} $time',
                              style: type(13, color: ctx.link),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: ctx.link,
                            ),
                          ],
                        ),
                      ),
                    ),
                    SizedBox(
                      height: 70,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: weekdays.length + 1,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (context, i) {
                          if (i == weekdays.length) {
                            return GestureDetector(
                              onTap: editDate,
                              child: Container(
                                width: 50,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(18),
                                  color: mix(ctx.surface, ctx.text, .07),
                                ),
                                child: Icon(
                                  Icons.calendar_month_outlined,
                                  color: ctx.link,
                                ),
                              ),
                            );
                          }
                          final d = weekdays[i];
                          final on = d == date;
                          return GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            key: Key('bill-date-$d'),
                            onTap: () => update(() => date = d),
                            onLongPress: editDate,
                            child: Container(
                              width: 50,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(18),
                                color: on
                                    ? accent
                                    : mix(ctx.surface, ctx.text, .07),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  fitText(
                                    d == 0 ? '今天' : week(dateAt(d)),
                                    type(
                                      11.5,
                                      color: on ? Colors.white : ctx.secondary,
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  fitText(
                                    dateAt(d).day.toString(),
                                    type(
                                      19,
                                      weight: FontWeight.w800,
                                      color: on ? Colors.white : ctx.text,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    _BillOptions(income ? '收款方式' : '支付方式', [
                      for (final c in available)
                        _BillChoice(
                          !income && canBillInCny(code)
                              ? '${c.name} · ${c.unit}'
                              : c.name,
                          () => update(() {
                            picked = true;
                            accountId = accountId == c.id ? '' : c.id;
                          }),
                          accent: accent,
                          active: c.id == accountId,
                          logo: _AccountEmblem(c, 23),
                        ),
                      if (chosen == null)
                        _BillChoice(
                          '未绑定',
                          () => update(() => accountId = ''),
                          active: true,
                        ),
                      if (!available.any((a) => a.unit == code))
                        _BillChoice('添加账户', () async {
                          final newAccount = await editAccount(
                            initialCurrency: code,
                          );
                          if (newAccount != null &&
                              accepts(newAccount) &&
                              !newAccount.type.receivableOrDebt) {
                            update(() {
                              picked = true;
                              accountId = newAccount.id;
                            });
                          }
                        }),
                    ]),
                    if (!income && canBillInCny(code) && chosen?.unit == 'CNY')
                      _BillLine(
                        '人民币结算',
                        fixedRate
                            ? '手动汇率'
                            : syncRates
                            ? '按扣款日汇率'
                            : '设置自动更新汇率',
                        tap: () async {
                          if (syncRates || fixedRate) {
                            await ratesPage();
                          } else {
                            await onlinePage();
                          }
                          update(() {});
                        },
                      ),
                    _BillLine(
                      '订阅图标',
                      selectedMark == null ? '选择图标' : '已选择 · 点击更换',
                      icon: selectedMark == null
                          ? titleMark(book, original?.title ?? title, 24)
                          : Image.memory(base64Decode(selectedMark!), width: 24, height: 24),
                      tap: () async {
                        final mark = await getMark(query: title.trim());
                        if (ctx.mounted && mark != null && mark.isNotEmpty) {
                          redraw(() => selectedMark = mark);
                        }
                      },
                    ),
                    _BillOptions('分类', [
                      if (income)
                        for (final cat in options)
                          _BillChoice(
                            _receiptLabel(cat),
                            () => update(() => categoryKey = cat.id),
                            active: categoryKey == cat.id,
                          )
                      else
                        for (final type in {...types, group})
                          _BillChoice(
                            type,
                            () => update(() {
                              group = type;
                              categoryKey = _billCategory(service, type);
                            }),
                            accent: accent,
                            active: type == group,
                          ),
                    ]),
                    _BillOptions('提醒', [
                      for (final n in {-1, 0, 1, 3, 7, lead})
                        _BillChoice(
                          n < 0
                              ? '不提醒'
                              : n == 0
                              ? '当天'
                              : '提前 $n 天',
                          () => update(() => lead = n),
                          accent: accent,
                          active: lead == n,
                        ),
                    ]),
                    _BillOptions('备注', [
                      _BillField(
                        '比如：学生优惠到 6 月',
                        (v) => note = v,
                        value: note,
                        revision: presetRevision,
                        limit: 500,
                      ),
                    ]),
                    const SizedBox(height: 7),
                    _BillLine(
                      '更多设置',
                      more ? '收起' : '时间、期数与自动记账',
                      tap: () => update(() => more = !more),
                    ),
                    if (more) ...[
                      _BillLine('记账时间', time, tap: editDate),
                      if (cycle != Repeat.once)
                        _BillLine(
                          '期数',
                          limit == 0 ? '不限' : '$limit 期',
                          tap: () async {
                            final n = await input(
                              '期数',
                              hint: '0 表示不限',
                              initial: limit.toString(),
                              max: 4,
                              numeric: true,
                              check: (v) =>
                                  (int.tryParse(v) ?? -1) >= 0 ? null : '请填写期数',
                            );
                            if (n != null) update(() => limit = int.parse(n));
                          },
                        ),
                      _BillLine(
                        '到期自动记一笔',
                        auto ? (_billingEnabled ? '开启' : '全局已关闭') : '关闭',
                        tap: () => update(() => auto = !auto),
                      ),
                      if (!income)
                        _BillLine(
                          '报告分类',
                          book.category(categoryKey)?.name ?? '选择分类',
                          tap: () async {
                            final key = await panel<String>(
                              '报告分类',
                              (ctx) => _CategoryTiles(
                                options,
                                categoryKey,
                                (c) => Navigator.pop(ctx, c.id),
                                prefix: 'bill-class',
                              ),
                            );
                            if (key != null) update(() => categoryKey = key);
                          },
                        ),
                    ],
                  ],
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 13),
                  rules: false,
                  radius: 30,
                ),
                const SizedBox(height: 19),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      error!,
                      style: type(14, color: ctx.accent),
                      textAlign: TextAlign.center,
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: _BillChoice(
                    '保存账单',
                    save,
                    active: true,
                    big: true,
                    accent: accent,
                    key: const Key('bill-save'),
                  ),
                ),
              ],
              title: existing ? '编辑周期账单' : income ? '新增周期收入' : '新增周期账单',
              tint: color,
              gutter: 12,
            );
          },
        ),
      );
      if (result != true && mounted && !existing && snapshot() != initial) {
        tell(
          '${title.trim().isEmpty ? '账单' : title.trim()} 还没存',
          symbol: Icons.receipt_long_outlined,
          label: '接着填',
          action: () {
            if (mounted && !submitted) unawaited(present());
          },
        );
      }
      return result == true;
    }

    return present();
  }

  String _billCategory(String service, String group) {
    if (['房租', '水电费', '保险'].contains(service)) return 'home';
    return switch (group) {
      '游戏' || '视频' || '音乐' => 'music',
      '通讯' => 'phone',
      '学习' => 'learning',
      _ => 'cloud',
    };
  }
}

extension _WalletForecast on _OverviewState {
  Widget _projectionCard(
    Account card, {
    int? until,
    bool large = false,
    Forecast? walletPreview,
    Forecast? projected,
    bool masked = false,
  }) {
    final end = until ?? dayOffset(DateTime(today.year, today.month + 2, 0));
    final f = projected ?? walletPreview ?? book.forecast(card, end);
    final gap = f.firstShortage;
    final first = gap == null
        ? null
        : f.steps.where((s) => s.entry.day == gap && s.balance < 0).firstOrNull;
    final tone = gap == null
        ? context.positive
        : context.dark
        ? const Color(0xffee9b63)
        : const Color(0xffb35221);
    final reason = first == null
        ? '当前余额不足'
        : '${_shortDay(first.entry.day)}扣 ${first.entry.title} 时不够';
    final when = until == null ? '到下个月底' : '到${_shortDay(end)}';
    String explanation() {
      if (f.steps.isEmpty) return '这段时间没有待扣账单';
      if (walletPreview != null) {
        if (gap != null) {
          return masked ? reason : '$reason，最多差 ${cash(f.gap, card.unit)}';
        }
        final prefix = '扣完 ${f.steps.length} 笔周期账单后';
        return masked
            ? '$prefix余额还够'
            : '$prefix还剩 ${cash(f.finalBalance, card.unit)}';
      }
      return gap != null
          ? '$reason，$when最多差${cash(f.gap, card.unit)}'
          : '$when，最低余额 ${cash(f.minimum, card.unit)}';
    }

    return GestureDetector(
      key: large ? null : const Key('forecast'),
      behavior: HitTestBehavior.opaque,
      onTap: large || masked ? null : () => forecastPage(card),
      child: _BillBlock(
        [
          Row(
            children: [
              Expanded(
                child: fitText(
                  '余额推演',
                  type(15.5, weight: strong),
                  alignment: Alignment.centerLeft,
                ),
              ),
              Text(
                '到 ${_shortDay(end)}',
                style: type(13, color: context.secondary),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (hidden)
            Text('••••', style: type(14, color: context.secondary))
          else ...[
            Text(
              explanation(),
              style: type(
                13.5,
                height: 1.44,
                color: f.steps.isEmpty ? context.secondary : tone,
              ),
            ),
            if (large && f.steps.any((s) => s.entry.intent != Flow.expense))
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text(
                  '已计入计划中的还款、转账和收入',
                  style: type(12.5, color: context.secondary),
                ),
              ),
            if (!masked && f.steps.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(3, 17, 5, 10),
                child: SizedBox(
                  height: large ? 123 : 76,
                  width: double.infinity,
                  child: CustomPaint(painter: _ForecastLine(f, tone, tone)),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: fitText(
                      '现在 ${cash(f.initial, card.unit)}',
                      type(12, color: context.secondary),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: fitText(
                      '${_shortDay(end)}  ${cash(f.finalBalance, card.unit)}',
                      type(12, color: context.secondary),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ],
        padding: const EdgeInsets.all(16),
        rules: false,
        fixedShadow: walletPreview != null,
      ),
    );
  }

  Future<void> _projection(Account original) async {
    int period = 1;
    await surface<void>(
      (context) => StatefulBuilder(
        builder: (ctx, redraw) {
          final card = book.card(original.id) ?? original;
          final end = [
            30,
            dayOffset(DateTime(today.year, today.month + 2, 0)),
            90,
            365,
          ][period];
          final f = book.forecast(card, end);
          void update() {
            if (ctx.mounted) redraw(() {});
          }

          return _BillPage([
            _Segments(
              ['30 天', '下月底', '90 天', '一年'],
              period,
              (i) => redraw(() => period = i),
              reduce: reduce,
            ),
            const SizedBox(height: 15),
            _projectionCard(card, until: end, large: true, projected: f),
            const SizedBox(height: 14),
            _BillBlock([
              _BillLine('当前余额', visibleCash(f.initial, card.unit)),
              _BillLine('期末余额', visibleCash(f.finalBalance, card.unit)),
              _BillLine('最低余额', visibleCash(f.minimum, card.unit)),
              if (f.firstShortage != null && !hidden)
                _BillLine('首次不足', _longDay(f.firstShortage!)),
              if (f.gap > 0 && !hidden)
                _BillLine('最大缺口', cash(f.gap, card.unit)),
            ]),
            if (f.gap > 0 && !hidden)
              Padding(
                padding: const EdgeInsets.only(top: 13),
                child: _Button(
                  '转入',
                  () async {
                    await edit(startFlow: Flow.transfer, destination: card.id);
                    update();
                  },
                  primary: true,
                  fill: true,
                ),
              ),
            if (f.steps.isNotEmpty) ...[
              _BillHeading('每笔之后的余额', '${f.steps.length} 笔'),
              _BillBlock([
                for (final step in f.steps.take(80))
                  GestureDetector(
                    onTap: () async {
                      await plannedDetail(step.entry);
                      update();
                    },
                    behavior: HitTestBehavior.opaque,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Row(
                        children: [
                          _EntryIcon(book, step.entry, size: 37),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  step.entry.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: type(14.5, weight: semibold),
                                ),
                                const SizedBox(height: 5),
                                fitText(
                                  '${_shortDay(step.entry.day)}  ${visibleCash(step.entry.movement(card.id), card.unit)}',
                                  type(12, color: ctx.secondary),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: fitText(
                                visibleCash(step.balance, card.unit),
                                type(
                                  14,
                                  weight: strong,
                                  color: step.balance < 0 && !hidden
                                      ? ctx.accent
                                      : ctx.text,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (f.steps.length > 80)
                  _BillLine(
                    '未来计划',
                    '全部',
                    tap: () async {
                      await browse(
                        '未来计划',
                        f.steps.map((e) => e.entry).toList(),
                      );
                      update();
                    },
                  ),
              ]),
            ],
          ], title: card.name);
        },
      ),
      routeName: 'projection',
    );
  }
}
