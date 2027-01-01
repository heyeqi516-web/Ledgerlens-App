part of 'main.dart';

const _catIcons = <IconData>[
  Icons.restaurant_rounded,
  Icons.local_cafe_rounded,
  Icons.directions_subway_rounded,
  Icons.shopping_bag_outlined,
  Icons.home_outlined,
  Icons.music_note_rounded,
  Icons.cloud_outlined,
  Icons.savings_outlined,
  Icons.medical_services_outlined,
  Icons.school_outlined,
  Icons.airplanemode_active_rounded,
  Icons.card_giftcard_rounded,
  Icons.sports_esports_rounded,
  Icons.phone_android_rounded,
  Icons.sports_tennis_rounded,
  Icons.local_florist_outlined,
  Icons.fitness_center_rounded,
  Icons.movie_creation_outlined,
  Icons.interests_outlined,
  Icons.shopping_basket_outlined,
  Icons.inventory_2_outlined,
  Icons.pets_outlined,
  Icons.work_outline_rounded,
  Icons.paid_outlined,
  ..._moreSymbols,
  LucideIcons.sandwich,
  LucideIcons.utensils,
  LucideIcons.soup,
  LucideIcons.moon,
  LucideIcons.users_round,
  LucideIcons.pizza,
  LucideIcons.train_front,
  LucideIcons.bus,
  LucideIcons.car,
  LucideIcons.tram_front,
  LucideIcons.shopping_bag,
];
int _defaultIcon(Category c) => switch (c.id) {
  'doctor' => 8,
  'learning' => 9,
  'trip' => 10,
  'gift' => 11,
  'game' => 12,
  'phone' => 13,
  'fitness' => 16,
  'daily' => 19,
  'misc' => 18,
  'bonus' => 23,
  'freelance' => 22,
  'refund' => 20,
  'cash' => 7,
  'interest' => 15,
  _ => c.icon.index,
};
Color _catColor(Category c) => c.color < 0
    ? c.icon.tone
    : c.color < _hues.length
    ? _hues[c.color]
    : _receiptPalette[(c.color - _hues.length) % _receiptPalette.length];

class _Badge extends StatelessWidget {
  const _Badge(this.c, {required this.size, this.solid = false, super.key});
  final Category c;
  final double size;
  final bool solid;
  @override
  Widget build(BuildContext context) {
    final tone = _catColor(c);
    return AnimatedContainer(
      width: size,
      height: size,
      duration: const Duration(milliseconds: 170),
      decoration: BoxDecoration(
        color: solid ? tone : context.surface,
        borderRadius: BorderRadius.circular(size * .33),
        border: Border.all(
          width: .75,
          color: solid
              ? Colors.white.withValues(alpha: .25)
              : context.text.withValues(alpha: .026),
        ),
        boxShadow: [
          if (solid)
            BoxShadow(
              color: tone.withValues(alpha: .2),
              offset: const Offset(0, 4),
              blurRadius: 10,
            ),
        ],
      ),
      child: Icon(
        _catIcons[c.symbol == 0
            ? _defaultIcon(c)
            : (c.symbol - 1) % _catIcons.length],
        color: solid
            ? Colors.white
            : context.dark
            ? mix(tone, Colors.white, .26)
            : tone,
        size: size * .545,
      ),
    );
  }
}

