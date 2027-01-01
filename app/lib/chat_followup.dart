part of 'services.dart';

bool _matchesTerm(LedgerBook book, Entry row, String term) {
  final aliases = _mealAliases(term);
  final words = aliases.isEmpty ? [term] : aliases;
  return [
    row.title,
    book.labelOf(row),
    book.rootLabel(row),
    row.subtype,
  ].any((label) => words.any(label.toLowerCase().contains));
}

// A request to act on an answer should not require another transmission.
// Resolve only against records actually underlying that answer. Neither a
// generated message nor a restored transcript is a source of record IDs.
abstract final class _FollowUp {
  static final _lead = RegExp(
    r'^(?:那(?:么)?|接下来|现在)?(?:你|请|麻烦|可以|能不能|可不可以|能否|能|帮我|替我|给我|帮忙|把|将|，|,)+',
  );
  static final _tail = RegExp(r'(?:[吧呢吗么呀啊啦了，,！!。？?]|好不好|谢谢你?|好吗|可以吗)+$');
  static final _remove = RegExp(r'(?:删除|删掉|删去|移除|删了|删)(?:一下|掉|了)?');
  static final _change = RegExp(
    r'(?:的?金额|的?价格)?(?:修改|更改|调整|改|调|换|设)(?:一下)?(?:成为|成|为|到)\s*[¥￥]?(\d{1,10}(?:\.\d{1,8})?)(?:元|块钱?)?$',
  );
  static final _budget = RegExp(
    r'(?:的)?(排除预算|从预算(?:中|里)?排除|不计(?:入)?预算|计入预算|算入预算)$',
  );
  static final _category = RegExp(
    r'(?:的?(?:分类|类别)(?:改成|改为|设为|换成)|归到|归入)([^,，。！？]{1,32})$',
  );
  static final _rename = RegExp(
    r'(?:的?(?:名称|标题|名字)(?:改成|改为|设为|换成)|改名为)([^,，。！？]{1,32})$',
  );
  static final _generic = RegExp(
    r'^(?:(?:刚刚|刚才|上面|前面|刚查的|刚说的|说的|的|这|那|上一|一|个|条|笔|它|记录|消费|收支|交易|账单|账|一下))*$',
  );
  static final _day = RegExp(
    r'今[天日早晚]|昨[天日早晚]|前天|明天|后天|[上这本下个](?:个)?[月周年季]|[今去明]年|最近|上星期|本星期|\d+[年月日号]|[12]\d{3}[-./]|\btoday\b|\byesterday\b',
    caseSensitive: false,
  );
  static const _which = ChatRequest._({}, null, '要改哪一笔？请告诉我日期和名称。');
  static const _whichDelete = ChatRequest._({}, null, '要删哪一笔？请告诉我日期和名称。');

  // Combine only bare answers to the immediately preceding question.
  // No prior message is sent a second time. The same strict local parser
  // rejects a missing date, ambiguous name, or multiple operations.
  static ChatProposal? complete(
    String op,
    String previous,
    String answer,
    LedgerBook book,
  ) {
    if (answer.length > 64 || RegExp(r'[\r\n]|\d\s+\d').hasMatch(answer)) {
      return null;
    }
    final value = answer.replaceAll(RegExp(r'\s+'), '');
    final target = RegExp(
      '^$_datedTarget'
      r'$',
    ).hasMatch(value);
    final price = RegExp(
      '^$_draftPrice'
      r'$',
    ).hasMatch(value);
    final newAmount = _change.firstMatch(previous.replaceFirst(_tail, ''))?[1];
    final command = switch (op) {
      'delete' when target => '删除$value',
      'edit' when target && newAmount != null => '把$value改成$newAmount元',
      'add' when price => '$previous$value',
      _ => null,
    };
    if (command == null) return null;
    final proposal = localChangeDraft(command, book);
    return proposal?._op == op ? proposal : null;
  }

