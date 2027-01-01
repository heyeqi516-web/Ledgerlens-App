part of 'book.dart';

class FinderIndex {
  FinderIndex(this.book) : revision = book.revision;
  final LedgerBook book;
  final int revision;
  final _text = <String, String>{};
  final _brief = <String, String>{};
  static final _advanced = RegExp(
    r'^(本周|这周|本月|这个月|上月|上个月|上周|今天|昨天|明天|今年|#|\d{4}[-./])|\s',
  );

  // Cache only the small set of fields used while typing in global search.
  // Dates, account names and free-form filters use the full index on demand.
  String _headline(Entry e) => _brief.putIfAbsent(
    e.id,
    () => [
      e.title,
      e.note,
      e.subtype,
      book.labelOf(e),
      book.rootLabel(e),
      if (e.isRefund) '退款',
      if (e.incomeLabels case final prior?) prior.title,
      if (e.occurrence.isNotEmpty) '周期账单',
    ].join(' ').toLowerCase(),
  );

  Entries quick(String query, {required bool hide}) {
    final term = query.trim().toLowerCase();
    if (term.isEmpty) return const [];
    if (_advanced.hasMatch(term)) return filter(term, hide: hide);
    final numeric = number.firstMatch(term.replaceAll(',', ''));
    if (numeric != null && hide) return const [];
    final match = numeric == null ? null : _amountRule(numeric);
    return [
      for (final row in book.all)
        if ((match != null && match(row)) || _headline(row).contains(term)) row,
    ];
  }

  static final spaces = RegExp(r'\s+');
  static final number = RegExp(
    r'^(>=|<=|>|<|=|≤|≥)?[¥￥$]?(\d+(?:\.\d+)?)(?:元)?$',
  );
  String keys(Entry e) => _text.putIfAbsent(e.id, () {
    final date = dateAt(e.day);
    return [
      e.title,
      e.note,
      e.category,
      e.subtype,
      e.kind.label,
      book.rootLabel(e),
      book.labelOf(e),
      if (e.isRefund) '退款',
      if (e.incomeLabels case final prior?) prior.title,
      if (e.counts) e.income ? '收入' : '支出',
      if (e.planned) '计划 账单 ${e.cycleLabel}',
      if (e.transfer) '转账 ${book.nameOf(e.to)}',
      if (e.correction) '校正 调账',
      book.nameOf(e.account),
      e.unit,
      currencies[e.unit],
      e.time,
      shortDate(date),
      dayName(e.day),
      week(date),
      stamp(date),
      '${date.year}年${shortDate(date)}',
      '${date.month}/${date.day}',
      '${two(date.month)}/${two(date.day)}',
    ].join(' ').toLowerCase();
  });

  bool Function(Entry) _amountRule(RegExpMatch m) {
    final op = m[1], value = m[2]!;
    final amounts = <String, int?>{};
    bool ok(int n, String unit) {
      final amount = amounts.putIfAbsent(
        unit,
        () => parseUnits(value, places(unit)),
      );
      if (amount == null) return false;
      return switch (op) {
        '>' => n > amount,
        '>=' || '≥' => n >= amount,
        '<' => n < amount,
        '<=' || '≤' => n <= amount,
        _ => n == amount,
      };
    }

    return (e) {
      if (ok(e.raw.abs(), e.unit) ||
          e.transfer && ok(e.received.abs(), e.targetUnit)) {
        return true;
      }
      if (e.unit != 'CNY') {
        final cny = e.planned
            ? book.convert(e.raw, e.unit)
            : e.hasQuote
            ? e.fen
            : null;
        if (cny != null && ok(cny.abs(), 'CNY')) return true;
      }
      if (book.base == 'CNY' || book.base == e.unit) return false;
      final shown = e.planned
          ? book.convert(e.raw, e.unit, book.base)
          : book.postedValue(e);
      return shown != null && ok(shown.abs(), book.base);
    };
  }

