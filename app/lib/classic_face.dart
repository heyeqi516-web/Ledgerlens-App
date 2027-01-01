part of 'main.dart';

/// Posted transactions take priority over forecasts. Within a section the
/// largest expense leads, followed by income and then account movements.
Entry? _featured(Entries items, [LedgerBook? book]) {
  if (items.length < 2) return items.firstOrNull;
  int rank(Entry e) =>
      (e.planned ? 0 : 3) +
      switch (e.intent) {
        Flow.expense => 3,
        Flow.income => 2,
        _ => 1,
      };

  bool larger(Entry a, Entry b) {
    if (!a.planned) {
      if (book == null || book.base == 'CNY') return a.fen.abs() > b.fen.abs();
      final left = book.postedValue(a);
      final right = book.postedValue(b);
      return left != null && (right == null || left.abs() > right.abs());
    }
    if (a.unit == b.unit) return a.raw.abs() > b.raw.abs();
    if (book == null) return a.fen.abs() > b.fen.abs();
    final left = book.convert(a.raw, a.unit, book.base);
    final right = book.convert(b.raw, b.unit, book.base);
    return left != null && (right == null || left.abs() > right.abs());
  }

  var chosen = items.first;
  var priority = rank(chosen);
  for (int i = 1; i < items.length; i++) {
    final e = items[i];
    final next = rank(e);
    if (next > priority || (next == priority && larger(e, chosen))) {
      chosen = e;
      priority = next;
    }
  }
  return chosen;
}

class _ClassicFace extends StatelessWidget {
  const _ClassicFace(
    this.book,
    this.day,
    this.items,
    this.hidden,
    this.inkOnly,
  );
  final LedgerBook book;
  final int day;
  final Entries items;
  final bool hidden, inkOnly;

