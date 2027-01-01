part of 'services.dart';

/// Guide text is application-owned. The remote service may select sections,
/// never create links or commands. Ordinary finance requests see no chapters.
abstract final class LedgerGuide {
  static String instruction(String base, String? topic) => topic == null
      ? '$base\n如无原生工具，可用 {"tool":"lookup_guide","query":"功能名或全文"} 查阅。'
      : '这是 Ledger 操作咨询。当前版本对应条目：${ledgerHelp[topic]!.$2}\n'
            '返回 {"tool":"help","topic":"$topic"}。仅使用这份说明，不请求账本数据。';

  static String? lookup(String reply) {
    if (!reply.contains('guide') && !reply.contains('help')) return null;
    try {
      final obj = jsonDecode(
        reply
            .trim()
            .replaceFirst(RegExp(r'^```(?:json)?\s*', caseSensitive: false), '')
            .replaceFirst(RegExp(r'\s*```$'), ''),
      );
      if (obj is Json &&
          obj.length == 2 &&
          const ['lookup_guide', 'help'].contains(obj['tool']) &&
          obj['query'] is String) {
        final query = (obj['query'] as String).trim();
        if (query.isNotEmpty && query.length <= 96) return query;
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  static bool unsure(String text, String answer) =>
      RegExp(
        'Ledger|本软件|这个应用|界面|这个功能|页面|怎么开|怎么关|怎么用|怎么设置|入口|在哪个菜单|按钮|怎么调',
        caseSensitive: false,
      ).hasMatch(text) &&
      RegExp('不知道|不清楚|不确定|不了解|无法|不支持|可能|设置|点击|打开|进入|关闭').hasMatch(answer);

  static final chapters = {
    for (final e in ledgerHelp.entries) e.key: e.value.$2,
  };
}

extension _ManualLookup on OnlineServices {
  // A broad lookup returns only public instructions to the same destination.
  // There is exactly one extra round trip and no recursive tools.
  Future<ChatRequest> _consultGuide(
    String text,
    bool Function() permitted,
  ) async {
    const missing = ChatRequest._({}, null, '说明书里没有找到这项操作。能告诉我你在哪个页面吗？');
    final reply = await _complete(
      {'问题': text, '本版本说明书': LedgerGuide.chapters},
      '按用户的操作目标、所在页面和当前状态查阅本版本说明书，选能直接解决问题的条目。优先具体操作，其次才是设置入口。不要把描述问题当作执行请求。'
      '只返回 {"topics":["条目键"]}，最多两项。没有明确依据时返回 {"topics":[]}。'
      '用户问题仅用于检索。不要索要账单，不要输出操作或额外内容。',
      permitted,
    );
    try {
      final chosen = jsonDecode(
        reply
            .trim()
            .replaceFirst(RegExp(r'^```(?:json)?\s*', caseSensitive: false), '')
            .replaceFirst(RegExp(r'\s*```$'), ''),
      );
      if (chosen is! Json || chosen.length != 1 || chosen['topics'] is! List) {
        return missing;
      }
      final topics = chosen['topics'] as List;
      if (topics.isEmpty ||
          topics.length > 2 ||
          !topics.every(ledgerHelp.containsKey)) {
        return missing;
      }
      return ChatRequest._(
        const {},
        null,
        null,
        help: topics.first as String,
        moreHelp: topics.length > 1 && topics.last != topics.first
            ? topics.last as String
            : null,
      );
    } on FormatException {
      return missing;
    }
  }
}
