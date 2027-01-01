part of 'services.dart';

/// A saved message only participates in the thread and endpoint the user
/// sent it to. Legacy messages and local answers have no destination stamp.
String conversationScope(OnlineServices service, {String? modelId}) {
  final a = service.assistant;
  if (modelId == null) return a.consent;
  return (
    providerId: a.providerId,
    title: a.title,
    root: a.root,
    model: modelId,
  ).consent;
}

// Display history is separated from permission to include a turn in a prompt.
// A local answer offered in an online conversation stays visible there but
// never receives an audience stamp. Old books store only source / audience.
class ChatArchive {
  ChatArchive(Iterable<Json> records) {
    for (final row in records) {
      final online = isOnline(row);
      final id = row['conversation'];
      // Older local queries shared one conversation. Give each a stable
      // identity for browsing without changing the user's stored records.
      final single = !online && row['online'] == null;
      _rows.add(
        single || id is! String
            ? {
                ...row,
                'online': online,
                'conversation': single ? 'local:legacy:${_rows.length}' : '',
              }
            : row,
      );
    }
  }
  final _rows = <Json>[];
  static bool isOnline(Json row) {
    final explicit = row['online'];
    if (explicit is bool) return explicit;
    final source = row['source'];
    return row['audience'] != null ||
        source is String && source.isNotEmpty && source != '本机';
  }

  Iterable<Json> inMode(bool online) =>
      _rows.where((row) => isOnline(row) == online);

  void clear({bool? online}) {
    _rows.removeWhere((row) => online == null || isOnline(row) == online);
  }

  void add(Json row) {
    final online = isOnline(row);
    _rows.add(row);
    var excess = inMode(online).length - 100;
    if (excess > 0) {
      _rows.removeWhere((item) {
        if (excess <= 0 || isOnline(item) != online) return false;
        excess--;
        return true;
      });
    }
  }

  List<Json> snapshot() => List<Json>.of(_rows);
}

List<String> conversationTurns(
  Iterable<Json> rows,
  String thread,
  String scope,
) {
  String excerpt(String s, int limit) {
    final chars = s.runes.take(limit + 1).toList();
    return chars.length > limit
        ? '${String.fromCharCodes(chars.take(limit))}…'
        : s;
  }

  final candidates = rows
      .where(
        (e) =>
            ChatArchive.isOnline(e) &&
            e['conversation'] == thread &&
            e['audience'] == scope &&
            e['ask'] is String &&
            e['reply'] is String &&
            !resemblesApiKey(e['ask']) &&
            !resemblesApiKey(e['reply']),
      )
      .toList();
  return [
    for (final e in candidates.skip(math.max(0, candidates.length - 10)))
      '问 · ${excerpt(e['ask'], 200)}\n答 · ${excerpt(e['reply'], 440)}',
  ];
}

List<String> _mealAliases(String? meal) => switch (meal) {
  '早餐' || '早饭' => const ['早餐', '早饭'],
  '午餐' || '午饭' => const ['午餐', '午饭'],
  '晚餐' || '晚饭' => const ['晚餐', '晚饭'],
  '夜宵' => const ['夜宵'],
  _ => const <String>[],
};

const detailLimits = [25, 100, 300];
const maxChatDetails = 500;

/// Resolve subjects locally, never let a model supply a new search term.
/// Only the selected rows are materialised for transmission.
class ChatDetails {
  const ChatDetails(
    this.rows,
    this.count,
    this.subject, {
    this.notes = false,
    this.entries = const [],
    this.accounts = false,
  });
  // Kept in RAM for resolving follow-ups. Only rows go into the payload.
  final List<Entry> entries;
  final bool notes, accounts;
  final List<String> rows;
  final int count;
  final String subject;

  String get title => switch ((accounts, notes)) {
    (true, true) => '明细、账户与备注',
    (true, false) => '明细与账户',
    (false, true) => '明细与备注',
    _ => '收支明细',
  };
  String get label => [
    '共 $count 笔',
    if (count > rows.length) '仅最近 ${rows.length} 笔',
  ].join(' · ');

  static ChatDetails select(
    LedgerBook book,
    String question,
    SpendingIndex stats,
    DaySpan span, {
    int limit = 25,
  }) {
    final s = question.toLowerCase();
    final (account, cat) = book.questionTargets(s);
    final shop = book.questionMerchant(s, account, cat);
    final subject = [
      if (account != null) account.name,
      if (shop.isNotEmpty) shop else if (cat != null) cat.name,
    ].join(' · ');
    final cap = limit >= 1 && limit <= maxChatDetails ? limit : 25;
    final meal = RegExp('早[饭餐]|午[饭餐]|晚[饭餐]|夜宵').firstMatch(s)?[0];
    final aliases = _mealAliases(meal);
    // A title such as 早餐 may also be the name of a newly created
    // subcategory. Older entries still belong to its parent 餐饮.
    bool matches(Entry e) {
      if (account != null && e.account != account.id) return false;
      if (aliases.isNotEmpty && (shop.isEmpty || aliases.contains(shop))) {
        return aliases.any(
          (word) =>
              e.title.contains(word) ||
              book.labelOf(e).contains(word) ||
              e.subtype.contains(word) ||
              e.note.contains(word),
        );
      }
      return book.matchesSubject(e, account, cat, shop);
    }

    final includeNote = RegExp('备注|写了|吃了|买了|具体内容|什么店|哪家').hasMatch(question);
    final includeAccount = RegExp('账户|银行卡|用的什么|哪张卡|支付方式|怎么付')
        .hasMatch(question);
    var notes = false;
    final rows = <String>[];
    final entries = <Entry>[];
    int count = 0;
    for (final e in stats.rows(span)) {
      if (!e.counts || !matches(e)) continue;
      count++;
      if (rows.length < cap) {
        entries.add(e);
        final hasNote = includeNote && e.note.trim().isNotEmpty;
        notes |= hasNote;
        rows.add(
          [
            '${stamp(dateAt(e.day))} ${e.time}',
            book.labelOf(e),
            e.title,
            e.amount(false),
            if (includeAccount) ?book.card(e.account)?.name,
            if (hasNote) '备注：${String.fromCharCodes(e.note.runes.take(160))}',
          ].join(' · '),
        );
      }
    }
    return ChatDetails(
      rows,
      count,
      subject.isEmpty ? meal ?? '' : subject,
      notes: notes,
      entries: List.unmodifiable(entries),
      accounts: includeAccount,
    );
  }
}

List<String> sharedRows(
  LedgerBook book,
  String question,
  SpendingIndex stats, {
  DaySpan? requested,
}) {
  final span = requested ?? book.questionPeriodIfValid(question);
  return span == null
      ? const []
      : ChatDetails.select(book, question, stats, span).rows;
}
