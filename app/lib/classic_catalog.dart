part of 'main.dart';

// The first eight colour indices and first 24 symbol indices belong to existing
// books. Both pickers use these stable ids even when their display order differs.
const _receiptPalette = [
  Color(0xffe37010),
  Color(0xffbc8409),
  Color(0xffd97248),
  Color(0xff986949),
  Color(0xffe44951),
  Color(0xffdf4781),
  Color(0xff8b5ef3),
  Color(0xff6c56cc),
  Color(0xff5167ee),
  Color(0xff337feb),
  Color(0xff0f99cc),
  Color(0xff098ea9),
  Color(0xff109c9f),
  Color(0xff219c66),
  Color(0xff14a34c),
  Color(0xff689818),
  Color(0xff64748c),
  Color(0xff909095),
];

const _dailyChoices = <String, List<(String, IconData)>>{
  'food': [
    ('早餐', LucideIcons.sandwich),
    ('午餐', LucideIcons.utensils),
    ('晚餐', LucideIcons.soup),
    ('夜宵', LucideIcons.moon),
    ('聚餐', LucideIcons.users_round),
    ('外卖', LucideIcons.pizza),
  ],
  'train': [
    ('地铁', LucideIcons.train_front),
    ('公交', LucideIcons.bus),
    ('打车', LucideIcons.car),
    ('火车', LucideIcons.tram_front),
    ('骑行', Icons.directions_bike_outlined),
  ],
};
void _addCommonChildren(LedgerBook book) {
  for (final pair in _dailyChoices.entries) {
    final parent = book.category(pair.key);
    if (parent == null ||
        parent.hidden ||
        parent.parent.isNotEmpty ||
        parent.income ||
        parent.name != parent.icon.label ||
        book.categories.any((c) => c.parent == parent.id) ||
        book.categories.length + pair.value.length > 1500) {
      continue;
    }
    for (final (i, choice) in pair.value.indexed) {
      final id = 'quick_${parent.id}_$i';
      if (book.category(id) != null) continue;
      book.categories.add(
        Category(
          id,
          choice.$1,
          parent.icon,
          parent: parent.id,
          color: parent.color < 0
              ? _hues.length + _receiptDefault(parent).$1
              : parent.color,
          symbol: _catIcons.indexOf(choice.$2) + 1,
        ),
      );
    }
  }
}

const _moreSymbols = <IconData>[
  Icons.sell_outlined,
  Icons.coffee_outlined,
  Icons.local_drink_outlined,
  Icons.local_pizza_outlined,
  Icons.lunch_dining_rounded,
  Icons.breakfast_dining_rounded,
  Icons.ramen_dining_outlined,
  Icons.icecream_outlined,
  Icons.cake_outlined,
  Icons.kebab_dining_outlined,
  Icons.wine_bar_outlined,
  Icons.cookie_outlined,
  Icons.directions_bus_outlined,
  Icons.directions_car_outlined,
  Icons.local_gas_station_outlined,
  Icons.train_outlined,
  Icons.flight_rounded,
  Icons.local_taxi_outlined,
  Icons.directions_bike_outlined,
  Icons.electric_moped_outlined,
  Icons.local_shipping_outlined,
  Icons.shopping_cart_outlined,
  Icons.storefront_outlined,
  Icons.bakery_dining_outlined,
  Icons.chair_outlined,
  Icons.lightbulb_outline_rounded,
  Icons.water_drop_outlined,
  Icons.bolt_outlined,
  Icons.ac_unit_rounded,
  Icons.apartment_rounded,
  Icons.bed_outlined,
  Icons.cleaning_services_outlined,
  Icons.construction_rounded,
  Icons.child_friendly_outlined,
  Icons.checkroom_outlined,
  Icons.diamond_outlined,
  Icons.watch_outlined,
  Icons.headphones_outlined,
  Icons.computer_rounded,
  Icons.tv_rounded,
  Icons.widgets_outlined,
  Icons.sports_basketball_rounded,
  Icons.hiking_rounded,
  Icons.local_library_outlined,
  Icons.palette_outlined,
  Icons.photo_camera_outlined,
  Icons.luggage_outlined,
  Icons.card_membership_rounded,
  Icons.favorite_border_rounded,
  Icons.celebration_outlined,
  Icons.account_balance_outlined,
  Icons.payments_outlined,
  Icons.emoji_events_outlined,
  Icons.trending_up_rounded,
  Icons.receipt_long_outlined,
  Icons.more_horiz_rounded,
  Icons.currency_exchange_rounded,
  Icons.bubble_chart_outlined,
  Icons.coffee_maker_outlined,
  Icons.delivery_dining_rounded,
  Icons.local_mall_outlined,
  Icons.monetization_on_outlined,
  Icons.forest_outlined,
  Icons.rocket_launch_outlined,
  Icons.umbrella_outlined,
  Icons.piano_outlined,
];