extension _Catalog on _OverviewState {
  Future<String?> merchantPicker(String title, Category c) async {
    if (classic) return classicMerchant(title, c);
    final names = {
      for (final e in book.all)
        if (e.counts && e.income == c.income) e.title,
      ...book.merchants.keys,
    };
    String query = title;
    return panel<String>(
      '商户与名称',
      (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          final match = names
              .where(
                (v) => v.toLowerCase().contains(query.trim().toLowerCase()),
              )
              .take(15);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Input(
                '输入名称或搜索商户',
                (s) => update(() => query = s),
                initial: title,
                focus: true,
                max: 64,
                icon: Icons.search_rounded,
              ),
              const SizedBox(height: 12),
              _Button(
                query.trim().isEmpty ? '使用分类名称' : '使用「${query.trim()}」',
                () => Navigator.pop(ctx, query.trim()),
                primary: true,
                fill: true,
              ),
              const SizedBox(height: 18),
              if (match.isNotEmpty)
                _Section([
                  for (final m in match)
                    _Option(
                      m,
                      () => Navigator.pop(ctx, m),
                      value: book.category(book.merchants[m] ?? '')?.name ?? '',
                      icon: Icons.storefront_outlined,
                    ),
                ], title: '最近使用'),
            ],
          );
        },
      ),
    );
  }

  Future<void> changeCategory(
    Category? old, {
    bool income = false,
    String parent = '',
  }) async {
    if (classic) {
      return classicChangeCategory(old, income: income, parent: parent);
    }
    String name = old?.name ?? '';
    final kind =
        old?.icon ??
        book.category(parent)?.icon ??
        (income ? Kind.pay : Kind.market);
    int color = old?.color ?? 0;
    int icon = old == null
        ? 18
        : old.symbol == 0
        ? _defaultIcon(old)
        : old.symbol - 1;
    bool show = old?.hidden != true;
    String? error;
    final result = await panel<bool>(
      old == null ? '新分类' : '编辑分类',
      (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final tone = color == -1 ? kind.tone : _hues[color % _hues.length];
          return Column(
            children: [
              _Input('分类名称', (v) => name = v, initial: name, max: 20),
              const SizedBox(height: 15),
              Row(
                children: [
                  for (int i = 0; i < _hues.length; i++)
                    Expanded(
                      child: GestureDetector(
                        onTap: () => refresh(() => color = i),
                        behavior: HitTestBehavior.opaque,
                        child: Center(
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: _hues[i],
                              shape: BoxShape.circle,
                            ),
                            child: color == i
                                ? const Icon(
                                    Icons.check_rounded,
                                    size: 17,
                                    color: Colors.white,
                                  )
                                : null,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              for (int r = 0; r < 4; r++)
                Row(
                  children: [
                    for (int i = r * 6; i < r * 6 + 6; i++)
                      Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => refresh(() => icon = i),
                          child: Container(
                            height: 45,
                            margin: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              color: i == icon ? tone : ctx.surface,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(
                              _catIcons[i],
                              color: i == icon ? Colors.white : ctx.secondary,
                              size: 22,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              const SizedBox(height: 10),
              _Option('录入时显示', () => refresh(() => show = !show), flag: show),
              if (error != null)
                Text(error!, style: type(13, color: ctx.accent)),
              _Button(
                '保存',
                () {
                  name = name.trim();
                  if (name.isEmpty ||
                      book.categories.any(
                        (c) =>
                            c != old &&
                            c.income == (old?.income ?? income) &&
                            c.parent == (old?.parent ?? parent) &&
                            c.name == name,
                      )) {
                    refresh(() => error = '请填写不重复的名称');
                    return;
                  }
                  if (!show &&
                      old != null &&
                      old.parent.isEmpty &&
                      !book.categories.any(
                        (c) =>
                            c != old &&
                            c.parent.isEmpty &&
                            c.income == old.income &&
                            !c.hidden,
                      )) {
                    refresh(() => error = '至少保留一个可用分类');
                    return;
                  }
                  Navigator.pop(ctx, true);
                },
                primary: true,
                fill: true,
              ),
            ],
          );
        },
      ),
    );
    if (!mounted || result != true) return;
    mutate(() {
      final c =
          old ??
          Category(book.newId('c'), name, kind, parent: parent, income: income);
      c.name = name;
      c.symbol = icon + 1;
      c.color = color;
      c.hidden = !show;
      if (old == null) book.categories.add(c);
    });
  }

  Future<void> manageCategories() async {
    if (classic) return classicManageCategories();
    bool income = false;
    await panel(
      '分类管理',
      (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          Future<void> edit(Category? c, {String parent = ''}) async {
            await changeCategory(c, income: income, parent: parent);
            if (ctx.mounted) refresh(() {});
          }

          final list = book.categories
              .where((c) => c.income == income && c.parent.isEmpty)
              .toList();
          Widget row(Category c) => _Option(
            c.name,
            () => edit(c),
            value: c.hidden ? '已隐藏' : '',
            leading: _Badge(c, size: 33),
          );
          return Column(
            children: [
              _Segments(
                ['支出', '收入'],
                income ? 1 : 0,
                (i) => refresh(() => income = i == 1),
              ),
              const SizedBox(height: 12),
              _Button(
                '添加分类',
                () => edit(null),
                fill: true,
                icon: Icons.add_rounded,
              ),
              const SizedBox(height: 14),
              for (final c in list)
                _Section([
                  row(c),
                  for (final sub in book.categories.where(
                    (e) => e.parent == c.id,
                  ))
                    Padding(
                      padding: const EdgeInsets.only(left: 18),
                      child: row(sub),
                    ),
                  Row(
                    children: [
                      TextButton(
                        onPressed: () => edit(null, parent: c.id),
                        child: const Text('添加子类'),
                      ),
                      const Spacer(),
                      for (final shift in [-1, 1])
                        ActionIcon(
                          shift < 0
                              ? Icons.arrow_upward_rounded
                              : Icons.arrow_downward_rounded,
                          shift < 0 ? '上移' : '下移',
                          () {
                            final i = list.indexOf(c) + shift;
                            if (i < 0 || i >= list.length) return;
                            mutate(() {
                              final a = book.categories.indexOf(c),
                                  b = book.categories.indexOf(list[i]);
                              book.categories[a] = list[i];
                              book.categories[b] = c;
                            });
                            refresh(() {});
                          },
                          size: 18,
                        ),
                    ],
                  ),
                ]),
            ],
          );
        },
      ),
    );
  }

  Future<void> templatesPage() async {
    if (classic) return classicTemplates();
    await panel(
      '随手记',
      (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          Future<void> customize(QuickItem? item) async {
            await edit(template: item?.entry, makeTemplate: true, date: 0);
            if (ctx.mounted) update(() {});
          }

          return Column(
            children: [
              _Button(
                '添加模板',
                () => customize(null),
                fill: true,
                icon: Icons.add_rounded,
                primary: true,
              ),
              const SizedBox(height: 16),
              for (final t in book.templates)
                _Section([
                  _Option(
                    t.entry.title,
                    () => customize(t),
                    value: t.entry.amount(hidden),
                    leading: _EntryIcon(
                      book,
                      t.entry,
                      medallion: true,
                      size: 32,
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: _Option(t.active ? '启用' : '停用', () {
                          mutate(() => t.active = !t.active);
                          update(() {});
                        }, flag: t.active),
                      ),
                      for (final shift in [-1, 1])
                        ActionIcon(
                          shift < 0
                              ? Icons.arrow_upward_rounded
                              : Icons.arrow_downward_rounded,
                          shift < 0 ? '上移' : '下移',
                          () {
                            final list = book.templates;
                            final i = list.indexOf(t);
                            if (i + shift < 0 || i + shift >= list.length) {
                              return;
                            }
                            mutate(() {
                              list.removeAt(i);
                              list.insert(i + shift, t);
                            });
                            update(() {});
                          },
                          size: 18,
                        ),
                      ActionIcon(
                        Icons.remove_circle_outline_rounded,
                        '删除模板',
                        () async {
                          if (await confirmAction(
                            '删除模板',
                            '保留已记的流水。',
                            action: '删除',
                            danger: true,
                          )) {
                            mutate(() => book.templates.remove(t));
                            if (ctx.mounted) update(() {});
                          }
                        },
                        size: 19,
                      ),
                    ],
                  ),
                ]),
            ],
          );
        },
      ),
    );
  }

  String quickAccountLabel(QuickItem t) =>
      t.askAccount && t.entry.account.isEmpty
      ? context.uiLabel('每次选择')
      : book.nameOf(t.entry.account);

  Future<void> quick(Entry entry) async {
    final source = book;
    final template = source.templates
        .where((t) => identical(t.entry, entry))
        .firstOrNull;
    if (template == null || !template.active || _choosingQuickAccount) return;
    final target = studio
        ? postingDay
        : classic
        ? 0
        : day;
    if (target > 0 || book.card(entry.account)?.archived == true) {
      edit(template: entry, date: target);
      return;
    }
    if (template.askAccount && entry.account.isEmpty) {
      _choosingQuickAccount = true;
      try {
        final choices = source.activeAccounts
            .where((a) => !a.type.receivableOrDebt && a.unit == entry.unit)
            .toList();
        final account = await classicAccounts(
          null,
          choices,
          entry.title,
          false,
          unit: entry.unit,
          titleBuilder: () =>
              "${entry.title} · ${hidden ? '••••' : cash(entry.raw, entry.unit)}",
        );
        if (!mounted ||
            account == null ||
            book != source ||
            !source.templates.contains(template) ||
            !template.active ||
            !identical(template.entry, entry) ||
            !template.askAccount) {
          return;
        }
        final selected = source.card(account);
        if (account.isNotEmpty &&
            (selected == null ||
                selected.archived ||
                selected.type.receivableOrDebt ||
                selected.unit != entry.unit)) {
          notice('请选择 ${entry.unit} 账户');
          return;
        }
        entry = entry.copy(account: account);
      } finally {
        _choosingQuickAccount = false;
      }
    }
    late Entry saved;
    final value = book.convert(entry.raw, entry.unit);
    if (value == null) {
      notice('请先设置 ${entry.unit} 报价');
      return;
    }
    try {
      change(
        () => saved = book.add(
          entry.copy(
            id: '',
            day: target,
            time: clockTime(),
            fen: value,
            nativeAmount: entry.raw,
          ),
        ),
      );
    } on FormatException catch (e) {
      notice(e.message);
      return;
    }
    tick();
    undoAdd(saved, null);
  }

  Widget shortcuts() {
    final list = book.templates.where((t) => t.active).toList();
    if (list.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: _Button(
          '创建常用模板',
          templatesPage,
          fill: true,
          icon: Icons.add_rounded,
        ),
      );
    }
    return SizedBox(
      height:
          93 +
          (MediaQuery.textScalerOf(context).scale(13) - 13).clamp(0.0, 20.0) *
              2,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(19, 5, 19, 6),
        itemCount: list.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (ctx, i) {
          final e = list[i].entry;
          return _TemplateTap(
            key: ValueKey('quick-${e.id}'),
            onTap: () => quick(e),
            onLongPress: () => edit(template: e),
            child: Container(
              width: ((MediaQuery.sizeOf(ctx).width - 58) / 3).clamp(
                90.0,
                134.0,
              ),
              decoration: BoxDecoration(
                color: ctx.surface,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _EntryIcon(book, e, medallion: true, size: 32),
                  const SizedBox(height: 5),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: fitText(e.title, type(13.5, weight: semibold)),
                  ),
                  if (!hidden)
                    fitText(
                      cash(e.raw, e.unit),
                      type(11, color: ctx.secondary),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

// One tap posts immediately. Suppress a second tap on this same tile for
// the double-tap interval, without blocking another template or undo.
class _TemplateTap extends StatefulWidget {
  const _TemplateTap({
    super.key,
    required this.onTap,
    required this.onLongPress,
    required this.child,
  });
  final VoidCallback onTap, onLongPress;
  final Widget child;
  @override
  State<_TemplateTap> createState() => _TemplateTapState();
}

class _TemplateTapState extends State<_TemplateTap> {
  Timer? _cooldown;
  @override
  void dispose() {
    _cooldown?.cancel();
    super.dispose();
  }

  void _trigger(VoidCallback action) {
    if (_cooldown?.isActive == true ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    _cooldown = Timer(
      const Duration(milliseconds: 300),
      () => _cooldown = null,
    );
    action();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () => _trigger(widget.onTap),
    onLongPress: () => _trigger(widget.onLongPress),
    child: widget.child,
  );
}
