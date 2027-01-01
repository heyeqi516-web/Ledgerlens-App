part of 'services.dart';

/// Resolve follow-ups on the phone. Never hand unapproved prior messages,
/// merchants, amounts or record IDs to the planning request.
class ChatFocus {
  const ChatFocus(this.period, this.query, {this.fields = const {}});
  final DaySpan period;
  final String query;
  final Set<ChatField> fields;

  static final _date = RegExp(
    r'今天|今日|昨天|昨日|前天|明天|后天|今[早晚]|昨[早晚]|[本这上下](?:个)?(?:月|周|星期|季|年度)|[今去明]年|(?:最近|近|过去)\s*\d+\s*天|\d+月|\d{4}[-./]\d|today|yesterday|this (?:month|week|year)|last (?:week|month|year)',
    caseSensitive: false,
  );
  static final _detail = RegExp(
    r'买了?(?:啥|什么|哪些)|吃了?(?:啥|什么|哪些)|花在哪|都花|花了些|哪几笔|哪一笔|每一笔|明细|具体消费|消费记录|哪家|哪儿买|备注|what did i (?:buy|eat)',
    caseSensitive: false,
  );
  static final _meal = RegExp(r'早[饭餐]|午[饭餐]|晚[饭餐]|夜宵');
  static final _repeat = RegExp(
    r'周期账单|代扣|待扣|已扣|自动扣款|有哪些订阅|订阅.*(多少钱|哪些|到期|扣)|recurring bills',
    caseSensitive: false,
  );
  static final _guide = RegExp('怎么设置|怎么添加|怎么删除|如何|入口|教程|在哪里|在哪儿|开启|关闭|能不能');
  static final _pointer = RegExp(
    r'这[个些笔]|那[个些笔]|上[一面]笔|刚才|同一|其中|上一条|它的|还有呢|具体呢|详细点|^(?:那|还有|再看|只看)|呢[？?]?$',
  );

  static final _history = RegExp(
    r'聊天|对话|问答|历史记录|问过|说过|回复|回答|你说|上次|上(一)?轮|(?:刚才|之前|前面|刚刚).{0,8}[问说提]|history|conversation|previous (?:answer|message)|you said|i asked',
    caseSensitive: false,
  );
  static final _categories = RegExp(
    r'分类|类别|占比|构成|分布|排名|排行|去向|花在哪|categor|breakdown|by type',
    caseSensitive: false,
  );
  static final _total = RegExp(
    r'多少|总[共计额]|合计|一共|支出|收入|收支|花销|消费|how much|spend|spent|income|total',
    caseSensitive: false,
  );
  // A complete, unfiltered day-total request never needs transaction
  // titles or account data even if the model asks for them.
  static final _dayTotal = RegExp(
    r'^(?:那|那么|只看|帮我看看|看一下|看看)?(?:今天|昨天|前天|那天|当天|(?:\d+月)?\d+[日号])'
    r'(?:我|的|一共|总共|总计|合计|实际)*(?:收支|支出|消费|花|收入|开销|结余)(?:了|是|有)?(?:多少|多少钱|几块钱)?(?:呢|啊|呀)?[？?。]?$',
  );
  static final _ordinal = RegExp(
    r'(?<!\d)(\d{1,3})(?:[号日](?!店|楼|线|门|馆|站|前|后|内)|(?:st|nd|rd|th)\b)',
    caseSensitive: false,
  );
  static final _shortDate = RegExp(
    r'^(?:那(?:么)?|再看|只看|看看|换成|whatabout|howabout|and)?(?:the)?'
    r'(?:\d{1,3}(?:日|号|st|nd|rd|th)?|(?:\d{4}年)?\d+月(?:\d+[日号]?)?|'
    r'\d{4}[-./]\d+[-./]\d+|\d{1,2}/\d{1,2}|[本这上下]个?月(?:\d+[日号])?|'
    r'今天|今日|昨天|昨日|前天|上周|本周|这周|today|yesterday|(?:this|last)(?:month|week))'
    r'(?:呢|的呢|吧)?[?？。]?$',
  );
  static const _months = 'jan feb mar apr may jun jul aug sep oct nov dec';
  static const _monthNames =
      r'jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|jun(?:e)?|jul(?:y)?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?';
  static const _dayNumber = r'(\d{1,2})(?:st|nd|rd|th)?';
  static final _namedDate = RegExp(
    '\\b(?:($_monthNames)\\.?\\s+$_dayNumber|$_dayNumber\\s+(?:of\\s+)?($_monthNames))'
    r'\b(?:,?\s+(\d{4})\b)?',
  );