String _receiptLabel(Category category) =>
    switch ((category.id, category.name)) {
      ('coffee', '咖啡' || '咖啡饮品') => '饮品',
      ('interest', '利息') => '理财',
      ('cash', '其他收入') => '其他',
      _ => category.name,
    };

(int, IconData) _receiptDefault(Category c) => switch (c.id) {
  'food' => (0, LucideIcons.utensils),
  'coffee' => (3, Icons.coffee_outlined),
  'train' => (9, LucideIcons.bus),
  'market' => (5, LucideIcons.shopping_bag),
  'daily' => (13, Icons.shopping_basket_outlined),
  'home' => (12, Icons.home_outlined),
  'music' => (6, Icons.movie_creation_outlined),
  'cloud' => (2, Icons.widgets_outlined),
  'phone' => (8, Icons.phone_android_rounded),
  'doctor' => (4, Icons.medical_services_outlined),
  'learning' => (11, Icons.school_outlined),
  'trip' => (10, Icons.airplanemode_active_rounded),
  'fitness' => (15, Icons.fitness_center_rounded),
  'gift' || 'redpacket' => (4, Icons.card_giftcard_rounded),
  'game' => (7, Icons.sports_esports_rounded),
  'cash' when c.name == '红包' => (4, Icons.card_giftcard_rounded),
  'misc' || 'cash' || 'otherIncome' => (17, Icons.more_horiz_rounded),
  'pay' => (14, Icons.payments_outlined),
  'bonus' => (1, Icons.emoji_events_outlined),
  'freelance' => (10, Icons.work_outline_rounded),
  'interest' => (6, Icons.trending_up_rounded),
  'refund' => (16, Icons.receipt_long_outlined),
  _ => (16, _catIcons[_defaultIcon(c)]),
};
(Color, IconData) _receiptLook(Category c) {
  final (color, icon) = _receiptDefault(c);
  return (
    c.color < 0 ? _receiptPalette[color] : _catColor(c),
    c.symbol == 0 ? icon : _catIcons[(c.symbol - 1) % _catIcons.length],
  );
}

List<Category> _receiptCategories(
  LedgerBook book,
  bool income, {
  bool all = false,
}) {
  final visible = book.categories
      .where(
        (c) => c.income == income && c.parent.isEmpty && (all || !c.hidden),
      )
      .toList();
  if (book.options[income ? 'incomeOrder' : 'expenseOrder'] == true) {
    return visible;
  }
  const order = [
    'food',
    'coffee',
    'train',
    'market',
    'daily',
    'home',
    'music',
    'cloud',
    'phone',
    'doctor',
    'learning',
    'gift',
    'trip',
    'fitness',
    'misc',
    'game',
    'pay',
    'bonus',
    'freelance',
    'interest',
    'redpacket',
    'cash',
    'refund',
    'otherIncome',
  ];
  final byId = {for (final c in visible) c.id: c};
  return [for (final id in order) ?byId.remove(id), ...byId.values];
}

const _shopAlias = {
  '瑞幸咖啡': '瑞幸 ruixing luckin rxkf',
  '星巴克': 'starbucks xingbake xbk',
  '喜茶': 'heytea xicha',
  '美团': 'meituan mt',
  '饿了么': 'eleme elm',
  '麦当劳': 'mcdonalds mdl',
  '肯德基': 'kfc',
  '滴滴出行': 'didi dd',
  '淘宝': 'taobao tb',
  '京东': 'jingdong jd',
  '铁路12306': '高铁 火车',
};

