part of 'main.dart';

Map<String, List<String>> _shopMenus(
  LedgerBook book, {
  bool defaults = false,
}) => book.shops.resolve(
  book,
  excluded: _categoryNames(book, false),
  defaults: defaults,
);

extension _MerchantShortcuts on _OverviewState {
  Future<void> merchantShortcuts({String? category}) async {
    final types = _receiptCategories(book, false);
    if (types.isEmpty) {
      await classicManageCategories();
      return;
    }
    var selected =
        types.where((c) => c.id == category).firstOrNull ?? types.first;
    await surface<void>(
      (_) => StatefulBuilder(
        builder: (ctx, redraw) {
          final id = selected.id;

          final items = _shopMenus(book)[id] ?? <String>[];
          final defaults = _shopMenus(book, defaults: true)[id] ?? <String>[];
          final alternatives = defaults
              .where((x) => !items.contains(x))
              .toList();
          void store(List<String> list) {
            if (!mounted || !ctx.mounted) return;
            tick();
            mutate(() => book.shops.set(id, list));
            brandStore?.includeShops(book);
            redraw(() {});
          }

          Future<void> edit([String? old]) async {
            if (old == null && items.length >= MerchantShelf.limit) {
              notice('常用商家已达上限');
              return;
            }
            final originalBook = book;
            final change = await panel<_ShopEdit>(
              old == null ? '添加商家' : '编辑商家',
              (_) => _MerchantEditor(this, selected, items, alternatives, old),
            );
            if (change == null ||
                !ctx.mounted ||
                !mounted ||
                !identical(book, originalBook)) {
              return;
            }
            final next = change.name;
            if (next.isNotEmpty && change.art != null) {
              try {
                book.setTitleMark(next, change.art!);
              } on FormatException catch (e) {
                notice(e.message);
                return;
              }
            }
            if (next.isNotEmpty && change.rule != null) {
              book.setMerchantRule(
                next,
                change.rule!.isEmpty ? null : change.rule,
              );
            }
            store([
              if ((old == null || change.first) && next.isNotEmpty) next,
              for (final name in items)
                if (name != old)
                  name
                else if (!change.first && next.isNotEmpty)
                  next,
            ]);
          }

          final scale = MediaQuery.textScalerOf(ctx).scale(14);
          return Material(
            color: ctx.sheet,
            child: SafeArea(
              child: Column(
                children: [
                  _GridHeading(
                    '常用商家',
                    'merchant-add',
                    () => edit(),
                    hint: false,
                  ),
                  Expanded(
                    child: _ArrangeGrid<String>(
                      items: items,
                      columns: _categoryColumns,
                      height: 72 + scale * 1.9,
                      header: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _CategoryTiles(types, id, (target) {
                              if (selected.id == target.id) return;
                              tick();
                              redraw(() => selected = target);
                            }, prefix: 'merchant-category'),
                            const SizedBox(height: 16),
                            Row(
                              children: [
                                const SizedBox(width: 4),
                                Expanded(
                                  child: fitText(
                                    _receiptLabel(selected),
                                    type(19, weight: strong, color: ctx.text),
                                    alignment: Alignment.centerLeft,
                                  ),
                                ),
                                Text(
                                  '${items.length} 个',
                                  style: type(13, color: ctx.secondary),
                                ),
                                if (book.shops.customized(id))
                                  TextButton(
                                    key: const Key('merchant-reset'),
                                    onPressed: () async {
                                      if (await archiveConfirm(
                                            '恢复常用商家？',
                                            '仅重置「${_receiptLabel(selected)}」的快捷入口，历史账单保留。',
                                            '恢复',
                                          ) &&
                                          ctx.mounted) {
                                        mutate(() => book.shops.reset(id));
                                        brandStore?.includeShops(book);
                                        redraw(() {});
                                      }
                                    },
                                    child: const Text('恢复默认'),
                                  )
                                else
                                  const SizedBox(width: 6, height: 40),
                              ],
                            ),
                            if (items.isEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 24,
                                ),
                                child: Center(
                                  child: TextButton.icon(
                                    onPressed: () => edit(),
                                    icon: const Icon(Icons.add_rounded),
                                    label: const Text('添加商家'),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      reorder: (from, to) {
                        final list = items.toList();
                        list.insert(to, list.removeAt(from));
                        store(list);
                      },
                      cell: (context, i) {
                        final s = items[i];
                        return Material(
                          color: ctx.surface,
                          borderRadius: BorderRadius.circular(18),
                          child: InkWell(
                            key: ValueKey('merchant-item-$s'),
                            borderRadius: BorderRadius.circular(18),
                            onTap: () => edit(s),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  _shopMark(
                                    ctx,
                                    book,
                                    s,
                                    selected,
                                    39,
                                    framed: true,
                                  ),
                                  const SizedBox(height: 7),
                                  Flexible(
                                    child: Text(
                                      s,
                                      textAlign: TextAlign.center,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: type(
                                        13.5,
                                        weight: semibold,
                                        color: ctx.text,
                                      ),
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
                ],
              ),
            ),
          );
        },
      ),
      routeName: 'merchant-shortcuts',
    );
  }
}
