part of 'services.dart';

// One decision gates tool discovery, the permission hint, the local
// fallback and the operation returned by the model. A request can be
// explicit about the action while still needing a target from this thread.
enum _PostIntent { add, edit, delete, capability }

final _notACommand = RegExp(
  r'不要|不用|不必|不想|不许|不需要|不允许|不再?(?:删|改|记|编辑|添加|新增|移除)|'
  r'(?:^|[^类])别\s*(?:再|先)?(?:把|将|帮|给|记|删|改|编辑|添加|新增|移除|动)|没(?:有)?(?:让|叫|要求)|'
  r'禁止|取消|撤销|误删|删错|恢复|如果|假如|假设|比如|例如|举例|'
  r'怎么|如何|怎样|哪里|在哪|教程|步骤|方法|入口|为什么|是否已|有没有|多少|几笔|'
  r'已经|已被|被删|已删除|删除后|删除过|删除的|之前删|刚才删|^(?:我|你)(?:删|改|记)了|'
  r'\b(?:do not|don.t|never|how|why|where|if|undo|cancel|did you)\b',
);
final _otherObject = RegExp(
  r'账本(?!里|中)|账户|账号|卡面|银行卡|卡组织|余额|额度|图标|设置|汇率|主题|语言|'
  r'提醒|订阅|周期账单|计划|转账|退款|借款|欠款|还款|报销|草稿|常用商家|'
  r'对话|聊天|历史记录|备份|修改需批准|小组件|模型|提示词|文件|联系人|消息|'
  r'缓存|照片|图片|密码|密钥|授权|语音|快捷记账|自动记账|随手记|'
  r'饼图|环形图|柱状图|折线图|直方图|表格|图表|报告|视图|'
  r'(?:改|换|调)(?:成|为)\s*(?:查看|只看|明细|汇总|今天|昨天|前天|'
  r'[上这本下]个?[周月季年]|[今去明]年|(?:最近|近)?\d+(?:[年月日号天]|[-/]\d))|'
  r'(?:删除|删掉|新增|添加|编辑|修改)(?:一个|这个|那个)?(?:分类|类别|商家|标签)|'
  r'(?:月|周|总|分类|修改|调整|设置|新增|删除)预算|预算(?:改|调|设)|'
  r'\b(?:account|settings|subscription|transfer|refund|conversation|backup|api)\b',
);
final _postAbility = RegExp(
  r'你能|你可以|能否|(?:可以|能).*[吗么]|支持|权限|会不会|能不能|可不可以|\bcan you\b',
);
final _postTarget = RegExp(
  r'这笔|那笔|上一[笔条]|刚才|昨天|今天|前天|昨日|今日|\d+|'
  r'帮我|替我|给我|帮忙|把|改成|改为|调成|调为|早餐|午餐|晚餐|早饭|午饭|晚饭|'
  r'\b(?:this|that|last|today|yesterday)\b',
);
final _removePost = RegExp(r'删|移除|\b(?:delete|remove)\b');
final _addPost = RegExp(
  r'记一笔|记个|记下|入账|补记|新增|添加|增加一笔|(?:帮我|给我|替我)记|'
  r'^(?:请)?记账|\b(?:add|log|record)\b',
);
final _editPost = RegExp(
  r'修改|编辑|改名为|归入|改账|更改|改[成为到下]|改一下|调整|调[成为]|换成|挪到|归到|移到|'
  r'(?:金额|价格)设[成为]|(?:把|将|帮我|给我|替我).{0,48}改|'
  r'\b(?:edit|modify|change|update)\b',
);
final _budgetPost = RegExp(
  r'排除预算|不计(?:入)?预算|(?:计入|算入)预算|(?:从|在)预算(?:中|里)?排除|'
  r'把.+排除|\bexclude\b',
);
final _multiplePosts = RegExp(
  r'批量|全部|所有|(?:^|[^第])(?:[两二三四五六七八九十]|[2-9]|\d{2,})笔|'
  r'记一笔[\s\S]*记一笔|(?:删|改|记|添加|新增).{1,80}(?:然后|并且|同时|再)(?:帮我)?(?:删|改|记|添加|新增)',
);