(Color, IconData) _shopLook(String title, Category c) {
  final known = _everydayGlyphs[title];
  if (known != null) return known;
  final defaultLook = _receiptLook(c);
  return switch (title) {
    '瑞幸咖啡' => (const Color(0xff24459f), Icons.coffee_outlined),
    '星巴克' => (const Color(0xff008553), Icons.local_cafe_outlined),
    '喜茶' => (const Color(0xff252428), Icons.local_drink_outlined),
    '蜜雪冰城' => (const Color(0xffe63042), Icons.icecream_outlined),
    '美团' || '美团买菜' => (const Color(0xffeaae06), Icons.delivery_dining_rounded),
    '饿了么' => (const Color(0xff1296d9), Icons.delivery_dining_rounded),
    '海底捞' => (const Color(0xffe52836), Icons.ramen_dining_outlined),
    '塔斯汀' ||
    '麦当劳' ||
    '汉堡王' => (const Color(0xffd94d22), Icons.lunch_dining_rounded),
    '京东' ||
    '肯德基' ||
    '拼多多' ||
    '京东外卖' => (const Color(0xffe42449), defaultLook.$2),
    '盒马' => (const Color(0xff139ac4), Icons.shopping_basket_outlined),
    '淘宝' => (const Color(0xfff27117), Icons.shopping_bag_outlined),
    '滴滴出行' => (const Color(0xfff3761e), Icons.local_taxi_outlined),
    '地铁' => (const Color(0xff3282f1), Icons.directions_subway_outlined),
    '顺丰速运' ||
    '菜鸟' ||
    '京东快递' ||
    '中通快递' ||
    '邮政快递' => (const Color(0xff4a78ac), Icons.local_shipping_outlined),
    _ => defaultLook,
  };
}

class _ReceiptEmblem extends StatelessWidget {
  const _ReceiptEmblem(
    this.look, {
    this.size = 44,
    this.frame = true,
    this.selected = true,
    super.key,
  });
  final (Color, IconData) look;
  final double size;
  final bool frame, selected;
  @override
  Widget build(BuildContext context) {
    final (tone, glyph) = look;
    final plate = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: frame || selected
            ? Colors.white
            : mix(context.surface, context.text, .055),
        borderRadius: BorderRadius.circular(size * .29),
        border: !frame && selected
            ? Border.all(color: tone, width: 1.65)
            : null,
      ),
      child: Icon(
        glyph,
        size: size * .53,
        color: !frame && !selected && context.dark
            ? mix(tone, Colors.white, .32)
            : tone,
      ),
    );
    return _MarkShadow(size, radius: .29, child: plate);
  }
}

extension _ReceiptPanels on _OverviewState {
  Future<T?> receiptPanel<T>(WidgetBuilder content, {double clearance = 6}) =>
      showModalBottomSheet<T>(
        context: context,
        backgroundColor: Colors.transparent,
        isScrollControlled: true,
        constraints: const BoxConstraints(maxWidth: 660),
        barrierColor: Colors.black.withValues(alpha: .33),
        sheetAnimationStyle: reduce
            ? AnimationStyle.noAnimation
            : const AnimationStyle(
                duration: Duration(milliseconds: 320),
                reverseDuration: Duration(milliseconds: 232),
              ),
        builder: (ctx) => Padding(
          padding: EdgeInsets.only(
            top: MediaQuery.viewPaddingOf(context).top + clearance,
            bottom: MediaQuery.viewInsetsOf(ctx).bottom,
          ),
          child: Material(
            color: ctx.surface,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
            ),
            clipBehavior: Clip.antiAlias,
            child: SafeArea(top: false, child: watchPrivacy(content)),
          ),
        ),
      );
}

class _ReceiptGrip extends StatelessWidget {
  const _ReceiptGrip({this.dismissible = false});
  final bool dismissible;

