part of 'main.dart';

Widget _shopMark(
  BuildContext ctx,
  LedgerBook book,
  String name,
  Category category,
  double size, {
  bool framed = false,
}) {
  final fallback = _ReceiptEmblem(
    _shopLook(name, category),
    size: size,
    frame: framed,
  );
  return _artwork(ctx, book, name, size, fallback, category: category);
}

extension _ClassicTemplates on _OverviewState {
  bool _wideQuickTiles(BuildContext ctx) =>
      MediaQuery.sizeOf(ctx).width < 340 ||
      MediaQuery.textScalerOf(ctx).scale(14) > 18;

  double _quickTileHeight(BuildContext ctx) =>
      23 + MediaQuery.textScalerOf(ctx).scale(48).clamp(48.0, 88.0);

  String _quickShop(Entry e) {
    final saved = book.options['quick.shop.${e.id}'];
    if (saved is String) return saved;
    if (book.demo && e.title == '咖啡' && e.categoryId == 'coffee') return '瑞幸咖啡';
    return starterShopCategories.containsKey(e.title) ? e.title : '';
  }

  Widget _quickIcon(Entry e, double size, {bool frame = false}) {
    final category = book.category(book.categoryKey(e));
    if (category == null) return _EntryIcon(book, e, size: size);
    final shop = _quickShop(e);
    final fallback = _ReceiptEmblem(
      _shopLook(shop, category),
      size: size,
      frame: frame,

      selected: frame,
    );
    return _artwork(
      context,
      book,
      shop.isEmpty ? e.title : shop,
      size,
      fallback,
      category: category,
      alias: e.title,
    );
  }