  static String _compact(String text) => text
      .toLowerCase()
      .replaceAllMapped(_namedDate, (m) {
        final name = (m[1] ?? m[4]!).substring(0, 3);
        final month = _months.split(' ').indexOf(name) + 1;
        final year = m[5] == null ? '' : '${m[5]}年';
        return '$year$month月${m[2] ?? m[3]}日';
      })
      .replaceAll(RegExp(r'\s+'), '');

  static bool _dateOnly(String text) => _shortDate.hasMatch(_compact(text));

  /// Resolve the day inside the *approved* range. A custom payday can put
  /// the 25th in either of two months. An ambiguous date must not fall back
  /// to sending the entire original range.
  static DaySpan _day(int day, DaySpan? previous) {
    final start = previous == null ? today : dateAt(previous.start);
    final end = previous == null ? today : dateAt(previous.end);
    final months = (end.year - start.year) * 12 + end.month - start.month;
    int? match;
    for (var i = 0; i <= months; i++) {
      final date = DateTime(start.year, start.month + i, day);
      if (date.day != day) continue;
      final offset = dayOffset(date);
      if (months != 0 && !previous!.contains(offset)) continue;
      if (match != null) throw const ServiceFailure('请注明查询月份');
      match = offset;
    }
    if (match == null) throw const ServiceFailure('请核对查询日期');
    return DaySpan(match, match);
  }

  /// A date-only question can repeat one approved task without sending
  /// earlier chat turns or accepting unrelated fields added by the planner.
  static ChatField? _repeatField(ChatFocus previous) {
    final approved = previous.fields;
    if (_categories.hasMatch(previous.query) &&
        approved.contains(ChatField.categories)) {
      return ChatField.categories;
    }
    for (final field in const [
      ChatField.summary,
      ChatField.categories,
      ChatField.details,
      ChatField.budget,
      ChatField.recurring,
    ]) {
      if (approved.contains(field)) return field;
    }
    return null;
  }

  static bool follows(String q) =>
      !_date.hasMatch(q) &&
      (_pointer.hasMatch(q) ||
          _meal.hasMatch(q) ||
          _detail.hasMatch(q) ||
          RegExp(r'几点|哪个账户|什么时间|买的啥|支付方式|付给谁|什么店').hasMatch(q));

  /// A short follow-up like 几点 can reuse a previous subject locally. Never
  /// forward the old question itself or carry over note/account flags.
  static String filter(String text, ChatFocus? previous, LedgerBook book) {
    if (previous == null) return text;
    final repeatSubject =
        _dateOnly(text) && _repeatField(previous) == ChatField.details;
    if (!repeatSubject &&
        (!follows(text) ||
            _meal.hasMatch(text) ||
            !RegExp('几点|哪个账户|哪张卡|支付方式|哪家|那笔|这笔|备注|什么店|什么时间|具体呢|付给谁|哪儿买')
                .hasMatch(text))) {
      return text;
    }
    final (account, category) = book.questionTargets(text);
    if (account != null ||
        category != null ||
        book.questionMerchant(text, account, category).isNotEmpty) {
      return text;
    }
    final old = previous.query;
    final (card, cat) = book.questionTargets(old);
    final shop = book.questionMerchant(old, card, cat);
    final subject =
        _meal.firstMatch(old)?[0] ?? (shop.isNotEmpty ? shop : cat?.name);
    return [if (card != null) card.name, ?subject, text].join(' ');
  }

