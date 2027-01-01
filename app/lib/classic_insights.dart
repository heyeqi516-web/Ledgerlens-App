part of 'main.dart';

// A report can stay on any week or year. Advice always describes the live
// book, so a tap from the receipt and the report must share one snapshot.
final _revealAdvice = Expando<bool>();

extension _CurrentInsights on _OverviewState {
  ClassicInsights get _ideas => ClassicInsights(book, stats);

  Set<String> get mutedIdeas => (prefs['insights.muted'] as List? ?? const [])
      .whereType<String>()
      .toSet();
  String get _adviceMonth => stamp(monthOf(0));
  Set<String> get snoozedIdeas => book.options['insights.month'] == _adviceMonth
      ? (book.options['insights.snoozed'] as List? ?? const [])
            .whereType<String>()
            .toSet()
      : <String>{};

  List<ClassicInsight> get visibleIdeas {
    if (hidden || !classic || prefs['insights'] == false) return const [];
    final muted = mutedIdeas, snoozed = snoozedIdeas;
    final all = _ideas.items;
    if (muted.isEmpty && snoozed.isEmpty) return all;
    return all
        .where(
          (idea) =>
              !muted.contains(idea.kind.name) && !snoozed.contains(idea.id),
        )
        .toList();
  }

  void _snooze(Set<String> ids) => mutate(() {
    book.options['insights.month'] = _adviceMonth;
    book.options['insights.snoozed'] = ids.toList();
  });

  Future<void> ideaMenu(ClassicInsight idea) async {
    final source = book;
    final choice = await actions<String>(context.uiLabel(idea.kind.caption), [
      ('once', context.uiLabel('本月隐藏这条'), LucideIcons.eye_off),
      ('mute', context.uiLabel('不再提示这类'), LucideIcons.bell_off),
      ('manage', context.uiLabel('管理建议'), LucideIcons.sliders_horizontal),
    ]);
    if (!mounted || !identical(source, book) || choice == null) return;
    if (choice == 'manage') return manageInsights();
    final permanent = choice == 'mute';
    void apply(bool hide) {
      if (!mounted || !identical(source, book)) return;
      final ids = permanent ? mutedIdeas : snoozedIdeas;
      final key = permanent ? idea.kind.name : idea.id;
      hide ? ids.add(key) : ids.remove(key);
      if (permanent) {
        setPreference('insights.muted', ids.toList());
      } else {
        _snooze(ids);
      }
    }

    apply(true);
    tell(
      context.uiLabel(permanent ? '已关闭此类建议' : '本月已隐藏'),
      action: () => apply(false),
      label: context.uiLabel('撤销'),
    );
  }

  Future<void> manageInsights() => preferenceScreen('建议', (ctx, refresh) {
    final muted = mutedIdeas;
    final enabled = prefs['insights'] != false;
    return [
      _Section([
        _ServiceRow(
          '显示建议',
          () {
            setPreference('insights', !enabled);
            refresh();
          },
          on: enabled,
          key: const Key('insights-master'),
        ),
      ]),
      if (enabled)
        _Section([
          for (final kind in InsightKind.values)
            _ServiceRow(
              kind.caption,
              () {
                if (!muted.add(kind.name)) muted.remove(kind.name);
                setPreference('insights.muted', muted.toList());
                refresh();
              },
              on: !muted.contains(kind.name),
              key: Key('idea-type-${kind.name}'),
            ),
        ], title: '建议类型'),
      if (snoozedIdeas.isNotEmpty)
        _Section([
          _ServiceRow(
            '恢复本月隐藏的建议',
            () {
              _snooze({});
              refresh();
            },
            value: ctx.itemCount(snoozedIdeas.length),
            key: const Key('ideas-restore'),
          ),
        ]),
    ];
  });

  ({String title, int count})? get insightTeaser {
    final items = visibleIdeas;
    return items.isEmpty
        ? null
        : (title: items.first.title, count: items.length);
  }