  Entries filter(String query, {bool hide = false, Entries? rows}) {
    final source = rows ?? book.all;
    final q = query.trim().toLowerCase().replaceAll(',', '');
    if (q.isEmpty) return source;
    final terms = q.split(spaces);
    final accept = <bool Function(Entry)>[];
    for (final token in terms) {
      final numeric = number.firstMatch(token);
      if (numeric != null) {
        if (hide) return [];
        accept.add(_amountRule(numeric));
        continue;
      }
      final day = parseDate(token);
      if (day != null) {
        accept.add((e) => e.day == day);
        continue;
      }
      final span = switch (token) {
        '本月' || '这个月' => book.statement(0),
        '上月' || '上个月' => book.statement(0, shift: -1),
        '本周' || '这周' => book.rangeFor(Period.week),
        '上周' => book.rangeFor(Period.week, shift: -1),
        '今年' => Period.year.at(0),
        '昨天' => const DaySpan(-1, -1),
        '今天' => const DaySpan(0, 0),
        '明天' => const DaySpan(1, 1),
        _ => null,
      };
      if (span != null) {
        accept.add((e) => span.contains(e.day));
        continue;
      }
      if (token.startsWith('#')) {
        accept.add(
          (e) => book.labelOf(e).toLowerCase().contains(token.substring(1)),
        );
        continue;
      }
      accept.add((e) => keys(e).contains(token));
    }
    return [
      for (final e in source)
        if (accept.every((rule) => rule(e))) e,
    ];
  }
}

class Answer {
  const Answer(
    this.text, {
    this.span,
    this.rows = const [],
    this.action = '',
    this.supported = true,
  });
  final String text, action;
  final DaySpan? span;
  final Entries rows;
  final bool supported;
}

extension LedgerQuestions on LedgerBook {
  static final _asksBudget = RegExp('预算|每天能花|日均可用|超支|还能花');

  // A filtered category need not have the coverage of its whole period.
  PriceCoverage postedCoverage(Iterable<Entry> rows) {
    int missing = 0, estimated = 0;
    for (final row in rows) {
      if (missingPosted(row)) {
        missing++;
      } else if (estimatesPosted(row)) {
        estimated++;
      }
    }
    return (missing: missing, estimated: estimated);
  }

  (Account?, Category?) questionTargets(String s) {
    final accountsByLength = [...accounts]
      ..sort((a, b) => b.name.length.compareTo(a.name.length));
    final account = accountsByLength
        .where((a) => s.contains(a.name.toLowerCase()))
        .firstOrNull;
    final cats = [...categories]
      ..sort((a, b) => b.name.length.compareTo(a.name.length));
    final cat = cats
        .where(
          (c) =>
              s.contains(c.name.toLowerCase()) &&
              !['收入', '其他'].contains(c.name),
        )
        .firstOrNull;
    return (account, cat);
  }

  String questionMerchant(String s, Account? account, Category? cat) {
    // Recognise a merchant outside this period too. An empty month for
    // that merchant must not fall back to the whole ledger. A default
    // title matching the category must not hide its other merchants.
    String merchant = '';
    for (final e in records.values) {
      final title = e.title;
      if (!e.counts ||
          title.length < 2 ||
          title.length <= merchant.length ||
          title == cat?.name ||
          title == account?.name ||
          const {'收入', '支出', '其他', '收支', '记账', '消费'}.contains(title) ||
          !s.contains(title.toLowerCase())) {
        continue;
      }
      merchant = title;
    }
    return merchant;
  }

  bool matchesSubject(
    Entry e,
    Account? account,
    Category? cat,
    String merchant,
  ) =>
      (account == null || e.account == account.id) &&
      (merchant.isNotEmpty
          ? e.title == merchant
          : cat == null ||
                categoryKey(e) == cat.id ||
                category(categoryKey(e))?.parent == cat.id);

  DaySpan questionPeriod(String question) =>
      questionPeriodIfValid(question) ?? statement(0);