_PostIntent? _postIntent(String text) {
  final q = text.trim().toLowerCase();
  if (q.isEmpty || _notACommand.hasMatch(q) || _otherObject.hasMatch(q)) {
    return null;
  }
  final remove = _removePost.hasMatch(q);
  final add = _addPost.hasMatch(q);
  final edit = _editPost.hasMatch(q);
  final budget = _budgetPost.hasMatch(q);
  if (_postAbility.hasMatch(q) &&
      !_postTarget.hasMatch(q) &&
      (remove || add || edit || q.contains('记账'))) {
    return _PostIntent.capability;
  }
  // One ordinary posting per review. A budget flag can qualify an add.
  if (_multiplePosts.hasMatch(q) ||
      remove && (edit || add || budget) ||
      add && edit) {
    return null;
  }
  if (remove) return _PostIntent.delete;
  if (add) return _PostIntent.add;
  if (edit || budget) return _PostIntent.edit;
  return null;
}

String? requestedPost(String q) {
  final intent = _postIntent(q);
  return intent == _PostIntent.capability ? null : intent?.name;
}

bool asksToPost(String q) => requestedPost(q) != null;
bool asksToDelete(String q) => requestedPost(q) == 'delete';
bool asksAboutChanges(String q) => _postIntent(q) == _PostIntent.capability;
bool explicitPost(String q) => asksToPost(q);

bool needsAgent(String q) =>
    explicitPost(q) || RegExp(r'分析一下|做个分析|帮我分析|优化建议|开销建议|预测一下').hasMatch(q);

enum ChatField {
  summary('期间收支'),
  categories('分类支出'),
  budget('预算'),
  assets('资产与负债'),
  details('收支明细'),
  recurring('周期账单'),
  memory('历史问答');

  const ChatField(this.title);
  final String title;
  bool get dated => this != assets && this != memory;
}

class ChatRequest {
  const ChatRequest._(
    this.fields,
    this.period,
    this.answer, {
    this.chart,
    this.proposal,
    this.help,
    this.moreHelp,
  });
  final ChartQuery? chart;
  final ChatProposal? proposal;
  final String? help, moreHelp;
  final Set<ChatField> fields;
  final DaySpan? period;
  final String? answer;

  static ChatRequest parse(
    String reply,
    LedgerBook book, {
    bool review = false,
  }) {
    const failure = ServiceFailure('未能确认查询范围');
    final clean = reply
        .trim()
        .replaceFirst(RegExp(r'^```(?:json)?\s*', caseSensitive: false), '')
        .replaceFirst(RegExp(r'\s*```$'), '');
    final dynamic data;
    try {
      data = jsonDecode(clean);
    } on FormatException {
      throw failure;
    }
    if (data is! Json) throw failure;
    if (data.length == 1 && data['answer'] is String) {
      final answer = (data['answer'] as String).trim();
      if (answer.isEmpty) throw failure;
      return ChatRequest._(const {}, null, answer);
    }
    if (data.containsKey('tool')) {
      switch (data['tool']) {
        case 'lookup_guide':
        case 'help':
          if (data.length == 2 && data['query'] is String) {
            final query = (data['query'] as String).trim();
            if (query.isEmpty || query.length > 96) throw failure;
            final key = searchLedgerHelp(query);
            return key == null
                ? const ChatRequest._({}, null, '说明书里没有找到这项操作。能告诉我你在哪个页面吗？')
                : ChatRequest._(const {}, null, null, help: key);
          }
          final topic = data['topic'];
          if (data.length != 2 ||
              topic is! String ||
              !ledgerHelp.containsKey(topic)) {
            throw failure;
          }
          return ChatRequest._(const {}, null, null, help: topic);
        case 'chart':
          final query = _requestedChart(data, book);
          return ChatRequest._(const {}, query.span, null, chart: query);
        case 'prepare':
          if (!review) throw const ServiceFailure('当前账本只读');
          return ChatRequest._(
            const {},
            null,
            null,
            proposal: ChatProposal.parse(data, book),
          );
        default:
          throw failure;
      }
    }
    final raw = data['fields'];
    if (data.keys.any((k) => k != 'fields' && k != 'period') ||
        raw is! List ||
        raw.isEmpty ||
        raw.length > ChatField.values.length) {
      throw failure;
    }
    final fields = {
      for (final item in ChatField.values)
        if (raw.contains(item.name)) item,
    };
    if (fields.length != raw.length) throw failure;
    return ChatRequest._(
      Set.unmodifiable(fields),
      readPeriod(data['period'], book, fields),
      null,
    );
  }

