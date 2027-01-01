part of 'services.dart';

class ChatProposal {
  const ChatProposal._(
    this._op,
    this.span,
    this.match,
    this.title,
    this.amount,
    this.income,
    this.unit,
    this.category,
    this.exclude, [
    this._bound,
  ]);
  // Only the on-device resolver can bind a proposal to previous result rows.
  // The wire format never accepts identifiers or a list of candidates.
  final List<Entry>? _bound;
  final String _op;
  bool get add => _op == 'add';
  bool get delete => _op == 'delete';
  final DaySpan span;
  final String? match, title, amount, unit, category;
  final bool? income, exclude;
  static const _bad = ServiceFailure('请说清要操作的账目和内容');
  static ChatProposal parse(Json obj, LedgerBook book) {
    if (obj.keys.any(
      (k) => !const {
        'tool',
        'op',
        'period',
        'match',
        'title',
        'amount',
        'flow',
        'unit',
        'category',
        'excludeBudget',
      }.contains(k),
    )) {
      throw _bad;
    }
    String? field(String k) {
      if (!obj.containsKey(k)) return null;
      final v = obj[k];
      if (k == 'amount' && v is num && v.isFinite && v > 0) {
        final value = v.toString();
        if (RegExp(r'^\d+(?:\.\d{1,8})?$').hasMatch(value)) {
          return value.replaceFirst(RegExp(r'\.0$'), '');
        }
      }
      if (v is! String ||
          v.trim().isEmpty ||
          v.length > 64 ||
          RegExp(r'[\x00-\x1f]').hasMatch(v)) {
        throw _bad;
      }
      return v.trim();
    }

    final op = obj['op'];
    if (obj['tool'] != 'prepare' ||
        op is! String ||
        !const {'add', 'edit', 'delete'}.contains(op)) {
      throw _bad;
    }
    final add = op == 'add';
    if (op == 'delete' && obj['period'] == null) {
      throw const ServiceFailure('请说明要删除哪天的哪一笔');
    }
    final span = ChatRequest.readPeriod(
      obj['period'] ?? (add ? 'today' : 'this_month'),
      book,
    )!;
    final match = field('match'),
        title = field('title'),
        amount = field('amount'),
        unit = field('unit'),
        cat = field('category');
    final income = switch (field('flow')) {
      null => null,
      'expense' => false,
      'income' => true,
      _ => throw _bad,
    };
    if (unit != null && !currencies.containsKey(unit)) throw _bad;
    if (amount != null) {
      // For edits the original currency is resolved after local matching.
      // Re-check the exact number of decimal places once a row is chosen.
      final selected = unit ?? (add ? book.base : null);
      final decimalPlaces = amount.contains('.')
          ? amount.split('.').last.length
          : 0;
      final digits = selected == null
          ? math.min(decimalPlaces, 8)
          : places(selected);
      if ((parseUnits(amount, digits) ?? 0) <= 0) throw _bad;
    }
    if (obj.containsKey('excludeBudget') && obj['excludeBudget'] is! bool) {
      throw _bad;
    }
    final exclude = obj['excludeBudget'] as bool?;
    if (add) {
      if (title == null ||
          amount == null ||
          income == null ||
          match != null ||
          span.length != 1 ||
          span.end > 0) {
        throw _bad;
      }
    } else {
      if (match == null || span.length > 366) throw _bad;
      final changes =
          title != null || amount != null || cat != null || exclude != null;
      if ((op == 'edit') != changes) throw _bad;
    }
    return ChatProposal._(
      op,
      span,
      match,
      title,
      amount,
      income,
      unit,
      cat,
      exclude,
    );
  }

  // Select only on this device. No transaction ID or local search result
  // is sent back to the planner. Never assume the first match is the right one.
  List<Entry> matches(LedgerBook book, SpendingIndex stats) {
    if (add) return const [];
    final edit = PostingEdits(book), term = match!.toLowerCase();
    return (_bound ?? stats.rows(span))
        .where(
          (e) =>
              identical(book.records[e.id], e) &&
              !e.isRefund &&
              edit.eligible(e) &&
              (income == null || income == e.income) &&
              (unit == null || unit == e.unit) &&
              (_bound != null || _matchesTerm(book, e, term)),
        )
        .take(21)
        .toList();
  }

  // Only used to seed the standard composer. The real entry, booked rates,
  // account and undo record are all produced by the normal posting path.
  Entry preview(LedgerBook b, {Entry? original}) {
    final editor = PostingEdits(b);
    if (delete ||
        add != (original == null) ||
        original != null &&
            (!identical(b.records[original.id], original) ||
                original.isRefund ||
                !editor.eligible(original))) {
      throw _bad;
    }
    final incoming = original?.income ?? income!;
    final code = original?.unit ?? unit ?? b.base;
    if (unit != null && unit != code || incoming && exclude == true) throw _bad;
    final raw = amount == null
        ? original?.raw
        : parseUnits(amount!, places(code));
    if (raw == null || raw <= 0) throw _bad;
    final list = b.categories.where(
      (c) => editor.visible(c) && c.income == incoming,
    );
    final named = list
        .where((c) => c.name == category || c.id == category)
        .toList();
    if (category != null && named.length != 1) {
      throw const ServiceFailure('未找到唯一分类，请核对分类名称');
    }
    final cat = named.firstOrNull;
    if (original != null) {
      return original.copy(
        title: title,
        nativeAmount: raw,
        excludeBudget: exclude,
        kind: cat?.icon,
        categoryId: cat?.id,
        subtype: cat?.name,
      );
    }
    final selected =
        cat ??
        b.suggestMerchant(title!, income: incoming) ??
        b.questionTargets(title!.toLowerCase()).$2;
    final chosen =
        (selected != null &&
                selected.income == incoming &&
                editor.visible(selected)
            ? selected
            : null) ??
        list.where((e) => e.name == '其他').firstOrNull ??
        list.firstOrNull;
    if (chosen == null) throw _bad;
    return Entry(
      span.start,
      '',
      title!,
      0,
      chosen.icon,
      flow: incoming ? Flow.income : Flow.expense,
      account: '',
      nativeAmount: raw,
      unit: code,
      categoryId: chosen.id,
      excludeBudget: exclude ?? false,
    );
  }
}

ChartQuery _requestedChart(Json obj, LedgerBook book) {
  const bad = ServiceFailure('无法识别图表范围');
  if (obj.keys.any(
    (k) => !const {'tool', 'kind', 'period', 'flow'}.contains(k),
  )) {
    throw bad;
  }
  final kind = ChartKind.values.where((k) => k.name == obj['kind']).firstOrNull;
  if (kind == null) throw bad;
  final income = switch (obj['flow']) {
    null || 'expense' => false,
    'income' => true,
    _ => throw bad,
  };
  return ChartQuery(
    kind,
    ChatRequest.readPeriod(obj['period'] ?? 'this_month', book)!,
    income,
  );
}