  static ChatRequest? resolve(
    String question,
    String op,
    ChatReadSession? session,
  ) {
    if (op == 'add' || _day.hasMatch(question)) return null;
    final remove = op == 'delete';
    final command = question
        .replaceAll(RegExp(r'\s+'), '')
        .replaceFirst(_tail, '')
        .replaceFirst(_lead, '');
    final budget = remove ? null : _budget.firstMatch(command);
    final category = remove ? null : _category.firstMatch(command);
    final rename = remove ? null : _rename.firstMatch(command);
    final hit = remove
        ? _remove.firstMatch(command)
        : category ?? rename ?? budget ?? _change.firstMatch(command);
    if (hit == null) return null;
    final raw = command.replaceRange(hit.start, hit.end, '');
    final generic = _generic.hasMatch(raw);
    final subject = generic
        ? ''
        : raw
              .replaceFirst(RegExp(r'^(?:这笔|那笔|之前的|刚才的|上面的|那份|这份|的)'), '')
              .replaceFirst(RegExp(r'(?:的|这笔|那笔|那条|这条|账单|记录|消费|交易|费用)+$'), '');
    final missing = remove ? _whichDelete : _which;
    if (session == null || session.stale || session.targets.isEmpty) {
      return missing;
    }
    final book = session.book;
    final price = RegExp(r'^(\d+(?:\.\d{1,8})?)(元|块钱?)?$').firstMatch(subject);
    // The service can reorder rows in prose. Never guess "the second one".
    final ordinal = RegExp(r'^第[零一二两三四五六七八九十0-9]+[条笔个]$').hasMatch(subject);
    final pool = generic ? session.targets : session.resultRows;
    final matches = pool.where((e) {
      if (generic || ordinal) return true;
      if (price != null) {
        return (price[2] == null || e.unit == 'CNY') &&
            e.raw == parseUnits(price[1]!, places(e.unit));
      }
      return subject.isNotEmpty && _matchesTerm(book, e, subject.toLowerCase());
    }).toList();
    if (matches.isEmpty || (ordinal && matches.length == 1)) return missing;
    if (matches.length > 20) {
      return const ChatRequest._({}, null, '匹配超过 20 笔，请再说一下日期或名称。');
    }
    final edits = PostingEdits(book);
    if (matches.any(
      (e) =>
          !identical(book.records[e.id], e) || e.isRefund || !edits.eligible(e),
    )) {
      return const ChatRequest._({}, null, '有记录关联了其他账目，请打开原记录核对。');
    }
    final amount =
        remove || budget != null || category != null || rename != null
        ? null
        : hit[1]!;
    final exclude = budget == null
        ? null
        : !const {'计入预算', '算入预算'}.contains(budget[1]);
    if (exclude == true && matches.any((e) => e.income)) {
      return const ChatRequest._({}, null, '收入不计入支出预算。');
    }
    if (amount != null &&
        matches.any(
          (e) =>
              (parseUnits(amount, places(e.unit)) ?? 0) <= 0 ||
              (e.unit != 'CNY' && RegExp('[元块¥￥]').hasMatch(hit[0]!)),
        )) {
      return const ChatRequest._({}, null, '请核对原币种和新金额。');
    }
    final days = matches.map((e) => e.day);
    final proposal = ChatProposal._(
      op,
      DaySpan(days.reduce(math.min), days.reduce(math.max)),
      generic || ordinal
          ? (matches.length == 1 ? matches.single.title : '相关记录')
          : subject,
      rename?[1],
      amount,
      null,
      null,
      category?[1],
      exclude,
      List.unmodifiable(matches),
    );
    return ChatRequest._(const {}, null, null, proposal: proposal);
  }
}

extension _PreparePosting on OnlineServices {
  Future<ChatRequest> _planChange(
    String text,
    String op,
    LedgerBook book,
    bool Function() permitted,
    ChatReadSession? session,
  ) async {
    final linked = _FollowUp.resolve(text, op, session);
    if (linked != null) return linked;
    final revision = book.revision, destination = assistant;
    final when = ChatFocus.explicitDay(text, book, session?.focus?.period);
    final prompt = _ChatPrompts.change(op);
    bool valid() =>
        permitted() &&
        book.revision == revision &&
        canPropose &&
        assistant == destination;
    ChatProposal? model;
    try {
      final reply = await _complete(
        {'问题': text},
        prompt,
        valid,
        functions: providerId == 'deepseek' && this.model != 'deepseek-reasoner'
            ? LedgerFunctions.changes(op)
            : const [],
      );
      model = ChatRequest.parse(reply, book, review: true).proposal;
    } on SecretInPrompt {
      rethrow;
    } on ServiceCancelled {
      rethrow;
    } on ServiceFailure {
      // An unavailable provider or an invalid tool response is never a
      // source of defaults. A complete command may still be parsed locally.
    }
    if (!valid()) throw const ServiceCancelled();
    final fallback = localChangeDraft(text, book);
    if (fallback != null &&
        fallback._op == op &&
        (when == null || fallback.span == when)) {
      return ChatRequest._(const {}, null, null, proposal: fallback);
    }
    if (model != null &&
        model._op == op &&
        _consistent(text, model, when, book)) {
      return ChatRequest._(const {}, null, null, proposal: model);
    }
    return ChatRequest._(const {}, null, switch (op) {
      'delete' => '要删哪一笔？请告诉我日期和名称。',
      'edit' => '请告诉我哪天的哪一笔，以及想改成什么。',
      _ => '请告诉我收支名称和金额。',
    });
  }