  /// Only a date already sent to this destination may disambiguate a new
  /// question. If the user changed the dates in the sheet, those win.
  static DaySpan? explicitDay(String q, LedgerBook book, [DaySpan? previous]) {
    final text = _compact(q)
        .replaceAll('昨日', '昨天')
        .replaceAll('今日', '今天')
        .replaceAll('昨晚', '昨天晚上')
        .replaceAll('昨早', '昨天早上')
        .replaceAll('今晚', '今天晚上')
        .replaceAll('今早', '今天早上');
    final canonical = text.replaceAllMapped(
      RegExp(r'(?<![\d/])(\d{1,2})/(\d{1,2})(?![\d/])'),
      (m) => '${m[1]}月${m[2]}日',
    );
    if (RegExp(r'\d+月|\d{4}[-./]\d+[-./]\d+').hasMatch(canonical)) {
      // A day may be immediately followed by a subject ("12月25早餐").
      // A price ("12月25元") or a transaction count is not a day.
      const endOfDay = r'(?![\d.日号月元块角毛分万千笔次折%点:：]|美元|日元|港币|人民币|usd|cny)';
      var dated = canonical
          .replaceAllMapped(
            RegExp(r'(\d+月\d{1,2})' + endOfDay),
            (m) => '${m[1]}日',
          )
          .replaceAllMapped(
            RegExp(r'(\d+月\d{1,2}[日号][至到~～—–-]\d{1,2})' + endOfDay),
            (m) => '${m[1]}日',
          );
      final month = RegExp(r'(?<!\d)(\d{1,2})月').allMatches(dated);
      if (month.length == 1 && !RegExp(r'\d年|\d{4}[-./]').hasMatch(dated)) {
        final value = int.parse(month.single[1]!);
        // A January follow-up to a December statement may be asking about
        // the previous calendar year. Never override an explicit year.
        final candidates = <int>{};
        if (previous != null) {
          for (final offset in [previous.start, previous.end]) {
            final edge = dateAt(offset);
            if (edge.month == value) candidates.add(edge.year);
          }
        }
        var year = candidates.length == 1 ? candidates.single : today.year;
        if (dated.contains('去年')) year = today.year - 1;
        if (dated.contains('明年')) year = today.year + 1;
        if (dated.contains('今年')) year = today.year;
        dated = dated.replaceFirst(month.single[0]!, '$year年$value月');
      }
      final range = book.questionPeriodIfValid(dated);
      if (range == null) throw const ServiceFailure('请核对查询日期');
      // The local search parser sorts endpoints. Never turn a short New
      // Year query into a nearly year-long disclosure by reversing them.
      final firstToken = RegExp(
        r'(?:\d{4}年)?\d{1,2}月(?:\d{1,2}[日号])?|\d{4}[-./]\d{1,2}[-./]\d{1,2}',
      ).firstMatch(dated);
      if (firstToken == null ||
          book.questionPeriodIfValid(firstToken[0]!)?.start != range.start) {
        throw const ServiceFailure('请注明起止年份，并按日期先后查询');
      }
      return range;
    }
    final days = RegExp('今天|昨天|前天|明天|后天|today|yesterday|tomorrow')
        .allMatches(text);
    if (days.length == 1 &&
        !RegExp(r'本月|上月|这周|上周|今年|至|到|过去|最近|近\d+天').hasMatch(text)) {
      return book.questionPeriodIfValid(switch (days.single[0]) {
        'today' => '今天',
        'yesterday' => '昨天',
        'tomorrow' => '明天',
        final day => day!,
      });
    }
    final month = RegExp(r'[本这上下]个?月|(?:this|last|next)month').firstMatch(text);
    final matches = _ordinal.allMatches(
      q.replaceAll(RegExp(r'(?<=\d)\s+(?=[号日])'), ''),
    );
    final shorthand = previous != null && _dateOnly(q)
        ? RegExp(r'\d+').firstMatch(text)
        : null;
    if (matches.length > 1 || RegExp(r'\d+[至到~-]\d+[日号]').hasMatch(text)) {
      throw const ServiceFailure('请注明完整起止日期');
    }
    final day = matches.firstOrNull?[1] ?? shorthand?[0];
    if (day != null) {
      final date = month == null
          ? previous
          : Period.month.at(0, shift: _shift(month[0]!));
      return _day(int.parse(day), date);
    }
    return null;
  }