  void openInsights() {
    if (!mounted || insightTeaser == null) return;
    _revealAdvice[this] = true;
    if (tab == 3) {
      change(() {});
    } else {
      navigate(3, follow: true);
    }
  }
}

enum InsightKind {
  budget('预算超支'),
  change('支出变化'),
  drinks('咖啡奶茶'),
  delivery('外卖频次'),
  recurring('周期支出'),
  assistants('AI 订阅重叠'),
  music('音乐订阅重叠'),
  storefront('订阅渠道'),
  annual('年付建议'),
  renewal('即将续费'),
  shortage('余额不足');

  const InsightKind(this.caption);
  final String caption;
}

class ClassicInsight {
  const ClassicInsight(
    this.kind,
    this.title,
    this.note,
    this.rows, {
    this.target = '',
    this.yearlySaving,
    this.comparison,
  });

  final InsightKind kind;
  final String title, note, target;
  final Entries rows;
  final int? yearlySaving;
  final Comparison? comparison;
  String get id => target.isEmpty ? kind.name : '${kind.name}-$target';
}

class ClassicInsights {
  factory ClassicInsights(LedgerBook book, SpendingIndex stats) {
    final revision = (
      book.revision,
      today,
      book.statementDay,
      book.base,
      book.budget,
    );
    final last = _cache[book];
    if (last != null &&
        last._revision == revision &&
        identical(last.current.stats.source, stats.source)) {
      return last;
    }
    return _cache[book] = ClassicInsights._(book, stats, revision);
  }

  ClassicInsights._(this._book, this._source, this._revision)
    : current = ClassicStatement(
        _book,
        _source,
        _book.rangeFor(Period.month).within(firstDay, lastDay),
      );

  static final _cache = Expando<ClassicInsights>();
  final (int, DateTime, int, String, int) _revision;
  final LedgerBook _book;
  final SpendingIndex _source;
  final ClassicStatement current;
  late final ClassicStatement budgetStatement =
      current.span == current.budget.span
      ? current
      : ClassicStatement(_book, current.stats, current.budget.span);
  late final List<ClassicInsight> items = List.unmodifiable(_build());
  ClassicInsight? find(String id) => items.where((i) => i.id == id).firstOrNull;

  String _money(int amount) => cash(amount, _book.base);
  String get _period => current.regularMonth ? '本月' : '本期';

  Iterable<ClassicInsight> _build() sync* {
    final budget = current.budget;
    if (budget.over) {
      final index = _source.budgetOnly.forBook(_book);
      final prices = index.coverage(budget.span, flow: Flow.expense);
      if (prices.missing == 0) {
        yield ClassicInsight(
          InsightKind.budget,
          '本月已超预算 ${prices.describe(_money(-budget.left))}',
          '预算 ${_money(budget.limit)} · 已花 ${prices.describe(_money(budget.spent))}',
          index.rows(budget.span, flow: Flow.expense),
        );
      }
    }
    final change = current.changes.firstOrNull;
    if (change != null &&
        change.current > change.previous &&
        change.rows.every((e) => e.hasQuote) &&
        change.before.every((e) => e.hasQuote) &&
        current.before.isNotEmpty) {
      final prior = current.regularMonth ? '上月同期' : '上期同期';
      yield ClassicInsight(
        InsightKind.change,
        '${change.label}比$prior多 ${_money(change.current - change.previous)}',
        '$_period ${_money(change.current)} · $prior ${_money(change.previous)}',
        change.rows,
        comparison: change,
      );
    }
    final drinks = RegExp('奶茶|咖啡|饮品|星巴克|喜茶|茶百道|霸王茶姬|蜜雪冰城');
    final delivery = RegExp('外卖|饿了么');
    final coffee = <Entry>[], meals = <Entry>[];
    for (final e in current.rows) {
      if (e.kind == Kind.coffee ||
          drinks.hasMatch(e.title) ||
          drinks.hasMatch(e.subtype)) {
        coffee.add(e);
      } else if (delivery.hasMatch(e.title) || delivery.hasMatch(e.subtype)) {
        meals.add(e);
      }
    }
    for (final rows in [coffee, meals]) {
      if (rows.length < 2 || !rows.every((e) => e.hasQuote)) continue;
      // A receipt may cover several drinks. Refunds reduce net spending,
      // but never count as an extra purchase or trigger a frequency tip.
      final refunds = rows.where((e) => e.isRefund).length;
      final count = rows.length - refunds;
      if (count < 2) continue;
      final total = _book.postedTotal(rows);
      final drink = identical(rows, coffee);
      yield ClassicInsight(
        drink ? InsightKind.drinks : InsightKind.delivery,
        '$_period${drink ? "咖啡奶茶" : "外卖"} · $count 笔',
        refunds > 0
            ? '净支出 ${_money(total)} · 退款 $refunds 笔'
            : '共 ${_money(total)} · 平均每笔 ${_money((total / count).round())}',
        rows,
      );
    }
    if (_book.plans.isEmpty) return;
    yield* _subscriptions();
    yield* _renewals();
    yield* _shortages();
  }