  // A service may suggest a structured draft but may not invent a price,
  // payee, currency, budget treatment or second operation.
  bool _consistent(
    String question,
    ChatProposal change,
    DaySpan? when,
    LedgerBook book,
  ) {
    final q = question.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    if (when != null && when != change.span) return false;
    if (when == null && !_FollowUp._day.hasMatch(question)) {
      if (!change.add || change.span != const DaySpan(0, 0)) return false;
    }
    bool named(String v) {
      final term = v.toLowerCase().replaceAll(RegExp(r'\s+'), '');
      return q.contains(term) || _mealAliases(term).any(q.contains);
    }

    if (change.match != null && !named(change.match!)) return false;
    if (change.title != null && !named(change.title!)) return false;
    if (change.category != null && !change.add && !named(change.category!)) {
      return false;
    }
    final excludes = RegExp(r'排除|不计(?:入)?预算|exclude').hasMatch(q);
    final includes = !excludes && RegExp(r'计入预算|算入预算').hasMatch(q);
    if (excludes && change.exclude != true ||
        includes && change.exclude != false ||
        !excludes && !includes && change.exclude != null) {
      return false;
    }
    if (change.add) {
      if (RegExp(r'工资|收入|奖金|收款|赚了|salary|income').hasMatch(q) &&
          change.income != true) {
        return false;
      }
      if (RegExp(r'支出|花了|消费|付款|expense').hasMatch(q) &&
          change.income != false) {
        return false;
      }
    }
    final supplied = change.amount;
    if (supplied == null) {
      return !RegExp(r'(?:改|调|换|设)(?:一下)?(?:成为|成|为|到)[¥￥]?\d').hasMatch(q);
    }
    final codes = currencies.entries
        .where(
          (e) =>
              q.contains(e.value.toLowerCase()) ||
              RegExp('(?<![a-z])${e.key.toLowerCase()}(?![a-z])').hasMatch(q),
        )
        .map((e) => e.key)
        .toSet();
    if (q.contains('美金') || q.contains('美刀') || q.contains(r'$')) {
      codes.add('USD');
    }
    if (codes.isEmpty && RegExp(r'元|块|[¥￥]').hasMatch(q)) codes.add('CNY');
    if (codes.length > 1) return false;
    final unit = codes.firstOrNull;
    if (change.add && (change.unit ?? book.base) != (unit ?? book.base)) {
      return false;
    }
    if (!change.add && change.unit != null && change.unit != unit) return false;

    final value = q
        .replaceAll(
          RegExp(
            r'(?:\d{4}年)?\d{1,2}月(?:\d{1,2}[号日])?|\d{4}[-./]\d{1,2}[-./]\d{1,2}|\d{1,2}[号日]|\d{1,2}[:：]\d{2}',
          ),
          '',
        )
        .split(RegExp(r'(?:改|调|换|设)(?:一下)?(?:成为|成|为|到)'))
        .last;
    final numbers = RegExp(r'\d+(?:\.\d+)?').allMatches(value);
    if (numbers.length == 1 && !RegExp(r'[块元][零一二三四五六七八九]').hasMatch(value)) {
      final raw = numbers.single[0]!;
      int decimals(String s) => s.contains('.') ? s.split('.').last.length : 0;
      final scale = math.max(decimals(raw), decimals(supplied));
      final expected = parseUnits(raw, scale);
      if (expected != null) return expected == parseUnits(supplied, scale);
    }
    if (unit != null && unit != 'CNY') return false;
    try {
      final input = IntakeDraft.parse(book, value);
      return !input.incomplete &&
          !input.approximate &&
          input.amount == parseAmount(supplied);
    } on FormatException {
      return false;
    }
  }
}