  @override
  Widget build(BuildContext context) {
    final hero = _featured(items, book);
    final empty = hero == null;
    final pending = hero?.planned == true;
    final plus = hero?.intent == Flow.income;
    final date = dateAt(day);
    var title = context.uiLabel(day == 0 ? '今天还没记账' : '这天还没记账');
    var caption = context.english
        ? context.ticketDate(date)
        : '${shortDate(date)}  ${week(date)}';
    var subtitle = context.uiLabel('记一笔');
    var total = 0;
    var code = book.base;
    final shown = <Entry>[?hero];
    if (hero != null) {
      // Avoid materialising a full day's items again for just three icons.
      // Existing entries use the stored amounts. Only forecasts are repriced.
      int rows = 0, counted = 0, missing = 0, original = 0;
      final incoming = FenTotal(), posted = FenTotal();
      bool uniform = true, estimated = false, hasRefund = false;
      for (final e in items) {
        if (e.planned != pending) continue;
        rows++;
        if (shown.length < 3 && e != hero) shown.add(e);
        if (e.income && !e.planned) incoming.add(e, reporting: book);
        if ((hero.counts || pending) && e.intent != hero.intent) continue;
        counted++;
        hasRefund |= e.isRefund;
        if (e.unit == hero.unit) {
          original += e.isRefund ? e.raw : e.raw.abs();
        } else {
          uniform = false;
        }
        if (pending) {
          if (e.unit != book.base && book.rate(e.unit) == null) missing++;
        } else {
          if (book.missingPosted(e)) missing++;
          if (!hidden && book.estimatesPosted(e)) estimated = true;
          // Refunds reduce spending. Only non-spending movements are
          // displayed as magnitudes on the day's receipt.
          posted.add(e, subtract: !e.isRefund && e.fen < 0, reporting: book);
        }
      }

      final received = incoming.value;
      final single = rows == 1;
      final mixed = pending && rows != counted;
      title = single
          ? hero.title
          : '${hero.title} 等 $rows ${pending ? '项' : '笔'}';
      if (hasRefund) {
        caption += context.english
            ? (counted == 1 ? ' · Refund' : ' · Net')
            : (counted == 1 ? ' · 退款' : ' · 净支出');
      }
      if (pending) {
        caption += context.studio
            ? (mixed
                  ? ' · 待记账'
                  : plus
                  ? ' · 待收'
                  : ' · 待扣')
            : mixed
            ? ' · 待记账'
            : ' · ${hero.category}';
      }
      if (context.studio && !pending && hero.intent == Flow.transfer) {
        caption += ' · 转账';
      }

      // Combine native minor units before converting, so the total rounds
      // once. Never label a group of unquoted prices as a zero-cost day.
      final native = single || (pending && uniform);
      final unpriced = missing > 0 && missing == counted;
      if (unpriced) {
        code = hero.unit;
        total = original;
      } else if (!pending) {
        total = uniform && hero.unit == book.base ? original : posted.value;
      } else if (uniform) {
        total = book.convert(original, hero.unit, book.base) ?? original;
      } else {
        final priced = items.where(
          (e) =>
              e.planned && e.intent == hero.intent && book.rate(e.unit) != null,
        );
        total = book.costOf(priced, target: book.base);
      }
      if (missing > 0) {
        subtitle = unpriced && !uniform
            ? '$code 小计 · $missing 笔未折合'
            : native
            ? '未折合'
            : '$missing 笔未折合';
      } else if (estimated) {
        subtitle = '按现价估算';
      } else if (mixed) {
        subtitle = '${hero.category} $counted 笔';
      } else if (native && hero.unit != book.base) {
        subtitle = hidden ? '••••' : cash(original, hero.unit);
      } else if (!plus && received > 0) {
        subtitle = '收入 ${hidden ? '••••' : '+${book.displayUnits(received)}'}';
      } else if (!single) {
        subtitle = '$rows 笔';
      } else {
        subtitle = pending ? '' : hero.time;
      }
    }
    return RepaintBoundary(
      child: CustomPaint(
        painter: inkOnly
            ? null
            : _StockPainter(
                context.dark
                    ? const Color(0xff28272a)
                    : const Color(0xfffdfdfd),
                front: true,
              ),
        child: FittedBox(
          fit: BoxFit.contain,
          child: SizedBox(
            width: 148,
            height: 226,
            child: Stack(
              alignment: Alignment.topCenter,
              children: [
                Positioned(
                  top: 18,
                  height: 61,
                  left: 15,
                  right: 15,
                  child: Center(
                    child: empty
                        ? CustomPaint(
                            painter: _EmptyMark(context.secondary),
                            child: SizedBox.square(
                              dimension: 58,
                              child: Icon(
                                Icons.add_rounded,
                                size: 30,
                                color: context.secondary,
                              ),
                            ),
                          )
                        : Stack(
                            alignment: Alignment.center,
                            clipBehavior: Clip.none,
                            children: [
                              for (int i = shown.length - 1; i >= 0; i--)
                                Transform.translate(
                                  offset: Offset(
                                    shown.length == 1
                                        ? 0
                                        : 4.0 * (shown.length - 1) - i * 8.0,
                                    1 - i * 2.7,
                                  ),
                                  child: Transform.rotate(
                                    angle: -i * .19,
                                    child: _EntryIcon(
                                      book,
                                      shown[i],
                                      size: 59,
                                      large: true,
                                      stacked: true,
                                      behind: i > 0,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                  ),
                ),
                Positioned(
                  top: 86,
                  height: 22,
                  left: 8,
                  right: 8,
                  child: fitText(title, type(15.4, weight: FontWeight.w500)),
                ),
                Positioned(
                  top: 109,
                  height: 16,
                  left: 7,
                  right: 7,
                  child: fitText(caption, type(12, color: context.secondary)),
                ),
                Positioned(
                  top: 155,
                  height: 39,
                  left: 9,
                  right: 9,
                  child: Amount(
                    total,
                    key: ValueKey('ticket-value-$day'),
                    unit: code,
                    size: 27.5,
                    color: empty
                        ? context.secondary.withValues(alpha: .76)
                        : plus
                        ? context.positive
                        : null,
                    sign: plus ? '+' : '',
                    hidden: hidden,
                  ),
                ),
                Positioned(
                  top: 192,
                  height: 17,
                  left: 10,
                  right: 10,
                  child: fitText(
                    subtitle,
                    type(12.5, color: context.secondary),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyMark extends CustomPainter {
  _EmptyMark(this.tint);
  final Color tint;
  @override
  void paint(Canvas c, Size size) {
    final edge = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(16)),
      );
    final p = Paint()
      ..color = tint.withValues(alpha: .72)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final line = edge.computeMetrics().first;
    for (double i = 0; i < line.length; i += 9) {
      c.drawPath(line.extractPath(i, i + 4), p);
    }
  }

  @override
  bool shouldRepaint(_EmptyMark old) => old.tint != tint;
}

/// Service marks use simple, independently chosen pictograms. Custom
/// category icons take priority over the defaults.
// Non-branded journal items stay useful without network access.
const _everydayGlyphs = <String, (Color, IconData)>{
  '早餐': (Color(0xffcf7726), LucideIcons.sandwich),
  '午餐': (Color(0xffd48333), LucideIcons.utensils),
  '晚餐': (Color(0xffb65234), LucideIcons.soup),
  '牛肉面': (Color(0xffae582f), Icons.ramen_dining_rounded),
  '自助餐': (Color(0xffb86e40), Icons.local_dining_rounded),
  '烤肉': (Color(0xffbf5037), Icons.outdoor_grill_rounded),
  '矿泉水': (Color(0xff4695c0), Icons.water_drop_rounded),
  '电影票': (Color(0xff9360b9), Icons.local_movies_rounded),
  '演出门票': (Color(0xff895ebf), Icons.confirmation_number_rounded),
  '羽毛球馆': (Color(0xff368e7a), Icons.sports_tennis_rounded),
  '桌游': (Color(0xff6a5ba6), Icons.casino_rounded),
  '便利店': (Color(0xff2c917c), Icons.store_rounded),
  '书店': (Color(0xff82604b), Icons.menu_book_rounded),
  '大药房': (Color(0xff2b9586), Icons.local_pharmacy_rounded),
  '买菜': (Color(0xff628e43), Icons.eco_rounded),
  '共享单车': (Color(0xff00a27b), Icons.directions_bike_rounded),
  '加油站': (Color(0xffe8583e), LucideIcons.fuel),
  '停车场': (Color(0xff2869cf), Icons.local_parking_rounded),
  '出租车': (Color(0xffdb9209), Icons.local_taxi_rounded),
  '顺风车': (Color(0xff7955cc), Icons.people_alt_outlined),
  '铁路12306': (Color(0xff2272b4), LucideIcons.train_front),
  '高德打车': (Color(0xff166bd6), Icons.near_me_outlined),
  '高德地图': (Color(0xff00989c), Icons.map_outlined),
  '哈啰出行': (Color(0xff109ad9), Icons.electric_moped_outlined),
  'Uber': (Color(0xff212630), LucideIcons.car),
  '水费': (Color(0xff478ddd), Icons.water_drop_outlined),
  '电费': (Color(0xffeb9325), Icons.bolt_rounded),
  '燃气费': (Color(0xffeb6323), Icons.local_fire_department_outlined),
  '物业费': (Color(0xff6481a4), Icons.apartment_rounded),
  '宽带': (Color(0xff3662bf), Icons.wifi_rounded),
  '手机话费': (Color(0xff33847c), Icons.phone_android_rounded),
  '药店': (Color(0xff279272), Icons.medication_outlined),
  '体检': (Color(0xff188bb1), Icons.monitor_heart_outlined),
  '门诊': (Color(0xff507bc3), Icons.assignment_outlined),
  '牙科': (Color(0xff7068ca), Icons.health_and_safety_outlined),
  '公交': (Color(0xff328c98), LucideIcons.bus),
  '零食': (Color(0xffcd8250), Icons.cookie_rounded),
  '水电燃气': (Color(0xff3587b1), Icons.bolt_rounded),
  '房租': (Color(0xff967558), Icons.vpn_key_rounded),
  '理财收益': (Color(0xff338771), Icons.trending_up_rounded),
  '收到红包': (Color(0xffd44438), Icons.redeem_rounded),
  '设计稿费': (Color(0xff8682b0), Icons.design_services_rounded),
  '插画稿费': (Color(0xffab6997), Icons.brush_rounded),
  '退货退款': (Color(0xff4979ab), Icons.assignment_return_rounded),
  '年终奖': (Color(0xffcd8836), Icons.emoji_events_rounded),
};

(Color, IconData) _entryStyle(LedgerBook book, Entry entry) {
  final cat = book.category(book.categoryKey(entry));
  if (cat != null && (cat.symbol != 0 || cat.color >= 0)) {
    return (
      _catColor(cat),
      _catIcons[cat.symbol == 0
          ? _defaultIcon(cat)
          : (cat.symbol - 1) % _catIcons.length],
    );
  }
  final s = entry.title.toLowerCase();
  if (entry.settlementId != null) {
    final account = book.card(entry.settlementId!);
    if (account?.name == '车贷') {
      return (const Color(0xff406997), LucideIcons.car);
    }
    if (account?.type == AccountType.debt) {
      return (const Color(0xff7a689b), LucideIcons.user_round);
    }
    return (const Color(0xff3966a1), Icons.credit_card_rounded);
  }
  final local = _everydayGlyphs[entry.title];
  if (local != null) return local;
  if (entry.transfer) {
    return (const Color(0xff667898), Icons.swap_horiz_rounded);
  }
  if (s.contains('星巴克')) {
    return (const Color(0xff007b54), Icons.local_cafe_outlined);
  }
  if (s.contains('瑞幸')) return (const Color(0xff1626ae), Icons.coffee_rounded);
  if (s.contains('麦当劳')) {
    return (const Color(0xffd2231e), Icons.lunch_dining_rounded);
  }
  if (s.contains('claude')) return (const Color(0xffcd724d), Icons.sunny);
  if (s.contains('1password')) {
    return (const Color(0xff2371d4), Icons.key_rounded);
  }
  if (s.contains('gemini') || s.contains('google')) {
    return (const Color(0xff638aea), Icons.auto_awesome);
  }
  if (s.contains('telegram')) {
    return (const Color(0xff2eb6ee), Icons.send_rounded);
  }
  if (s.startsWith('x 订阅') || s.contains('twitter')) {
    return (const Color(0xff09090b), Icons.forum_outlined);
  }
  if (s.contains('饿了')) {
    return (const Color(0xff179eee), Icons.takeout_dining_outlined);
  }
  if (s.contains('1688') || s.contains('拼多多')) {
    return (const Color(0xffe93c30), Icons.shopping_cart_outlined);
  }
  if (s.contains('copilot')) {
    return (const Color(0xff161619), Icons.terminal_rounded);
  }
  if (s.contains('chatgpt')) {
    return (const Color(0xff202024), Icons.auto_awesome_rounded);
  }
  if (s.contains('youtube')) {
    return (const Color(0xffdf1933), Icons.ondemand_video_rounded);
  }
  if (s.contains('淘宝')) {
    return (const Color(0xffff700c), Icons.shopping_bag_outlined);
  }
  if (s.contains('地铁')) {
    return (const Color(0xff3887fa), LucideIcons.train_front);
  }
  if (s.contains('滴滴')) {
    return (const Color(0xffe78b31), Icons.local_taxi_outlined);
  }
  if (entry.planned && (s.startsWith('中国移动') || s.startsWith('中国电信'))) {
    return _billSymbol(entry.title);
  }
  if (s.contains('移动') || s.contains('电信')) {
    return (const Color(0xff2575dd), Icons.cell_tower_rounded);
  }
  if (s.contains('云')) return (const Color(0xff3489e1), Icons.cloud_outlined);
  if (s.contains('早餐')) {
    return (const Color(0xffe97413), LucideIcons.sandwich);
  }
  if (s.contains('美团')) {
    return (const Color(0xffeba100), Icons.delivery_dining_rounded);
  }
  if (s.contains('京东') || s.contains('海底捞')) {
    return (
      const Color(0xffdf2d40),
      s.contains('京东')
          ? Icons.shopping_basket_rounded
          : Icons.ramen_dining_rounded,
    );
  }
  return cat == null
      ? (entry.kind.tone, _catIcons[entry.kind.index])
      : (_catColor(cat), _catIcons[_defaultIcon(cat)]);
}

class _EntryIcon extends StatelessWidget {
  const _EntryIcon(
    this.book,
    this.entry, {
    this.size = 42,
    this.large = false,
    this.behind = false,
    this.stacked = false,
    this.medallion = false,
  });
  final Entry entry;
  final LedgerBook book;
  final double size;
  final bool large, behind, medallion, stacked;
  @override
  Widget build(BuildContext context) {
    if (!stacked) return _content(context, size);
    return _frame(_EmbeddedMark(child: _content(context, size * .85)));
  }

  Widget _content(BuildContext context, double size) {
    final settlement = entry.settlementId;
    if (settlement != null) {
      final target = book.card(settlement);
      if (target != null &&
          (target.type.receivableOrDebt ||
              target.emblem.isNotEmpty ||
              target.icon >= 16 ||
              matchBrand(target.name) != null)) {
        return _AccountEmblem(target, size);
      }
    }
    final result =
        medallion &&
            !context.classic &&
            settlement == null &&
            !_everydayGlyphs.containsKey(entry.title)
        ? Medallion(entry.kind, size: size)
        : _fallback(context);
    if (entry.transfer || entry.correction) return result;
    return _artwork(
      context,
      book,
      entry.title,
      size,
      result,
      category: book.category(book.categoryKey(entry)),
    );
  }

  Widget _fallback(BuildContext context) {
    final (tone, icon) = _entryStyle(book, entry);
    final glyph = Icon(icon, color: tone, size: size * .61);
    return stacked ? glyph : _frame(glyph);
  }

  Widget _frame(Widget child) {
    return _MarkShadow(
      size,
      radius: .25,
      behind: behind,
      child: Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(size * .075),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(size * .25),
        ),
        child: child,
      ),
    );
  }
}