  static final _assistant = RegExp(
    r'ChatGPT|Claude|Gemini|Google AI|Kimi|DeepSeek|Grok|豆包|千问|文心一言|Perplexity|腾讯元宝|智谱清言|MiniMax|AI 助手',
    caseSensitive: false,
  );
  static final _music = RegExp(
    r'Spotify|Apple Music|YouTube Music|网易云|黑胶|QQ\s*音乐|音乐会员|酷狗|酷我|Tidal|Deezer|汽水音乐',
    caseSensitive: false,
  );
  static final _developer = RegExp(
    r'\b(Copilot Pro|GitHub Pro)\b|^GitHub$',
    caseSensitive: false,
  );

  static String _names(List<ProjectedBill> group) =>
      group.take(3).map((b) => b.due.title).join('、') +
      (group.length > 3 ? '等' : '');
  static Entries _samples(List<ProjectedBill> group) => [
    for (final b in group) b.due,
  ];

  bool _overlap(List<ProjectedBill> bills) {
    // A replacement starting after a limited plan ended is not a duplicate.
    var from = 0, until = lastDay;
    for (final bill in bills) {
      final p = _book.plans[bill.due.id]!;
      from = math.max(from, p.day);
      if (p.limit > 0) until = math.min(until, p.occurrenceDay(p.limit) - 1);
    }
    return from <= until;
  }