  // Invalid explicit dates must not quietly broaden a query or a preview
  // to the whole current month. Absent dates keep the usual period rules.
  DaySpan? questionPeriodIfValid(String question) {
    final s = question.replaceAll(FinderIndex.spaces, '');
    final dates = RegExp(
      r'(?:([12]\d{3})年)?(\d{1,2})月(?:(\d{1,2})[日号])?'
      r'|([12]\d{3})[-./](\d{1,2})[-./](\d{1,2})',
    ).allMatches(s);
    final shorthand = RegExp(r'(?:至|到|~|～|—|–|-)(\d{1,2})[日号]');
    DaySpan? selected;
    int year = today.year, previousEnd = 0;
    DaySpan? period(int month, int? day) {
      final d = DateTime(year, month, day ?? 1);
      if (year < 1900 ||
          year > 2199 ||
          d.year != year ||
          d.month != month ||
          d.day != (day ?? 1)) {
        return null;
      }
      final offset = dayOffset(d);
      return day == null ? Period.month.at(offset) : DaySpan(offset, offset);
    }

    for (final m in dates) {
      // Never include every intervening day when the question names two
      // separate dates without asking for a continuous range.
      if (previousEnd != 0 &&
          !const {
            '至',
            '到',
            '~',
            '～',
            '—',
            '–',
            '-',
          }.contains(s.substring(previousEnd, m.start))) {
        return null;
      }
      previousEnd = m.end;
      year = int.tryParse(m[1] ?? m[4] ?? '') ?? year;
      final month = int.parse(m[2] ?? m[5]!);
      final day = int.tryParse(m[3] ?? m[6] ?? '');
      final span = period(month, day);
      if (span == null) return null;
      selected = selected == null
          ? span
          : DaySpan(
              math.min(selected.start, span.start),
              math.max(selected.end, span.end),
            );
      if (day != null) {
        final last = shorthand.matchAsPrefix(s, m.end);
        if (last != null) {
          final end = period(month, int.parse(last[1]!));
          if (end == null) return null;
          selected = DaySpan(
            math.min(selected.start, end.start),
            math.max(selected.end, end.end),
          );
        }
      }
    }
    if (selected != null) return selected;
    final days = RegExp(r'(?:过去|最近|近)(\d{1,4})天').firstMatch(s);
    if (days != null) {
      return DaySpan(
        1 - int.parse(days[1]!).clamp(1, 3660),
        0,
      ).within(firstDay, lastDay);
    }
    for (final pair in [
      ('昨天', -1),
      ('前天', -2),
      ('今天', 0),
      ('明天', 1),
      ('后天', 2),
    ]) {
      if (s.contains(pair.$1)) return DaySpan(pair.$2, pair.$2);
    }
    // Relative budget months are calendar months, even before payday.
    DaySpan month(int shift) => _asksBudget.hasMatch(s)
        ? Period.month.at(0, shift: shift)
        : statement(0, shift: shift);
    if (s.contains('上上月')) return month(-2);
    if (s.contains('上月') || s.contains('上个月')) return month(-1);
    if (s.contains('下月') || s.contains('下个月')) return month(1);
    if (s.contains('上周') || s.contains('上星期')) {
      return rangeFor(Period.week, shift: -1);
    }
    if (s.contains('本周') || s.contains('这周') || s.contains('这星期')) {
      return rangeFor(Period.week);
    }
    if (s.contains('上季')) return rangeFor(Period.quarter, shift: -1);
    if (s.contains('本季') || s.contains('这季')) return rangeFor(Period.quarter);
    if (s.contains('去年')) return rangeFor(Period.year, shift: -1);
    if (s.contains('今年') || s.contains('本年')) return rangeFor(Period.year);
    if (s.contains('全部') || s.contains('所有') || s.contains('总共')) {
      return DaySpan(
        records.isEmpty ? 0 : records.values.map((e) => e.day).reduce(math.min),
        0,
      );
    }
    return month(0);
  }