  static int _shift(String name) =>
      name.startsWith('上') || name.startsWith('last')
      ? -1
      : name.startsWith('下') || name.startsWith('next')
      ? 1
      : 0;

  static DaySpan? _relativePeriod(String q, LedgerBook book, bool budget) {
    final text = _compact(q);
    final period = RegExp(
      r'[本这上下]个?(?:月|周|星期)|(?:last|this|next)(?:month|week)',
    ).allMatches(text);
    if (period.length != 1) return null;
    final name = period.single[0]!, shift = _shift(name);
    if (name.endsWith('月') || name.endsWith('month')) {
      return budget
          ? Period.month.at(0, shift: shift)
          : book.statement(0, shift: shift);
    }
    return book.rangeFor(Period.week, shift: shift);
  }

  static ChatRequest resolve(
    ChatRequest plan,
    LedgerBook book,
    String q,
    ChatFocus? previous,
  ) {
    if (plan.chart != null ||
        plan.help != null ||
        plan.proposal != null ||
        asksToPost(q) ||
        _guide.hasMatch(q)) {
      return plan;
    }
    final follow = previous != null && follows(q);
    final repeat = previous != null && _dateOnly(q)
        ? _repeatField(previous)
        : previous != null && _dayTotal.hasMatch(_compact(q))
        ? ChatField.summary
        : null;
    final recurring = _repeat.hasMatch(q) && !RegExp('退订|怎么|设置').hasMatch(q);
    final detail =
        _detail.hasMatch(q) ||
        _meal.hasMatch(q) ||
        follow && RegExp('几点|什么时间|哪家|哪个账户|哪张卡|支付方式|什么店|付给谁|详细|具体').hasMatch(q);
    if (plan.answer != null && !recurring && !detail && repeat == null) {
      return plan;
    }
    if (_history.hasMatch(q) &&
        plan.fields.contains(ChatField.memory) &&
        !plan.fields.any((f) => f.dated)) {
      return plan;
    }
    final next = repeat == null ? {...plan.fields} : {repeat};
    if (recurring) {
      next.add(ChatField.recurring);
      if (!RegExp('明细|所有收支|所有消费').hasMatch(q)) next.remove(ChatField.details);
    } else if (detail) {
      next.add(ChatField.details);
      if (!RegExp('总额|汇总|一共|合计|总计|总共|分类占比').hasMatch(q)) {
        next.removeAll([ChatField.categories, ChatField.summary]);
      }
    }
    if (next.isEmpty || !next.any((e) => e.dated)) return plan;
    final date =
        explicitDay(q, book, previous?.period) ??
        (previous == null
            ? null
            : _relativePeriod(q, book, next.contains(ChatField.budget)));
    final standalone = previous != null && (date != null || follow);
    if (!_history.hasMatch(q) &&
        ((recurring || detail) && !_pointer.hasMatch(q) ||
            standalone && (date != null || detail || _total.hasMatch(q)))) {
      next.remove(ChatField.memory);
    }
    if (standalone &&
        next.contains(ChatField.summary) &&
        !_categories.hasMatch(q) &&
        (_dateOnly(q) || _total.hasMatch(q))) {
      next.remove(ChatField.categories);
    }
    final span =
        date ??
        (follow ? previous.period : null) ??
        plan.period ??
        book.questionPeriodIfValid(q);
    if (span == null ||
        span.length > 3660 ||
        span.start < firstDay ||
        span.end > lastDay) {
      throw const ServiceFailure('请核对查询日期');
    }
    return ChatRequest._(Set.unmodifiable(next), span, null);
  }
}
