part of 'main.dart';

/// One snapshot per open search. A keyboard resize or a theme change should
/// never scan the ledger again. Do not retain callbacks or a BuildContext.
class _SearchMatches {
  _SearchMatches(this.index, this.query, this.hidden)
    : day = today,
      base = index.book.base {
    if (query.isEmpty) return;
    for (final a in book.usable) {
      if ('${a.name} ${a.tail} ${a.type.label}'.toLowerCase().contains(query)) {
        accounts.add(a);
      }
    }
    final money = FinderIndex.number.firstMatch(query.replaceAll(',', ''));
    for (final e in index.quick(query, hide: hidden)) {
      if (e.planned) {
        plans.add(e);
      } else {
        rows.add(e);
      }
    }
    if (money == null) {
      for (final (group, names) in _serviceGroups) {
        for (final name in names) {
          final offer = _presets[name];
          final lookup =
              '$name ${offer?.$1 ?? ''} ${_serviceAliases[name] ?? ''}'
                  .toLowerCase();
          if (lookup.contains(query)) services.add((group, name));
        }
      }
    }
  }
  final rows = <Entry>[], plans = <Entry>[], accounts = <Account>[];
  final services = <(String, String)>[];

  final FinderIndex index;
  final String query, base;
  final bool hidden;
  final DateTime day;
  LedgerBook get book => index.book;
  late final String heading = _summary();

  String _summary() {
    if (hidden || rows.isEmpty) return '流水 · ${rows.length} 笔';
    final paid = book.postedTotal(rows.where((e) => e.flow == Flow.expense)),
        income = book.postedTotal(rows.where((e) => e.income));
    return [
      '流水',
      '${rows.length} 笔',
      if (rows.any((e) => e.flow == Flow.expense))
        '${rows.any((e) => e.isRefund) ? "净支出" : "支出"} ${book.displayUnits(paid)}',
      if (rows.any((e) => e.counts && book.missingPosted(e))) '含未折合',
      if (income > 0) '收入 ${book.displayUnits(income)}',
      if (rows.any(book.estimatesPosted)) '部分旧账按现价估算',
    ].join(' · ');
  }
}

/// The highlighted first result and the keyboard's return key always use
/// the same destination. Only visible rows build widgets. The heading covers every match.
class _SearchHits {
  _SearchHits(this.view, this.commands, this.open)
    : matches = view.searchResults();
  final _SearchMatches matches;
  final _SearchViewState view;
  final List<_Destination> commands;
  final Future<void> Function(Entry) open;
  _OverviewState get host => view.owner;
  LedgerBook get book => host.book;
  BuildContext get ctx => view.context;
  String get query => matches.query;
  Entries get rows => matches.rows;
  Entries get plans => matches.plans;
  List<Account> get accounts => matches.accounts;
  List<(String, String)> get services => matches.services;
  _Destination? get exact => commands
      .where(
        (d) =>
            d.title.toLowerCase() == _commandTitle(query) ||
            ctx.uiLabel(d.title).toLowerCase() == query,
      )
      .firstOrNull;

  void submit() {
    if (!view.current || query.isEmpty) return;
    if (exact case final destination?) {
      view.launch(destination);
      return;
    }
    if (accounts.isNotEmpty) {
      showCard(accounts.first);
      return;
    }
    if (rows.isNotEmpty) {
      open(rows.first);
      return;
    }
    if (plans.isNotEmpty) {
      open(plans.first);
      return;
    }
    if (commands.isNotEmpty) {
      view.launch(commands.first);
      return;
    }
    if (services.isNotEmpty) {
      newPlan(services.first);
      return;
    }
  }

  void showCard(Account a) {
    if (!view.current) return;
    FocusScope.of(ctx).unfocus();
    Navigator.pop(ctx);
    host.showAccount(a);
  }

  Future<void> newPlan((String, String) service) async {
    if (!view.current) return;
    FocusScope.of(ctx).unfocus();
    final (group, name) = service;
    final preset = _presets[name];
    await host._billForm(
      catalogName: name,
      service: preset?.$1 ?? name,
      group: group,
      amount: preset?.$2 ?? 0,
      code: preset?.$3 ?? 'CNY',
      cycle: preset?.$4 ?? Repeat.monthly,
    );
  }