  Future<void> classicTemplates() async {
    (int, QuickItem, String?)? removed;
    await surface<void>(
      (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final items = book.templates;
          void toggle(QuickItem t) {
            tick();
            mutate(() => t.active = !t.active);
            refresh(() {});
          }

          void deleteItem(int index, QuickItem expected) {
            if (index >= items.length || !identical(items[index], expected)) {
              return;
            }
            tick();
            mutate(() {
              final item = items.removeAt(index);
              final icon = book.options.remove('quick.shop.${item.entry.id}');
              removed = (index, item, icon is String ? icon : null);
            });
            refresh(() {});
          }

          void undo() {
            final value = removed;
            if (value == null) return;
            mutate(() {
              items.insert(math.min(value.$1, items.length), value.$2);
              if (value.$3 != null) {
                book.options['quick.shop.${value.$2.entry.id}'] = value.$3;
              }
            });
            refresh(() => removed = null);
          }

          void reorder(int from, int to) {
            if (from == to) return;
            tick();
            mutate(() => items.insert(to, items.removeAt(from)));
            refresh(() {});
          }

          Future<void> editItem(QuickItem? t) async {
            await classicTemplateForm(t);
            if (ctx.mounted) refresh(() {});
          }

          return Material(
            color: ctx.sheet,
            child: SafeArea(
              child: Column(
                children: [
                  _GridHeading(
                    '随手记',
                    'quick-add',
                    () => editItem(null),
                    hint: items.length > 1,
                  ),
                  if (items.isEmpty)
                    _ReceiptAction('添加随手记', () => editItem(null)),
                  Expanded(
                    child: _ArrangeGrid<QuickItem>(
                      items: items,
                      columns: _wideQuickTiles(ctx) ? 1 : 2,
                      height: 74 + MediaQuery.textScalerOf(ctx).scale(29),
                      reorder: reorder,
                      cell: (ctx, i) {
                        final t = items[i],
                            e = t.entry,
                            cat = book.category(book.categoryKey(e));
                        final subtitle =
                            '${cat == null ? e.category : _receiptLabel(cat)} · ${quickAccountLabel(t)}';
                        return Material(
                          key: ValueKey('quick-row-${e.id}'),
                          color: ctx.surface,
                          borderRadius: BorderRadius.circular(18),
                          child: InkWell(
                            key: Key('quick-edit-${e.id}'),
                            onTap: () => editItem(t),
                            borderRadius: BorderRadius.circular(18),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(10, 3, 6, 8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Align(
                                          alignment: Alignment.centerLeft,
                                          child: _quickIcon(e, 32),
                                        ),
                                      ),
                                      SizedBox(
                                        width: 48,
                                        child: ActionIcon(
                                          t.active
                                              ? Icons.visibility_outlined
                                              : Icons.visibility_off_outlined,
                                          t.active ? '停用' : '启用',
                                          () => toggle(t),
                                          key: Key('quick-enable-${e.id}'),
                                          fg: t.active
                                              ? ctx.secondary
                                              : ctx.link,
                                          size: 17,
                                        ),
                                      ),
                                      SizedBox(
                                        width: 48,
                                        child: ActionIcon(
                                          Icons.delete_outline_rounded,
                                          '删除',
                                          () => deleteItem(i, t),
                                          key: Key('quick-delete-${e.id}'),
                                          fg: ctx.secondary,
                                          size: 17,
                                        ),
                                      ),
                                    ],
                                  ),
                                  Expanded(
                                    child: Opacity(
                                      opacity: t.active ? 1 : .75,
                                      child: fitText(
                                        '${e.title}  ${e.income ? "+" : ""}${visibleCash(e.raw, e.unit)}',
                                        type(
                                          15,
                                          color: ctx.text,
                                          weight: strong,
                                        ),
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: _OrderCaption(
                                      t.active ? subtitle : '已停用 · $subtitle',
                                      12,
                                      sortable: items.length > 1,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  if (removed != null)
                    Container(
                      margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: ctx.text,
                        borderRadius: BorderRadius.circular(23),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: fitText(
                              '已删除 ${removed!.$2.entry.title}',
                              type(14, color: ctx.surface),
                              alignment: Alignment.centerLeft,
                            ),
                          ),
                          TextButton(
                            onPressed: undo,
                            key: const Key('quick-undo'),
                            child: Text(
                              '撤销',
                              style: type(
                                14,
                                color: ctx.surface,
                                weight: strong,
                              ),
                            ),
                          ),
                          ActionIcon(
                            Icons.close_rounded,
                            '关闭',
                            () => refresh(() => removed = null),
                            fg: ctx.surface,
                            size: 16,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
      routeName: 'templates',
    );
  }

  Future<void> classicTemplateForm(QuickItem? item) async {
    final original = item?.entry;
    bool income = original?.income ?? false, enabled = item?.active ?? true;
    String name = original?.title ?? '', note = original?.note ?? '';
    var askAccount = item?.askAccount ?? true;
    var account = original?.account ?? '';
    var unboundCurrency = original?.unit ?? book.base;
    String shop = original == null ? '' : _quickShop(original);
    int amount = original?.raw ?? 0;
    bool changed = false;
    String? error;
    Category recommended() {
      final options = _receiptCategories(book, income);
      return options
              .where((c) => c.id == (income ? 'pay' : 'coffee'))
              .firstOrNull ??
          options.firstOrNull ??
          book.categories.first;
    }

    Category category = original == null
        ? recommended()
        : book.category(book.categoryKey(original)) ?? recommended();
    String code() => book.card(account)?.unit ?? unboundCurrency;
    String label() => name.trim().isNotEmpty
        ? name.trim()
        : shop.isNotEmpty
        ? shop
        : _receiptLabel(category);
    await receiptPanel<void>(
      (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final accountList = book.activeAccounts.where(
            (a) => !a.type.receivableOrDebt,
          );
          final cards = [
            for (final a in accountList)
              if (a.name == '支付宝' || a.name.startsWith('微信')) a,
            for (final a in accountList)
              if (a.name != '支付宝' && !a.name.startsWith('微信')) a,
          ];
          final fg = ctx.text, secondary = ctx.secondary;
          final muted = ctx.dark
              ? const Color(0xff2d2d32)
              : const Color(0xfff0f0f3);
          final hide = hidden && !changed && amount != 0;
          final price = hide ? '••••' : cash(amount, code());
          void apply(VoidCallback fn) {
            if (ctx.mounted) {
              tick();
              refresh(() {
                error = null;
                fn();
              });
            }
          }

          void chooseAccount(String id, {bool ask = false}) => apply(() {
            final previous = code();
            askAccount = ask;
            if (id.isEmpty) unboundCurrency = previous;
            account = id;
            if (previous != code() && amount > 0) {
              amount = book.convert(amount, previous, code()) ?? 0;
              if (amount <= 0) error = '请确认新币种的金额';
            }
          });
          void chooseCategory(Category value) => apply(() {
            if (category.id == value.id && value.parent.isNotEmpty) {
              category = book.category(value.parent)!;
            } else {
              category = value;
            }
            shop = '';
          });
          Future<void> chooseAmount({bool calculate = false}) async {
            final result = calculate
                ? await amountPanel(
                    '金额',
                    initial: amount > 0 ? amount : null,
                    unit: code(),
                  )
                : await _billAmount(code(), amount);
            if (result != null) {
              apply(() {
                amount = result;
                changed = true;
              });
            }
          }

          Future<void> chooseStore() async {
            final selected = await merchantPicker(shop, category);
            if (selected != null) apply(() => shop = selected);
          }

          void save() {
            if (!ctx.mounted || ModalRoute.of(ctx)?.isCurrent != true) return;
            if (amount <= 0) {
              refresh(() => error = '请填写金额');
              return;
            }
            final unit = code();
            final value = book.convert(amount, unit);
            if (value == null) {
              refresh(() => error = '请先设置 $unit 报价');
              return;
            }
            if (book.card(account)?.archived == true) {
              refresh(() => error = '请重新选择账户');
              return;
            }
            final id = original?.id ?? book.newId('t');
            final next = Entry(
              0,
              clockTime(),
              label(),
              value,
              category.icon,
              id: id,
              flow: income ? Flow.income : Flow.expense,
              categoryId: category.id,
              subtype: category.name,
              unit: unit,
              nativeAmount: amount,
              account: account,
              note: note,
              excludeBudget: !income && (original?.excludeBudget ?? false),
            );
            try {
              book.validate(next);
              mutate(() {
                if (item == null) {
                  book.templates.add(
                    QuickItem(next, active: enabled, askAccount: askAccount),
                  );
                } else {
                  item.entry = next;
                  item.active = enabled;
                  item.askAccount = askAccount;
                }
                book.options['quick.shop.$id'] = shop;
              });
              Navigator.pop(ctx);
            } on FormatException catch (e) {
              refresh(() => error = e.message);
            }
          }

          Widget caption(String value) => Padding(
            padding: const EdgeInsets.fromLTRB(4, 16, 0, 9),
            child: Text(
              value,
              style: type(13, color: secondary, weight: strong),
            ),
          );
          _BillChoice chip(
            String title,
            bool selected,
            VoidCallback tap, {
            Widget? image,
            IconData? icon,
            Key? key,
          }) => _BillChoice(
            title,
            tap,
            key: key,
            active: selected,
            dark: true,
            logo:
                image ??
                (icon == null
                    ? null
                    : Icon(icon, color: selected ? ctx.surface : fg, size: 17)),
          );

          final id = category.parent.isEmpty ? category.id : category.parent;
          final stores = <String>{
            ...?_shopMenus(book)[id],
            if (shop.isNotEmpty) shop,
          }..removeAll(_categoryNames(book, income));
          final types = _receiptCategories(book, income);
          final categoryTiles = _CategoryTiles(
            types,
            id,
            chooseCategory,
            prefix: 'quick-cat',
          );
          final subs = book.categories
              .where((c) => !c.hidden && c.parent == id && c.income == income)
              .toList();
          final em = MediaQuery.textScalerOf(ctx).scale(14);
          final title = item == null ? '添加随手记' : '编辑随手记';

          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const _ReceiptGrip(dismissible: true),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 0, 12, 2),
                child: Row(
                  children: [
                    Expanded(
                      child: fitText(
                        ctx.uiLabel(title),
                        type(19, color: fg, weight: strong),
                        alignment: Alignment.centerLeft,
                      ),
                    ),
                    TextButton(
                      key: const Key('quick-save'),
                      onPressed: save,
                      style: TextButton.styleFrom(
                        foregroundColor: ctx.link,
                        minimumSize: const Size(64, 48),
                      ),
                      child: Text(
                        ctx.uiLabel('保存'),
                        style: type(16, color: ctx.link, weight: strong),
                      ),
                    ),
                  ],
                ),
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(error!, style: type(14, color: _calendarRed)),
                  ),
                ),
              Flexible(
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 19),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 14),
                      Center(
                        child: Container(
                          height: 54,
                          constraints: const BoxConstraints(
                            minWidth: 147,
                            maxWidth: 245,
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: ctx.surface,
                            borderRadius: BorderRadius.circular(17),
                            boxShadow: classicShadow,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _shopMark(ctx, book, shop, category, 33),
                              const SizedBox(width: 11),
                              Flexible(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SizedBox(
                                      height: 17,
                                      child: fitText(
                                        label(),
                                        type(13.5, weight: strong, color: fg),
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    SizedBox(
                                      height: 16,
                                      child: fitText(
                                        '$price  ·  ${askAccount ? ctx.uiLabel('每次选择') : book.nameOf(account)}',
                                        type(
                                          12.3,
                                          color: secondary,
                                          weight: semibold,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      caption('名字'),
                      TextFormField(
                        key: const Key('quick-name'),
                        autocorrect: false,
                        enableIMEPersonalizedLearning: false,
                        hintLocales: ctx.writingLocales,
                        initialValue: name,
                        onChanged: (s) => refresh(() => name = s),
                        maxLength: 64,
                        style: type(15, color: fg),
                        decoration: _receiptFieldDecoration(ctx, '名称（选填）'),
                      ),
                      caption('金额'),
                      GestureDetector(
                        key: const Key('quick-amount'),
                        onTap: chooseAmount,
                        onLongPress: () => chooseAmount(calculate: true),
                        child: Container(
                          height: 52,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: muted,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: fitText(
                                  amount == 0 ? '填写金额' : price,
                                  amount == 0
                                      ? type(
                                          15,
                                          color: secondary.withValues(
                                            alpha: .73,
                                          ),
                                        )
                                      : type(20, color: fg, weight: strong),
                                  alignment: Alignment.centerLeft,
                                ),
                              ),
                              const SizedBox(width: 9),
                              Icon(
                                Icons.edit_outlined,
                                size: 17,
                                color: secondary,
                              ),
                            ],
                          ),
                        ),
                      ),
                      caption('分类'),
                      Material(
                        color: ctx.surface,
                        borderRadius: BorderRadius.circular(20),
                        child: _ChoiceFold(
                          key: ValueKey('quick-cat-$income'),
                          id: 'quick-cat',
                          selectedIndex: types.indexWhere((c) => c.id == id),
                          itemCount: types.length,
                          minItemWidth: math.max(56, em * 3 + 12),
                          maxColumns: _categoryColumns,
                          spacing: 5,
                          reduce: reduce,
                          itemBuilder: (ctx, index) => SizedBox(
                            height: 47 + em,
                            child: categoryTiles.tile(ctx, types[index]),
                          ),
                        ),
                      ),
                      if (subs.isNotEmpty)
                        Padding(
                          key: ValueKey('quick-children-$id'),
                          padding: const EdgeInsets.only(top: 8),
                          child: _choicePills('quick-sub', [
                            for (final c in subs)
                              chip(
                                c.name,
                                category.id == c.id,
                                () => chooseCategory(c),
                                key: Key('quick-sub-${c.id}'),
                                icon: _receiptLook(c).$2,
                              ),
                          ], width: 89),
                        ),
                      if (!income) ...[
                        caption('商家'),
                        _choicePills('quick-shop', [
                          chip(
                            '不选',
                            shop.isEmpty,
                            () => apply(() => shop = ''),
                            key: const Key('quick-clear-shop'),
                          ),
                          for (final s in stores)
                            chip(
                              s,
                              s == shop,
                              () => apply(() => shop = s),
                              key: ValueKey('quick-shop-$s'),
                              image: Builder(
                                builder: (ctx) =>
                                    _shopMark(ctx, book, s, category, 25),
                              ),
                            ),
                          chip(
                            '更多',
                            false,
                            chooseStore,
                            icon: Icons.search_rounded,
                            key: const Key('quick-more-shop'),
                          ),
                        ], width: 117),
                      ],
                      caption(income ? '收款账户' : '支付方式'),
                      _choicePills('quick-account', [
                        chip(
                          ctx.uiLabel('每次选择'),
                          askAccount,
                          () => chooseAccount('', ask: true),
                          key: const Key('quick-each-time'),
                          icon: Icons.touch_app_outlined,
                        ),
                        for (final a in cards)
                          chip(
                            a.name,
                            a.id == account,
                            () => chooseAccount(a.id),
                            image: _ReceiptAccountIcon(a, size: 26),
                            key: Key('quick-account-${a.id}'),
                          ),
                        chip(
                          '新账户',
                          false,
                          () async {
                            final a = await editAccount(
                              initialCurrency: code(),
                            );
                            if (a != null) chooseAccount(a.id);
                          },
                          icon: Icons.add_rounded,
                          key: const Key('quick-new-account'),
                        ),
                        chip(
                          '不绑定账户',
                          account.isEmpty && !askAccount,
                          () => chooseAccount(''),
                          icon: Icons.remove_circle_outline,
                          key: const Key('quick-unbound'),
                        ),
                      ], width: 119),
                      const SizedBox(height: 10),
                      _Option(
                        '类型',
                        () => apply(() {
                          income = !income;
                          category = recommended();
                          shop = '';
                        }),
                        value: income ? '收入' : '支出',
                      ),
                      _Option('备注', () async {
                        final result = await input(
                          '备注',
                          initial: note,
                          max: 500,
                        );
                        if (result != null) apply(() => note = result);
                      }, value: note),
                      _Option(
                        '在概览显示',
                        () => apply(() => enabled = !enabled),
                        flag: enabled,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

extension _QuickPanel on _OverviewState {
  Future<void> _classicHandPanel() => receiptPanel<void>((ctx) {
    final items = book.templates.where((t) => t.active).toList();
    final bg = ctx.dark ? const Color(0xff242429) : ctx.sheet;
    return ColoredBox(
      color: bg,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const _ReceiptGrip(dismissible: true),
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Row(
                children: [
                  Expanded(
                    child: fitText(
                      studio && postingDay != 0
                          ? '随手记 · ${dayName(postingDay)}'
                          : postingDay == 0
                          ? '随手记'
                          : '随手记 · 今天',
                      type(18, weight: strong, color: ctx.text),
                      alignment: Alignment.centerLeft,
                    ),
                  ),
                  _PressToSpeak(
                    owner: this,
                    onText: (text) {
                      Navigator.pop(ctx);
                      quickVoice(transcript: text);
                    },
                    child: IconButton(
                      tooltip: '语音记账',
                      key: const Key('quick-voice'),
                      icon: Icon(
                        Icons.mic_none_rounded,
                        semanticLabel: '语音记账',
                        color: ctx.link,
                      ),
                      onPressed: () {
                        Navigator.pop(ctx);
                        quickVoice();
                      },
                    ),
                  ),
                  IconButton(
                    tooltip: context.uiLabel('图片识别'),
                    key: const Key('scan-receipt'),
                    icon: Icon(Icons.image_search_rounded, color: ctx.link),
                    onPressed: () {
                      Navigator.pop(ctx);
                      scanReceipt();
                    },
                  ),
                  TextButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      templatesPage();
                    },
                    key: const Key('quick-manage'),
                    child: Text(
                      '编辑',
                      style: type(15, color: ctx.link, weight: semibold),
                    ),
                  ),
                ],
              ),
            ),
            if (items.isEmpty)
              _ReceiptAction('添加随手记', () {
                Navigator.pop(ctx);
                templatesPage();
              })
            else ...[
              const SizedBox(height: 10),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.zero,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: _wideQuickTiles(ctx) ? 1 : 2,
                  mainAxisExtent: math.max(79, _quickTileHeight(ctx)),
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                ),
                itemCount: items.length,
                itemBuilder: (ctx, i) => quickTile(items[i], full: true),
              ),
            ],
            const SizedBox(height: 11),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                Navigator.pop(ctx);
                servicePicker(game: true);
              },
              child: Container(
                height: 62,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: ctx.dark ? const Color(0xff2c2c31) : ctx.surface,
                  borderRadius: BorderRadius.circular(19),
                ),
                child: Row(
                  children: [
                    Container(
                      height: 38,
                      width: 38,
                      decoration: BoxDecoration(
                        color: const Color(0x19ce58ca),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.sports_esports_outlined,
                        size: 23,
                        color: Color(0xffbe4fcc),
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: fitText(
                        ctx.uiLabel('游戏充值'),
                        type(16, color: ctx.text, weight: strong),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 19,
                      color: ctx.secondary,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  });
}