  @override
  Widget build(BuildContext context) {
    final grip = SizedBox(
      width: 56,
      height: 44,
      child: Center(
        child: Container(
          margin: const EdgeInsets.only(top: 4),
          width: 32,
          height: 4,
          decoration: BoxDecoration(
            color: context.secondary,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
      ),
    );
    if (!dismissible) return Center(child: grip);
    Future<void> dismiss() async {
      final route = ModalRoute.of(context);
      if (route == null || !route.isCurrent) return;
      final overlay = Overlay.of(context);
      final box = context.findRenderObject() as RenderBox;
      final bounds = Rect.fromCenter(
        center: box.localToGlobal(
          box.size.center(Offset.zero),
          ancestor: overlay.context.findRenderObject(),
        ),
        width: grip.width!,
        height: grip.height!,
      );
      if (!await Navigator.maybePop(context) ||
          !overlay.mounted ||
          route.animation?.status != AnimationStatus.reverse) {
        return;
      }
      // The reversing sheet stops hit testing before it leaves the screen.
      // Keep only the original grip from passing a second tap to the page.
      final guard = OverlayEntry(
        builder: (_) => Positioned.fromRect(
          rect: bounds,
          child: const AbsorbPointer(child: SizedBox.expand()),
        ),
      );
      overlay.insert(guard);
      await route.completed;
      guard.remove();
      guard.dispose();
    }

    return Center(
      child: Semantics(
        key: const Key('receipt-close'),
        button: true,
        label: '关闭',
        onTap: dismiss,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: dismiss,
          child: grip,
        ),
      ),
    );
  }
}

InputDecoration _receiptFieldDecoration(
  BuildContext ctx,
  String hint, {
  IconData? icon,
  Widget? suffix,
}) => InputDecoration(
  hintText: hint,
  hintStyle: type(15, color: ctx.secondary.withValues(alpha: .72)),
  counterText: '',
  filled: true,
  fillColor: ctx.dark ? const Color(0xff2b2b30) : const Color(0xfff0f0f3),
  contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
  border: OutlineInputBorder(
    borderSide: BorderSide.none,
    borderRadius: BorderRadius.circular(icon == null ? 17 : 28),
  ),
  prefixIcon: icon == null ? null : Icon(icon, color: ctx.secondary, size: 20),
  suffixIcon: suffix,
);

class _ReceiptAction extends StatelessWidget {
  const _ReceiptAction(
    this.label,
    this.tap, {
    this.active = true,
    this.height = 56,
    super.key,
  });
  final String label;
  final VoidCallback tap;
  final bool active;
  final double height;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: tap,
      child: Container(
        height: height,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: active
              ? context.text
              : context.dark
              ? const Color(0xff2c2c31)
              : const Color(0xfff0f0f3),
          borderRadius: BorderRadius.circular(height * .5),
        ),
        child: fitText(
          label,
          type(
            height > 48 ? 17 : 14.5,
            weight: active ? strong : semibold,
            color: active ? context.surface : context.text,
          ),
        ),
      ),
    ),
  );
}

Set<String> _categoryNames(LedgerBook book, bool income) => {
  for (final c in book.categories)
    if (!c.hidden && c.income == income) ...[
      c.name.trim(),
      _receiptLabel(c).trim(),
    ],
};

extension _ClassicMerchants on _OverviewState {
  Future<String?> classicMerchant(String title, Category c) async {
    final labels = _categoryNames(book, c.income);
    final recent = <String>{};
    final ids = <String, String>{};
    for (final e in book.all) {
      if (!e.counts || e.income != c.income || e.title.trim().isEmpty) continue;
      if (labels.contains(e.title.trim())) continue;
      final category = book.category(e.categoryId);
      if (e.title == category?.name ||
          category != null && e.title == _receiptLabel(category)) {
        continue;
      }
      recent.add(e.title);
      ids.putIfAbsent(e.title, () => e.categoryId);
    }
    for (final item in book.merchants.entries) {
      if (!labels.contains(item.key.trim()) &&
          book.category(item.value)?.income == c.income) {
        recent.add(item.key);
        ids[item.key] = item.value;
      }
    }
    return receiptPanel<String>(
      (ctx) => _ShopSheet(c, book, title, recent.toList(), ids),
      clearance: 24,
    );
  }
}

class _ShopSheet extends StatefulWidget {
  const _ShopSheet(this.c, this.book, this.title, this.recent, this.ids);
  final Category c;
  final LedgerBook book;
  final String title;
  final List<String> recent;
  final Map<String, String> ids;
  @override
  State<_ShopSheet> createState() => _ShopSheetState();
}

class _ShopSheetState extends State<_ShopSheet> {
  late final field = TextEditingController(
    text: widget.title == widget.c.name ? '' : widget.title,
  );
  final list = ScrollController();
  @override
  void dispose() {
    field.dispose();
    list.dispose();
    super.dispose();
  }