  Answer answer(String question, {bool hidden = false, SpendingIndex? cached}) {
    if (hidden) return const Answer('金额已隐藏。显示金额后才能查询账本。');
    final s = question.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    bool has(String pattern) => RegExp(pattern).hasMatch(s);
    final setting = has('怎么|哪里|设置|在哪|关闭|打开|开启|如何|提醒|功能|添加|修改|调整|换成');
    if (setting) {
      for (final item in const [
        ('mcp|电脑|局域网|agent', '电脑助手'),
        ('备份|导入|导出|恢复', '数据与备份'),
        ('每周预算|周预算|星期预算', '每周预算'),
        ('分类预算|类别预算', '分类预算'),
        ('预算', '每月预算'),
        ('助手|服务商|模型|密钥', '助手设置'),
        ('提醒|通知', '账单提醒'),
        ('周期|订阅|定期|[待代]扣', '周期账单'),
        ('洞察|建议', '建议'),
        ('汇率|币价|外币', '汇率与币价'),
        ('外观|深色|颜色|布局', '外观'),
        ('网络|联网', '联网'),
        ('模板|随手', '随手记'),
        ('转账', '转账'),
        ('收入', '记收入'),
        ('支出|记账', '记支出'),
        ('账户|钱包', '账户管理'),
        ('分类', '分类'),
        ('分期|借|欠|垫付', '欠款借出'),
      ]) {
        if (has(item.$1)) return Answer('可以直接打开「${item.$2}」。', action: item.$2);
      }
      return const Answer('可以从设置里调整。', action: '全部设置');
    }
    final span = questionPeriodIfValid(s);
    if (span == null) {
      return const Answer('请检查日期，连续区间可以用“至”连接。', supported: false);
    }
    final stats = cached ?? SpendingIndex(all);
    final rows = stats.rows(span);
    String money(int n) => displayUnits(n);
    Answer figures(
      String message, {
      required Entries rows,
      DaySpan? span,
      String action = '',
    }) {
      final estimate = base != 'CNY' && rows.any(estimatesPosted);
      final unpriced = rows.any((e) => !e.hasQuote && e.unit != base);
      return Answer(
        [
          message,
          if (estimate) '部分旧账按当前汇率估算。',
          if (unpriced) '未含缺少报价的记录。',
        ].join(),
        span: span,
        rows: rows,
        action: action,
      );
    }

    if (has('小结|总结|概况|回顾|分析.*(收支|开销|账单)') && !has('对比|比较')) {
      final totals = stats.forBook(this);
      final rank = groupSpending(
        rows
            .where((e) => e.flow == Flow.expense && postedValue(e) != null)
            .toList(),
        rootLabel,
        posted: true,
      ).take(3);
      return figures(
        [
          '${span.label} · ${rows.length} 笔',
          '收入    ${money(totals.sum(span, 1))}',
          '支出    ${money(totals.sum(span, 0))}',
          '结余    ${money(totals.net(span))}',
          if (rank.isNotEmpty) '\n主要支出',
          for (final g in rank) '${g.label}    ${money(g.sum)}',
        ].join('\n'),
        span: span,
        rows: rows,
      );
    }

    final (account, cat) = questionTargets(s);
    if (_asksBudget.hasMatch(s)) {
      final weekly = has('周|星期');
      final destination = weekly
          ? '每周预算'
          : cat == null
          ? '每月预算'
          : '分类预算';
      final b = postedBudget(
        weekly: weekly,
        anchor: span.contains(0) ? 0 : span.start,
        categoryId: weekly ? null : cat?.id,
      );
      if (!b.enabled) {
        return Answer(
          '还没设置${weekly ? '每周' : cat?.name ?? '每月'}预算。',
          action: destination,
        );
      }
      final entries = budgetRows(
        b.span,
        categoryId: weekly ? null : cat?.id,
        candidates: stats.rows(b.span, flow: Flow.expense),
      ).toList();
      final prices = postedCoverage(entries);
      final label =
          '${b.span.label}，${weekly ? '' : cat?.name ?? ''}预算 ${money(b.limit)}';
      String priced(int amount) => prices.describe(money(amount));
      return Answer(
        prices.missing > 0
            ? '$label，${prices.note}，暂无法计算剩余金额。'
            : '$label，已花 ${priced(b.spent)}，${b.over ? '超出' : '剩余'} ${priced(b.left.abs())}。${!b.over && b.span.contains(0) ? '每天可用 ${priced(b.perDay!)}。' : ''}',
        span: b.span,
        rows: entries,
        action: destination,
      );
    }
    if (has('净资产|余额|多少钱在|现金|存款|负债|总资产')) {
      if (account != null) {
        if (!account.track) {
          return Answer('${account.name}未跟踪余额。', action: '账户管理');
        }
        final available = balance(account.id);
        final f = forecast(
          account,
          dayOffset(DateTime(today.year, today.month + 2, 0)),
        );
        return Answer(
          '${account.name}余额 ${cash(available, account.unit)}。到下月底预计 ${cash(f.finalBalance, account.unit)}。',
          rows: f.steps.map((e) => e.entry).toList(),
          action: '钱包',
        );
      }
      final n = position();
      return Answer(
        '净资产 ${cash(n.net, base)}。资产 ${cash(n.assets, base)}，负债 ${cash(n.debts, base)}。${n.missing.isEmpty ? '' : '未含 ${n.missing.join('、')}。'}',
        action: '钱包',
      );
    }
    if (has('借出|欠|垫付|还款|分期')) {
      final claim = has('借出|垫付|欠我');
      final list = obligations.where(
        (a) => a.type.claim == claim && outstanding(a) > 0,
      );
      final values = list.map((a) => convert(outstanding(a), a.unit, base));
      final n = values.whereType<int>().fold<int>(0, (a, b) => a + b);
      return Answer(
        '${list.length} 项${claim ? '待收回' : '待还'}，合计 ${cash(n, base)}。${values.contains(null) ? '未包含缺少报价的账户。' : ''}',
        action: claim ? '别人欠我' : '欠款',
      );
    }
    if (has('[待代]扣|待收|周期|订阅|计划|即将|固定支出')) {
      final costs = plans.values
          .where(
            (p) => p.intent == Flow.expense && !p.paused && nextDue(p) != null,
          )
          .toList();
      final next =
          has('[待代]扣|待收|计划|即将')
                ? nextBills.reversed
                      .where((e) => !has('待收') || e.intent == Flow.income)
                      .where((e) => !has('[待代]扣') || e.intent == Flow.expense)
                      .toList()
                : [
                    for (final p in costs.where((p) => p.repeat != Repeat.once))
                      nextDue(p)!,
                  ]
            ..sort((a, b) => a.day.compareTo(b.day));
      return Answer(
        next.isEmpty
            ? '暂无对应计划。'
            : '${next.length} 项，最近一笔是 ${shortDate(dateAt(next.first.day))} 的${next.first.title}，金额 ${cash(next.first.raw, next.first.unit)}。',
        rows: next,
        action: '周期账单',
      );
    }
    if (has('转账')) {
      final transfers = stats.rows(span, flow: Flow.transfer);
      return figures(
        '${span.label} 有 ${transfers.length} 笔转账，合计 ${money(postedTotal(transfers))}，不计收支。',
        span: span,
        rows: transfers,
      );
    }
    final merchant = questionMerchant(s, account, cat);
    final income = has('收入|赚|工资|进账') && !has('收支') || cat?.income == true;
    final flow = income ? Flow.income : Flow.expense;
    bool test(Entry e) =>
        matchesSubject(e, account, cat, merchant) &&
        (cat != null ||
            merchant.isNotEmpty ||
            !has('外卖') ||
            e.title.contains('外卖') ||
            e.note.contains('外卖') ||
            e.subtype.contains('外卖'));
    late final filtered = rows.where((e) => e.flow == flow && test(e)).toList();
    if (has('最大|最高|最多|排行|前几|大头|排名')) {
      if (filtered.isEmpty) return Answer('${span.label} 暂无相关流水。', span: span);
      if (has('哪笔|一笔|单笔')) {
        Entry? largest;
        int? value;
        for (final item in filtered) {
          final amount = postedValue(item);
          if (amount != null && (value == null || amount > value)) {
            value = amount;
            largest = item;
          }
        }
        if (largest == null || value == null) {
          return Answer('暂时没有可折合的金额。', span: span, rows: filtered);
        }
        return figures(
          '${shortDate(dateAt(largest.day))} 的${largest.title}，共 ${money(value)}。',
          span: span,
          rows: [largest],
        );
      }
      final top = groupSpending(
        filtered,
        has('商户|商家|店') ? (e) => e.title : rootLabel,
        posted: true,
      ).take(3);
      return figures(
        '${span.label}${income ? '收入' : '支出'}靠前的是${top.map((g) => '${g.label} ${money(g.sum)}').join('、')}。',
        span: span,
        rows: [for (final g in top) ...g.rows],
      );
    }
    if (has('对比|比较|比上|变化|多花|少花')) {
      final now = has('周') ? rangeFor(Period.week) : statement(0),
          before = has('周')
              ? rangeFor(Period.week, shift: -1)
              : statement(0, shift: -1);
      final a = stats.rows(now, flow: flow).where(test).toList(),
          b = stats.rows(before, flow: flow).where(test).toList();
      final movement = FenTotal();
      for (final e in a) {
        movement.add(e, reporting: this);
      }
      for (final e in b) {
        movement.add(e, subtract: true, reporting: this);
      }
      final diff = movement.value;
      return figures(
        '${now.label} ${money(postedTotal(a))}，${before.label} ${money(postedTotal(b))}。${diff == 0 ? '两期持平' : '本期${diff > 0 ? '多' : '少'} ${money(diff.abs())}'}。',
        rows: [...a, ...b],
      );
    }
    if (cat != null || merchant.isNotEmpty || account != null || has('外卖')) {
      final object = merchant.isNotEmpty
          ? merchant
          : (cat?.name ?? account?.name ?? '外卖');
      return figures(
        '${span.label}，$object${filtered.length} 笔${income ? '收入' : '支出'}，合计 ${money(postedTotal(filtered))}。',
        span: span,
        rows: filtered,
      );
    }
    if (!has(
      '花|支出|消费|收入|结余|收支|记录|几笔|多少笔|开销|流水|账本|赚|总计|省|总额|收了|支出|日均|平均|汇总|收了|攒|统计|花费|开支|情况|账单|明细|今天|昨天|本周|上周|本月|上月|上个月|这个月|今年|去年|这个季度|本季|剩下',
    )) {
      return const Answer('我能查收支、预算、账户、计划和商户，也能帮你找设置。', supported: false);
    }
    final days = span.contains(0) ? 1 - span.start : span.length;
    final totals = stats.forBook(this);
    final paid = totals.sum(span, 0), received = totals.sum(span, 1);
    return figures(
      '${span.label} 已记 ${rows.length} 笔，支出 ${money(paid)}，收入 ${money(received)}，结余 ${money(totals.net(span))}。${has('日均|平均') ? '日均支出 ${money((paid / days).round())}。' : ''}',
      span: span,
      rows: rows,
    );
  }
}