  Widget result(
    Widget leading,
    String title,
    String subtitle,
    VoidCallback tap, {
    bool selected = false,
    String amount = '',
    Color? ink,
    String? id,
  }) {
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected
            ? ctx.link.withValues(alpha: ctx.dark ? .16 : .054)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(21),
        child: InkWell(
          key: id == null ? null : Key(id),
          onTap: tap,
          borderRadius: BorderRadius.circular(21),
          child: Container(
            constraints: const BoxConstraints(minHeight: 64),
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 14),
            child: Row(
              children: [
                ExcludeSemantics(
                  child: SizedBox.square(
                    dimension: 40,
                    child: Center(child: leading),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type(15.6, weight: semibold),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: type(12.1, color: ctx.secondary, height: 1.28),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (amount.isNotEmpty) ...[
                  const SizedBox(width: 7),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(ctx).width * .26,
                    ),
                    child: fitText(
                      amount,
                      type(14.4, color: ink ?? ctx.text, weight: strong),
                    ),
                  ),
                ],
                if (selected) ...[
                  const SizedBox(width: 8),
                  Icon(
                    Icons.keyboard_return_rounded,
                    color: ctx.link,
                    size: 17,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget record(Entry e, bool selected) {
    final when = e.day == 0
        ? '今天'
        : e.day == -1
        ? '昨天'
        : shortDate(dateAt(e.day));
    final meta = e.planned
        ? '${e.cycleLabel}  ·  下次 ${shortDate(dateAt(e.day))}'
        : [
            '$when ${e.time}',
            if (e.isRefund) "退款",
            book.labelOf(e),
            if (e.occurrence.isNotEmpty)
              '周期账单'
            else if (e.note.isNotEmpty)
              e.note,
          ].join('  ·  ');
    final amount = host.hidden
        ? null
        : e.planned
        ? book.convert(e.raw, e.unit, book.base)
        : book.postedValue(e);
    final price = host.hidden
        ? '••••'
        : '${e.transfer || e.planned ? '' : e.sign}${amount == null ? cash(e.raw.abs(), e.unit) : book.displayUnits(amount.abs())}';
    return result(
      _EntryIcon(book, e, size: 39),
      e.title,
      meta,
      () => open(e),
      amount: price,
      selected: selected,
      id: 'hit-${e.id}',
      ink: e.income
          ? ctx.positive
          : e.transfer
          ? ctx.secondary
          : ctx.text,
    );
  }

  Widget group(List<Widget> children) => Material(
    borderRadius: BorderRadius.circular(21),
    color: ctx.surface,
    child: Column(children: children),
  );
  List<Widget> recent() {
    final entries = book.all.where((e) => !e.planned).take(5);
    return entries.isEmpty
        ? []
        : [
            view.heading('最近记账'),
            group([for (final e in entries) record(e, false)]),
          ];
  }

  Widget serviceItem((String, String) service, bool selected) {
    final (group, name) = service;
    final preset = _presets[name];
    final caption = preset == null
        ? group
        : host.hidden
        ? preset.$1
        : '${preset.$1}  ·  ${cash(preset.$2, preset.$3)}';
    return result(
      _BillIcon(name, 37, framed: true, book: book),
      '添加 $name',
      caption,
      () => newPlan(service),
      selected: selected,
    );
  }

  List<Widget> slivers() {
    final shortcut = exact;
    final remaining = shortcut == null
        ? commands
        : commands.where((d) => d != shortcut).toList();
    final rowHeader = Row(
      children: [
        Expanded(child: view.heading(matches.heading)),
        if (!host.hidden)
          IconButton(
            key: const Key('search-options'),
            tooltip: '保存筛选或批量编辑',
            icon: Icon(Icons.more_horiz_rounded, color: ctx.link),
            onPressed: () => view.resultActions(rows),
          ),
      ],
    );
    final blocks = <Widget>[
      if (shortcut != null) ...[
        const SizedBox(height: 10),
        group([
          result(
            Icon(shortcut.icon, color: ctx.link),
            ctx.uiLabel(shortcut.title),
            '功能',
            () => view.launch(shortcut),
            selected: true,
            id: 'action-${shortcut.title}',
          ),
        ]),
      ],
      if (accounts.isNotEmpty) ...[
        view.heading('账户'),
        group([
          for (final a in accounts)
            result(
              _AccountEmblem(a, 39),
              a.name,
              [
                a.type.label,
                if (a.tail.isNotEmpty) '尾号 ${a.tail}',
                currencies[a.unit] ?? a.unit,
              ].join(' · '),
              () => showCard(a),
              selected: shortcut == null && a == accounts.first,
              id: 'find-card-${a.id}',
            ),
        ]),
      ],
      if (rows.isNotEmpty) rowHeader,
      if (plans.isNotEmpty) ...[
        view.heading('周期账单'),
        group([
          for (final e in plans.take(40))
            record(
              e,
              shortcut == null &&
                  accounts.isEmpty &&
                  rows.isEmpty &&
                  e == plans.first,
            ),
        ]),
      ],
      if (remaining.isNotEmpty) ...[
        view.heading('功能'),
        view.actions(remaining),
      ],
      if (services.isNotEmpty) ...[
        view.heading('添加周期账单'),
        group([
          for (final service in services.take(20))
            serviceItem(
              service,
              accounts.isEmpty &&
                  rows.isEmpty &&
                  plans.isEmpty &&
                  commands.isEmpty &&
                  service == services.first,
            ),
        ]),
      ],
    ];
    if (blocks.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 27),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.search_rounded,
                    size: 35,
                    color: ctx.secondary.withValues(alpha: .67),
                  ),
                  const SizedBox(height: 11),
                  Text(
                    '没有找到「${view.query}」',
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: type(15, weight: strong),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    host.hidden ? '可以搜商户、备注、分类和功能' : '试试商户、分类或金额',
                    textAlign: TextAlign.center,
                    style: type(13, color: ctx.secondary, height: 1.5),
                  ),
                ],
              ),
            ),
          ),
        ),
      ];
    }
    final split = blocks.indexOf(rowHeader) + 1;
    Widget segment(List<Widget> children, double bottom) => SliverPadding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, bottom),
      sliver: SliverList.list(children: children),
    );
    return [
      if (split > 0) segment(blocks.sublist(0, split), 0),
      if (rows.isNotEmpty)
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverList.builder(
            itemCount: rows.length,
            itemBuilder: (context, i) => Material(
              color: ctx.surface,
              borderRadius: BorderRadius.vertical(
                top: i == 0 ? const Radius.circular(21) : Radius.zero,
                bottom: i == rows.length - 1
                    ? const Radius.circular(21)
                    : Radius.zero,
              ),
              child: record(
                rows[i],
                shortcut == null && accounts.isEmpty && i == 0,
              ),
            ),
          ),
        ),
      segment(blocks.sublist(split), 28),
    ];
  }
}