  void finish(String value) => Navigator.pop(context, value.trim());
  void refresh() {
    if (list.hasClients) list.jumpTo(0);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final query = field.text.trim(), income = widget.c.income;
    final check = query.toLowerCase();
    bool matches(String value) =>
        value.toLowerCase().contains(check) ||
        (_shopAlias[value]?.contains(check) ?? false);
    final recent = widget.recent.where(matches);
    // The selected category gets its own suggestions immediately after
    // recent merchants. Keep every other group searchable, including when
    // a child of that category was selected.
    final category = widget.c.parent.isEmpty ? widget.c.id : widget.c.parent;
    final choices = _shopMenus(widget.book);
    final ids = {
      for (final g in choices.entries)
        for (final value in g.value) value: g.key,
    };
    final changed = {
      for (final c in _receiptCategories(widget.book, false))
        if (widget.book.shops.customized(c.id)) c.id: c,
    };
    final preferred = starterShopGroups.indexWhere((g) => g.$2 == category);
    final suggestions = [
      if (preferred >= 0) starterShopGroups[preferred],
      for (final (index, group) in starterShopGroups.indexed)
        if (index != preferred) group,
    ];
    final seen = {
      ..._categoryNames(widget.book, income),
      ...recent.take(query.isEmpty ? 10 : 50),
    };
    final groups = <(String, List<String>)>[
      if (recent.isNotEmpty)
        (
          query.isEmpty ? '记过的' : '匹配的记录',
          recent.take(query.isEmpty ? 10 : 50).toList(),
        ),
      if (!income)
        for (final c in [
          if (changed.containsKey(category)) changed[category]!,
          ...changed.values.where((v) => v.id != category),
        ])
          (
            _receiptLabel(c),
            [
              for (final name in choices[c.id] ?? const <String>[])
                if (matches(name) && seen.add(name)) name,
            ],
          ),
      if (!income)
        for (final group in suggestions)
          if (!changed.containsKey(group.$2))
            (
              group.$1,
              group.$3
                  .where(
                    (v) =>
                        (group.$1.contains(query) || matches(v)) && seen.add(v),
                  )
                  .toList(),
            ),
    ]..removeWhere((group) => group.$2.isEmpty);
    final size = math.min(
      44.0,
      (MediaQuery.sizeOf(context).width - 20) / _categoryColumns - 7,
    );
    return Column(
      children: [
        const _ReceiptGrip(dismissible: true),
        SizedBox(
          height: 33,
          child: Center(
            child: Text(
              income ? '收入名称' : '在哪花的',
              style: type(18, weight: strong, color: context.text),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 11, 16, 9),
          child: TextField(
            key: const Key('shop-search'),
            autocorrect: false,
            enableIMEPersonalizedLearning: false,
            hintLocales: context.writingLocales,
            controller: field,
            maxLength: 64,
            textInputAction: TextInputAction.done,
            onSubmitted: finish,
            onChanged: (_) => refresh(),
            style: type(15, color: context.text),
            decoration: _receiptFieldDecoration(
              context,
              income ? '来源、名称' : '商户或名称',
              icon: Icons.search_rounded,
              suffix: query.isEmpty
                  ? null
                  : IconButton(
                      onPressed: () {
                        field.clear();
                        refresh();
                      },
                      tooltip: '清除',
                      icon: Icon(
                        Icons.cancel_rounded,
                        color: context.secondary,
                        size: 19,
                      ),
                    ),
            ),
          ),
        ),
        if (query.isNotEmpty || widget.title.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 5),
            child: _ReceiptAction(
              query.isEmpty ? '使用分类名称' : '使用「$query」',
              () => finish(query),
              height: 43,
            ),
          ),
        Expanded(
          child: ListView.builder(
            controller: list,
            itemCount: groups.length,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 18),
            itemBuilder: (ctx, i) {
              final (title, items) = groups[i];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (i == 1 && recent.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 3, 10, 8),
                      child: LayoutBuilder(
                        builder: (ctx, box) => Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            for (int i = 0; i < box.maxWidth ~/ 11; i++)
                              Container(
                                width: 7,
                                height: 1.2,
                                color: ctx.secondary.withValues(alpha: .33),
                              ),
                          ],
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 12, 10, 14),
                    child: Text(
                      title,
                      style: type(13.5, color: ctx.secondary, weight: strong),
                    ),
                  ),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: EdgeInsets.zero,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: _categoryColumns,
                          mainAxisExtent: 82,
                        ),
                    itemCount: items.length,
                    itemBuilder: (ctx, index) {
                      final name = items[index];
                      final category =
                          widget.book.category(
                            widget.ids[name] ?? ids[name] ?? '',
                          ) ??
                          widget.c;
                      return Semantics(
                        button: true,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          key: ValueKey('shop-$title-$name'),
                          onTap: () => finish(name),
                          child: Column(
                            children: [
                              _shopMark(
                                ctx,
                                widget.book,
                                name,
                                category,
                                size,
                                framed: true,
                              ),
                              const SizedBox(height: 9),
                              SizedBox(
                                height: 16,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 3,
                                  ),
                                  child: fitText(
                                    name,
                                    type(11.5, color: ctx.secondary),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

extension _ClassicCategorySettings on _OverviewState {
  Future<void> classicManageCategories({bool income = false}) async {
    await surface<void>(
      (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final categories = _receiptCategories(book, income, all: true);
          final counts = <String, int>{};
          final parents = {for (final c in book.categories) c.id: c.parent};
          for (final e in book.records.values) {
            if (!e.counts || e.income != income) continue;
            final key = book.categoryKey(e), parent = parents[key] ?? '';
            counts.update(
              parent.isEmpty ? key : parent,
              (n) => n + 1,
              ifAbsent: () => 1,
            );
          }
          Future<void> edit(Category? c) async {
            await changeCategory(c, income: income);
            if (ctx.mounted) refresh(() {});
          }

          void reorder(int from, int to) {
            if (from == to) return;
            tick();
            mutate(() {
              categories.insert(to, categories.removeAt(from));
              int cursor = 0;
              for (int i = 0; i < book.categories.length; i++) {
                final c = book.categories[i];
                if (c.parent.isEmpty && c.income == income) {
                  book.categories[i] = categories[cursor++];
                }
              }
              book.options[income ? 'incomeOrder' : 'expenseOrder'] = true;
            });
            refresh(() {});
          }

          final scale = MediaQuery.textScalerOf(ctx).scale(14) / 14;
          return Material(
            color: ctx.sheet,
            child: SafeArea(
              child: Column(
                children: [
                  _GridHeading(
                    '分类',
                    'add-category',
                    () => edit(null),
                    hint: categories.length > 1,
                    filter: SizedBox(
                      width: 158,
                      child: _ReceiptToggle(['支出', '收入'], income ? 1 : 0, (i) {
                        tick();
                        refresh(() => income = i == 1);
                      }, reduce: reduce),
                    ),
                  ),
                  Expanded(
                    child: _ArrangeGrid<Category>(
                      key: ValueKey('catalog-$income'),
                      items: categories,
                      columns: _categoryColumns,
                      height: 64 + 32 * scale,
                      reorder: reorder,
                      cell: (ctx, i) {
                        final c = categories[i], n = counts[c.id] ?? 0;
                        return Material(
                          color: ctx.surface,
                          borderRadius: BorderRadius.circular(18),
                          child: InkWell(
                            key: ValueKey('category-${c.id}'),
                            onTap: () => edit(c),
                            borderRadius: BorderRadius.circular(18),
                            child: Opacity(
                              opacity: c.hidden ? .55 : 1,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 3,
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    _categoryArt(c, 43) ??
                                        _ReceiptEmblem(
                                          _receiptLook(c),
                                          size: 43,
                                          frame: false,
                                          selected: false,
                                        ),
                                    const SizedBox(height: 6),
                                    Flexible(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          _receiptLabel(c),
                                          style: type(
                                            14,
                                            weight: strong,
                                            color: ctx.text,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Flexible(
                                      child: _OrderCaption(
                                        c.hidden ? '已隐藏' : '$n 笔',
                                        11,
                                        sortable: categories.length > 1,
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
                  ),
                ],
              ),
            ),
          );
        },
      ),
      routeName: 'categories',
    );
  }

  Future<void> classicChangeCategory(
    Category? old, {
    required bool income,
    required String parent,
  }) async {
    final isIncome = old?.income ?? income, parentId = old?.parent ?? parent;
    final root = book.category(parentId);
    final palette = old ?? root;
    var name = old == null ? '' : _receiptLabel(old);
    var tone = palette == null ? _receiptPalette[0] : _receiptLook(palette).$1;
    var glyph = palette == null
        ? Icons.sell_outlined
        : _receiptLook(palette).$2;
    var visible = old?.hidden != true;
    String art = old?.emblem ?? '';
    String? error;
    final symbols = <IconData>{
      Icons.sell_outlined,
      LucideIcons.utensils,
      Icons.coffee_outlined,
      Icons.local_drink_outlined,
      ..._moreSymbols.skip(3).take(14),
      ..._catIcons,
    }.toList();
    final controller = PageController(
      initialPage: math.max(0, symbols.indexOf(glyph)) ~/ 18,
    );
    final ok = await receiptPanel<bool>(
      (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final children = old == null
              ? <Category>[]
              : book.categories.where((c) => c.parent == old.id).toList();
          void submit() {
            final title = name.trim();
            if (title.isEmpty ||
                book.categories.any(
                  (c) =>
                      c != old &&
                      c.parent == parentId &&
                      c.income == isIncome &&
                      (c.name == title || _receiptLabel(c) == title),
                )) {
              refresh(() => error = '请填写不重复的名称');
              return;
            }
            if (!visible &&
                parentId.isEmpty &&
                !book.categories.any(
                  (c) =>
                      c != old &&
                      c.parent.isEmpty &&
                      c.income == isIncome &&
                      !c.hidden,
                )) {
              refresh(() => error = '至少保留一个可用分类');
              return;
            }
            if (old == null && book.categories.length >= 1500) {
              refresh(() => error = '分类已达上限');
              return;
            }
            try {
              book.validateCategoryArt(art, replacing: old);
            } on FormatException catch (e) {
              refresh(() => error = e.message);
              return;
            }
            Navigator.pop(ctx, true);
          }

          Future<void> child(Category? sub) async {
            await changeCategory(sub, income: isIncome, parent: old!.id);
            if (ctx.mounted) refresh(() {});
          }

          Widget caption(String label) => Padding(
            padding: const EdgeInsets.fromLTRB(4, 20, 0, 9),
            child: Text(
              label,
              style: type(13, color: ctx.secondary, weight: strong),
            ),
          );
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _ReceiptGrip(dismissible: true),
                Center(
                  child: Text(
                    old != null
                        ? '编辑分类'
                        : parentId.isEmpty
                        ? '添加分类'
                        : '添加下级分类',
                    style: type(18, color: ctx.text, weight: strong),
                  ),
                ),
                const SizedBox(height: 19),
                Center(
                  child: draftMarkEditor(
                    ctx,
                    label: '更换分类图标',
                    size: 64,
                    image: art,
                    fallback: _ReceiptEmblem((tone, glyph), size: 64),
                    key: const Key('category-mark'),
                    query: () => name,
                    onChanged: (choice) => refresh(() => art = choice),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 20,
                  child: fitText(
                    name.isEmpty ? '新分类' : name,
                    type(15, color: ctx.text, weight: strong),
                  ),
                ),
                caption('名字'),
                TextFormField(
                  key: const Key('category-name'),
                  autocorrect: false,
                  enableIMEPersonalizedLearning: false,
                  hintLocales: ctx.writingLocales,
                  initialValue: name,
                  maxLength: 20,
                  style: type(16, color: ctx.text),
                  decoration: _receiptFieldDecoration(ctx, '分类名称'),
                  onChanged: (v) => refresh(() {
                    name = v;
                    error = null;
                  }),
                ),
                caption('颜色'),
                for (int row = 0; row < 2; row++)
                  Row(
                    children: [
                      for (int i = row * 9; i < row * 9 + 9; i++)
                        Expanded(
                          child: Semantics(
                            button: true,
                            selected: tone == _receiptPalette[i],
                            label: '颜色 ${i + 1}',
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () =>
                                  refresh(() => tone = _receiptPalette[i]),
                              child: Center(
                                child: Container(
                                  margin: const EdgeInsets.symmetric(
                                    vertical: 4,
                                  ),
                                  padding: const EdgeInsets.all(3.5),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: tone == _receiptPalette[i]
                                          ? ctx.text
                                          : Colors.transparent,
                                      width: 1.75,
                                    ),
                                  ),
                                  child: Container(
                                    width: 22,
                                    height: 22,
                                    decoration: BoxDecoration(
                                      color: _receiptPalette[i],
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      tone == _receiptPalette[i]
                                          ? Icons.check_rounded
                                          : null,
                                      size: 14,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                caption('图标'),
                SizedBox(
                  height: 162,
                  child: PageView.builder(
                    controller: controller,
                    itemCount: (symbols.length / 18).ceil(),
                    itemBuilder: (ctx, page) {
                      return GridView.builder(
                        padding: EdgeInsets.zero,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 6,
                              mainAxisExtent: 54,
                            ),
                        itemCount: math.min(18, symbols.length - page * 18),
                        itemBuilder: (ctx, j) {
                          final icon = symbols[page * 18 + j],
                              selected = art.isEmpty && icon == glyph;
                          return Padding(
                            padding: const EdgeInsets.all(4.5),
                            child: Semantics(
                              button: true,
                              selected: selected,
                              label: '图标 ${page * 18 + j + 1}',
                              child: GestureDetector(
                                onTap: () => refresh(() {
                                  glyph = icon;
                                  art = '';
                                }),
                                child: AnimatedContainer(
                                  duration: Duration(
                                    milliseconds: reduce ? 0 : 130,
                                  ),
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? tone
                                        : ctx.dark
                                        ? const Color(0xff2c2c30)
                                        : const Color(0xfff0f0f3),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Icon(
                                    icon,
                                    size: 22,
                                    color: selected
                                        ? Colors.white
                                        : ctx.secondary,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
                if (old != null && parentId.isEmpty) ...[
                  if (!old.income)
                    _Option(
                      '常用商家',
                      () async {
                        await merchantShortcuts(category: old.id);
                        if (ctx.mounted) refresh(() {});
                      },
                      icon: Icons.storefront_outlined,
                      value: '${_shopMenus(book)[old.id]?.length ?? 0} 个',
                    ),
                  caption('下级分类'),
                  if (children.isNotEmpty)
                    ReorderableListView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      buildDefaultDragHandles: false,
                      itemCount: children.length,
                      onReorderItem: (from, to) {
                        if (from == to) return;
                        final slots = children
                            .map(book.categories.indexOf)
                            .toList();
                        children.insert(to, children.removeAt(from));
                        tick();
                        mutate(() {
                          for (final (i, slot) in slots.indexed) {
                            book.categories[slot] = children[i];
                          }
                        });
                        refresh(() {});
                      },
                      itemBuilder: (_, i) {
                        final c = children[i];
                        return ReorderableDelayedDragStartListener(
                          key: ValueKey('order-child-${c.id}'),
                          index: i,
                          child: _Option(
                            c.name,
                            () => child(c),
                            leading: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (children.length > 1) ...[
                                  const _OrderGrip(),
                                  const SizedBox(width: 8),
                                ],
                                _categoryArt(c, 32) ??
                                    _ReceiptEmblem(
                                      _receiptLook(c),
                                      frame: false,
                                      size: 32,
                                    ),
                              ],
                            ),
                            value: c.hidden ? '已隐藏' : '',
                          ),
                        );
                      },
                    ),
                  _Option(
                    '添加下级分类',
                    () => child(null),
                    icon: Icons.add_rounded,
                    key: const Key('add-child'),
                  ),
                ],
                _Option(
                  '录入时显示',
                  () => refresh(() => visible = !visible),
                  flag: visible,
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(error!, style: type(13, color: ctx.accent)),
                  ),
                const SizedBox(height: 8),
                _ReceiptAction('保存', submit, key: const Key('save-category')),
              ],
            ),
          );
        },
      ),
    );
    controller.dispose();
    if (!mounted || ok != true) return;
    mutate(() {
      final c =
          old ??
          Category(
            book.newId('c'),
            name.trim(),
            root?.icon ?? (isIncome ? Kind.pay : Kind.market),
            parent: parentId,
            income: isIncome,
          );
      final index = _receiptPalette.indexOf(tone);
      c.emblem = art;
      final prev = old == null ? null : _receiptLook(c);
      if (old == null || _receiptLabel(c) != name.trim()) c.name = name.trim();
      if (tone != prev?.$1) {
        c.color = index < 0 ? root?.color ?? -1 : index + _hues.length;
      }
      if (glyph != prev?.$2) c.symbol = _catIcons.indexOf(glyph) + 1;
      c.hidden = !visible;
      if (old == null) book.categories.add(c);
    });
  }
}