  static DaySpan? readPeriod(
    Object? value,
    LedgerBook book, [
    Set<ChatField> fields = const {ChatField.summary},
  ]) {
    const failure = ServiceFailure('未能确认查询范围');
    DaySpan? period;
    if (fields.any((f) => f.dated)) {
      period = switch (value) {
        'today' => const DaySpan(0, 0),
        'yesterday' => const DaySpan(-1, -1),
        'this_week' => book.rangeFor(Period.week),
        'last_week' => book.rangeFor(Period.week, shift: -1),
        'this_month' =>
          fields.contains(ChatField.budget)
              ? BudgetCycle.month.span(book, 0)
              : book.statement(0),
        'last_month' =>
          fields.contains(ChatField.budget)
              ? Period.month.at(0, shift: -1)
              : book.statement(0, shift: -1),
        'this_quarter' => Period.quarter.at(0),
        'last_quarter' => Period.quarter.at(0, shift: -1),
        'this_year' => Period.year.at(0),
        'last_year' => Period.year.at(0, shift: -1),
        'last_7_days' => Period.seven.at(0),
        'last_30_days' => Period.thirty.at(0),
        'last_90_days' => Period.ninety.at(0),
        {'start': final String start, 'end': final String end}
            when (value as Map).length == 2 =>
          checkedDates(start, end),
        _ => null,
      };
      if (period == null ||
          period.length > 3660 ||
          period.start < firstDay ||
          period.end > lastDay) {
        throw failure;
      }
    }
    return period;
  }

  static DaySpan? checkedDates(String start, String end) {
    final a = parseDate(start), b = parseDate(end);
    if (a == null || b == null || a > b) return null;
    return DaySpan(a, b);
  }

  // Each field owns everything it can disclose, including the date range.
  Map<ChatField, Json> sections(
    LedgerBook book,
    String text,
    DaySpan? span,
    SpendingIndex stats,
    List<String> history, {
    ChatDetails? details,
  }) {
    final result = <ChatField, Json>{};
    for (final field in fields) {
      if (field == ChatField.memory) {
        if (history.isNotEmpty) result[field] = {'此前在线问答': history};
        continue;
      }
      if (field.dated && span == null) continue;
      if (field == ChatField.budget && span != null) {
        final cycle = BudgetCycle.values
            .where((c) => c.span(book, span.start) == span)
            .firstOrNull;
        final index = stats.budgetOnly.forBook(book);
        final prices = index.coverage(span, flow: Flow.expense);
        result[field] = {
          if (cycle != null && cycle.limit(book) > 0)
            '预算': book.showTotal(cycle.limit(book)),
          '计入预算的支出': prices.describe(book.displayUnits(index.sum(span, 0))),
        };
        continue;
      }
      if (field == ChatField.recurring && span != null) {
        if (span.length > 366) {
          throw const ServiceFailure('周期账单请按一年以内查询');
        }
        final paid = stats
            .rows(span)
            .where((e) => !e.planned && e.occurrence.isNotEmpty);
        final due = book.upcoming(span.start, span.end);
        final paidCount = paid.length;
        final count = paidCount + due.length;
        final rows = [
          for (final e in paid.take(300))
            '${stamp(dateAt(e.day))} · ${e.title} · ${e.amount(false)} · ${e.transfer
                ? "已转"
                : e.income
                ? "已收"
                : "已扣"}',
          for (final e in due.take(math.max(0, 300 - paidCount)))
            '${stamp(dateAt(e.day))} · ${e.title} · ${e.amount(false)} · ${e.category}',
        ];
        result[field] = {
          '周期账单（共$count笔${count > 300 ? "，仅显示前300笔" : ""}）': rows,
        };
        continue;
      }
      if (field == ChatField.details && span != null) {
        final data = details ?? ChatDetails.select(book, text, stats, span);
        result[field] = {
          '${data.subject.isEmpty ? '收支明细' : data.subject} · ${data.label}':
              data.rows,
        };
        continue;
      }
      final section =
          promptPreview(
              book,
              text,
              requested: span ?? const DaySpan(0, 0),
              cached: stats,
              summary: field == ChatField.summary,
              categories: field == ChatField.categories,
              finances: field == ChatField.assets,
            )
            ..remove('问题')
            ..remove('期间')
            ..remove('预算');
      result[field] = section;
    }
    return result;
  }
}