  Iterable<ClassicInsight> _subscriptions() sync* {
    final bills = current.fixed;
    if (bills.isEmpty) return;
    final priced = bills.where((b) => b.priced && b.annual > 0).toList();
    final complete = !current.missingPrices;
    final share = current.paid > 0 && complete
        ? '相当于$_period支出的 ${(current.monthly / current.paid * 100).round()}% · '
        : '';
    yield ClassicInsight(
      InsightKind.recurring,
      '${bills.length} 个周期账单${complete ? " · 月均 ${_money(current.monthly)}" : ""}',
      complete ? '$share下月起 12 个月约 ${_money(current.annual)}' : '部分账单缺少汇率',
      _samples(bills),
    );
    for (final (kind, pattern, name) in [
      (InsightKind.assistants, _assistant, ' AI 助手'),
      (InsightKind.music, _music, '音乐'),
    ]) {
      final group = bills.where((b) => pattern.hasMatch(b.due.title)).toList()
        ..sort((a, b) {
          final cost = a.annual.compareTo(b.annual);
          return cost != 0 ? cost : a.due.day.compareTo(b.due.day);
        });
      if (group.length < 2 ||
          group.any((b) => !b.priced || b.annual <= 0) ||
          !_overlap(group)) {
        continue;
      }
      final monthly = _book.costOf(
        group.annualInputs,
        divisor: 12,
        target: _book.base,
      );
      final saving = _book.costOf(
        group.skip(1).annualInputs,
        target: _book.base,
      );
      yield ClassicInsight(
        kind,
        '${group.length} 个$name同时在扣',
        '${_names(group)}，每月共 ${_money(monthly)}。只留一个的话，最多每年省 ${_money(saving)}',
        _samples(group),
        yearlySaving: saving,
      );
    }

    // Scenario only. Never infer vendor offers, scrape prices, or count the
    // same saving twice in any total. The comparison baseline is explicit.
    final store = priced
        .where(
          (b) =>
              _assistant.hasMatch(b.due.title) &&
              _book.card(b.due.account)?.type == AccountType.store,
        )
        .toList();
    if (store.isNotEmpty) {
      final apple = store.every((b) {
        final card = _book.card(b.due.account);
        return card != null &&
            (card.icon == 8 ||
                card.icon == _issuerMatch('App Store') ||
                RegExp(
                  'App Store|苹果商店',
                  caseSensitive: false,
                ).hasMatch(card.name));
      });
      final saving = _book.costOf(
        store.annualInputs,
        divisor: 5,
        target: _book.base,
      );
      if (saving > 0) {
        yield ClassicInsight(
          InsightKind.storefront,
          '${store.length} 个订阅走 ${apple ? "App Store" : "应用商店"}',
          '${_names(store)}。若官网便宜 20%，按当前订阅费用试算',
          _samples(store),
          yearlySaving: saving,
        );
      }
    }
    for (final b in priced) {
      final e = b.due;
      if (!_developer.hasMatch(e.title) ||
          e.repeat != Repeat.monthly ||
          e.limit > 0 ||
          e.everyDays > 0) {
        continue;
      }
      final saving = _book.convert(e.raw * 2, e.unit, _book.base);
      if (saving == null || saving <= 0 || b.nativeYear != e.raw * 12) continue;
      yield ClassicInsight(
        InsightKind.annual,
        '${e.title} 改年付',
        '月付一年 ${cash(e.raw * 12, e.unit)}，假设年付按 10 个月计，为 ${cash(e.raw * 10, e.unit)}',
        [e],
        target: e.id,
        yearlySaving: saving,
      );
    }
  }

  Iterable<ClassicInsight> _renewals() sync* {
    // Include a final renewal this month and the next one after an old,
    // unresolved occurrence. Neither is guaranteed to be in annual costs.
    final renewals = [
      for (final p in _book.plans.values)
        if (p.repeat == Repeat.yearly && p.intent == Flow.expense)
          ..._book.occurrences(p, 0, 30),
    ]..sort((a, b) => a.day.compareTo(b.day));
    for (final e in renewals) {
      final when = switch (e.day) {
        0 => '今天',
        1 => '明天',
        _ => '${e.day} 天后',
      };
      yield ClassicInsight(
        InsightKind.renewal,
        '${e.title} $when续费',
        '${shortDate(dateAt(e.day))} 将扣 ${cash(e.raw, e.unit)} · ${e.cycleLabel}',
        [e],
        target: e.id,
      );
    }
  }

  Iterable<ClassicInsight> _shortages() sync* {
    for (final gap in _book.fundingGaps().entries) {
      final account = gap.key, forecast = gap.value;
      final affected = [
        for (final step in forecast.steps)
          if (step.balance < 0 && step.entry.movement(account.id) < 0)
            step.entry,
      ];
      if (affected.isEmpty) continue;
      final first = affected.first;
      final date = first.day < 0 ? '逾期账单余额' : shortDate(dateAt(first.day));
      yield ClassicInsight(
        InsightKind.shortage,
        '${account.name} $date不足',
        '${first.title} 可能扣款失败，到下个月底最多差 ${cash(forecast.gap, account.unit)}',
        affected,
        target: account.id,
      );
    }
  }
}
