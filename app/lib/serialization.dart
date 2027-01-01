part of 'book.dart';

String _str(Json j, String k, {int max = 160, String? or}) {
  final v = j.containsKey(k) ? j[k] : or;
  if (v is! String || v.length > max) throw FormatException('字段 $k 无效');
  return v;
}

int _number(Json j, String k, {int min = 0, int max = maxUnits, int? or}) {
  final v = j.containsKey(k) ? j[k] : or;
  if (v is! int || v < min || v > max) throw FormatException('数值 $k 无效');
  return v;
}

List<Json> _list(Json o, String k, {int limit = 5000}) {
  final a = o[k];
  if (a is! List || a.length > limit) throw FormatException('列表 $k 无效');
  return a.cast<Json>();
}

final _reserved = RegExp(r'[:@\x00-\x1f\x7f]');
bool _validId(String id) =>
    id.isNotEmpty &&
    id.length <= 64 &&
    id.trim() == id &&
    !_reserved.hasMatch(id);
int _civil(String s) {
  final day = parseDate(s);
  if (day == null || stamp(dateAt(day)) != s) {
    throw const FormatException('日期无效');
  }
  return day;
}

void _quoteTime(String s) {
  if (s.isEmpty) return; // Legacy offline quotes may have no observation time.
  if (s.length < 10 || DateTime.tryParse(s) == null) {
    throw const FormatException('报价日期无效');
  }
  _civil(s.substring(0, 10));
}

String _key(Json j, {String field = 'id'}) {
  final s = _str(j, field, max: 64);
  if (!_validId(s)) {
    throw const FormatException('标识符无效');
  }
  return s;
}

String _code(Json j, String field) {
  final s = _str(j, field);
  if (!currencies.containsKey(s)) throw const FormatException('未知币种');
  return s;
}

Json encodeEntry(
  Entry e, {
  Map<int, String>? dates,
  Map<BookedRates, int>? rates,
}) => {
  'id': e.id,
  'date':
      dates?.putIfAbsent(e.day, () => stamp(dateAt(e.day))) ??
      stamp(dateAt(e.day)),
  'time': e.time,
  'title': e.title,
  'fen': e.fen,
  if (e.exactCny != null) 'exactCny': e.exactCny!._encoded,
  if (rates != null && rates.isNotEmpty) 'booked': rates[e.bookedRates],
  if (e.exactReceived != null) 'exactReceived': e.exactReceived!._encoded,
  if (e.dealRate != null) 'dealRate': e.dealRate!.json,
  if (e.settleCny) 'settleCny': true,
  if (e.billPrice case final price?)
    'billPrice': {'unit': price.unit, 'raw': price.raw},
  'flow': e.flow.name,
  'kind': e.kind.name,
  'category': e.categoryId,
  if (e.excludeBudget) 'excludeBudget': true,
  'subtype': e.subtype,
  'account': e.account,
  'unit': e.unit,
  'original': e.raw,
  if (e.unit != 'CNY' && e.fen == 0 && e.quoted != null) 'quoted': e.quoted,
  if (e.note.isNotEmpty) 'note': e.note,
  if (e.transfer) ...{
    'to': e.to,
    'received': e.received,
    'targetUnit': e.targetUnit,
  },
  if (e.planned) ...{
    'intent': e.intent.name,
    'cycle': e.repeat.name,
    if (e.everyDays > 0) 'everyDays': e.everyDays,
    'paused': e.paused,
    'auto': e.auto,
    'remind': e.remind,
    'lead': e.reminderLead,
    'limit': e.limit,
  },
  if (e.occurrence.isNotEmpty) 'occurrence': e.occurrence,
  if (e.link.isNotEmpty) 'link': e.link,
  if (e.incomeLabels case final prior?)
    'priorIncome': {
      'title': prior.title,
      'kind': prior.kind.name,
      'category': prior.category,
      'subtype': prior.subtype,
      'excluded': prior.excluded,
    },
};
Entry decodeEntry(
  Json j, {
  Map<String, int>? dates,
  List<BookedRates>? historical,
}) {
  if (j.containsKey('booked') != (historical != null)) {
    throw const FormatException('历史报价引用缺失或版本不符');
  }
  final prices = j['booked'] == null
      ? null
      : historical![_number(j, 'booked', max: historical.length - 1)];
  final civil = _str(j, 'date');
  final date = dates?.putIfAbsent(civil, () => _civil(civil)) ?? _civil(civil);
  final flow = Flow.values.byName(_str(j, 'flow'));
  final unit = _code(j, 'unit');
  final raw = _number(j, 'original', min: -maxUnits);
  final fen = _number(j, 'fen', min: -maxUnits * 100, max: maxUnits * 100);
  if (unit == 'CNY' && raw != fen) throw const FormatException('金额与原币不一致');
  if (flow == Flow.adjustment
      ? raw > 0 && fen < 0 || raw < 0 && fen > 0
      : fen < 0 && !_str(j, 'link', or: '').startsWith('refund:')) {
    throw const FormatException('金额方向无效');
  }
  if (j.containsKey('quoted') &&
      (j['quoted'] is! bool || unit == 'CNY' || fen != 0)) {
    throw const FormatException('报价状态无效');
  }
  final planned = flow == Flow.planned;
  final intent = planned ? Flow.values.byName(_str(j, 'intent')) : flow;
  final transfer = intent == Flow.transfer;
  if ([
        'to',
        'received',
        'targetUnit',
      ].any((k) => j.containsKey(k) != transfer) ||
      !planned &&
          [
            'intent',
            'cycle',
            'everyDays',
            'paused',
            'auto',
            'remind',
            'lead',
            'limit',
          ].any(j.containsKey) ||
      planned && j.containsKey('occurrence')) {
    throw const FormatException('记录类型与字段不符');
  }
  final prior = j['priorIncome'];
  if (j.containsKey('priorIncome') && prior is! Json) {
    throw const FormatException('原收入信息无效');
  }
  final billPrice = j['billPrice'];
  if (j.containsKey('billPrice') && billPrice is! Json ||
      j.containsKey('settleCny') && j['settleCny'] is! bool) {
    throw const FormatException('账单结算信息无效');
  }
  final result = Entry(
    date,
    _str(j, 'time'),
    _str(j, 'title'),
    fen,
    Kind.values.byName(_str(j, 'kind')),
    id: _key(j),
    flow: flow,
    account: _str(j, 'account'),
    unit: unit,
    nativeAmount: raw,
    bookedRates: prices,
    exactCny: _readExact(j, 'exactCny', fen),
    dealRate: j.containsKey('dealRate') ? DealRate.read(j['dealRate']) : null,
    settleCny: j['settleCny'] == true,
    billPrice: billPrice is Json
        ? (
            unit: _code(billPrice, 'unit'),
            raw: _number(billPrice, 'raw', min: 1),
          )
        : null,
    exactReceived: _readExact(
      j,
      'exactReceived',
      transfer ? _number(j, 'received', min: 1) : 0,
    ),
    // Legacy zero-fen rows predate the quote-presence bit. A quote added
    // today cannot retrospectively establish yesterday's conversion.
    quoted: j['quoted'] as bool? ?? (unit != 'CNY' && fen == 0 ? false : null),
    categoryId: _str(j, 'category'),
    excludeBudget: j['excludeBudget'] as bool? ?? false,
    subtype: _str(j, 'subtype'),
    note: _str(j, 'note', max: 1024, or: ''),
    to: _str(j, 'to', or: ''),
    targetUnit: j.containsKey('targetUnit') ? _code(j, 'targetUnit') : 'CNY',
    intoAmount: j.containsKey('received')
        ? _number(j, 'received', min: 1)
        : null,
    plannedFlow: planned ? intent : Flow.expense,
    repeat: planned ? Repeat.values.byName(_str(j, 'cycle')) : Repeat.once,
    everyDays: j.containsKey('everyDays')
        ? _number(j, 'everyDays', min: 1, max: 9999)
        : 0,
    limit: _number(j, 'limit', max: 9999, or: 0),
    paused: (j['paused'] ?? false) as bool,
    remind: (j['remind'] ?? false) as bool,
    reminderLead: _number(j, 'lead', max: 31, or: 0),
    auto: (j['auto'] ?? false) as bool,
    occurrence: _str(j, 'occurrence', or: ''),
    link: _str(j, 'link', or: ''),
    incomeLabels: prior is Json
        ? (
            title: _str(prior, 'title', max: 140),
            kind: Kind.values.byName(_str(prior, 'kind')),
            category: _str(prior, 'category'),
            subtype: _str(prior, 'subtype'),
            excluded: prior['excluded'] as bool,
          )
        : null,
  );
  _validatePrecision(result);
  return result;
}

// Local price overrides and portable books use the same precision and
// validation. The cache contains a non-manual price to restore later.
Json encodeQuote(Quote q) => {
  'micros': q.micros,
  if (q.exactMicros != null) 'exactMicros': q.exactMicros!._encoded,
  'date': q.date,
  'from': q.from,
  'manual': q.manual,
};

Quote decodeQuote(Json item) {
  final when = _str(item, 'date');
  _quoteTime(when);
  final micros = _number(item, 'micros', min: 1);
  final manual = item['manual'];
  if (manual is! bool) throw const FormatException('报价类型无效');
  return Quote(
    micros,
    when,
    _str(item, 'from'),
    manual: manual,
    exactMicros: _readExact(item, 'exactMicros', micros),
  );
}

// Legacy readers silently discard unknown v1 fields on save. Only promote
// books with actual historical prices. Each reference is local to this
// export, so edits and deletions never leave dangling or unused snapshots.
void encodePostings(
  Json header,
  Iterable<Entry> rows, {
  Map<int, String>? dates,
}) {
  final ids = <BookedRates, int>{};
  for (final e in rows) {
    final price = e.bookedRates;
    if (price != null) ids.putIfAbsent(price, () => ids.length);
  }
  if (ids.isNotEmpty) {
    header['version'] = 2;
    header['bookedRates'] = [
      for (final prices in ids.keys)
        <String, dynamic>{
          for (final e in prices._prices.entries)
            e.key: e.value.exactMicros == null
                ? e.value.micros
                : {
                    'micros': e.value.micros,
                    'exact': e.value.exactMicros!._encoded,
                  },
        },
    ];
  }
  header['entries'] = [
    for (final e in rows) encodeEntry(e, dates: dates, rates: ids),
  ];
}

List<BookedRates> _readBookedRates(Json j) {
  final result = <BookedRates>[];
  final seen = <BookedRates>{};
  for (final table in _list(j, 'bookedRates', limit: 150000)) {
    if (table.isEmpty || table.length > currencies.length) {
      throw const FormatException('历史报价数量无效');
    }
    final prices = <String, Quote>{};
    for (final row in table.entries) {
      final raw = row.value;
      if (raw is int) {
        prices[row.key] = Quote(raw, '', '历史');
      } else if (raw is Json && raw.length == 2 && raw.containsKey('exact')) {
        final micros = _number(raw, 'micros', min: 1);
        prices[row.key] = Quote(
          micros,
          '',
          '历史',
          exactMicros: _readExact(raw, 'exact', micros),
        );
      } else {
        throw const FormatException('历史报价格式无效');
      }
    }
    final snapshot = BookedRates(prices);
    if (!seen.add(snapshot)) throw const FormatException('历史报价重复');
    result.add(snapshot);
  }
  if (result.isEmpty) throw const FormatException('历史报价缺失');
  return result;
}

// The storage writer captures mutable account/category state first and sends
// immutable entries to a worker. Keeping the key order stable makes snapshots
// directly comparable with a synchronous export, including older backups.
Json encodeBook(LedgerBook b, {bool deferRecords = false}) {
  final result = _bookHeader(b, deferRecords: deferRecords);
  if (!deferRecords) encodePostings(result, b.records.values);
  return result;
}

Json _bookHeader(LedgerBook b, {required bool deferRecords}) => {
  'format': 'ledger.book',
  'version': 1,
  'recordCount': b.records.length,
  'planCount': b.plans.length,
  'next': b.next,
  'demo': b.demo,
  'budget': b.budget,
  'weekly': b.weekBudget,
  'weekStart': b.weekStart,
  'statementDay': b.statementDay,
  'base': b.base,
  'caps': Map<String, int>.of(b.caps),
  if (b._importRefs.isNotEmpty)
    'importRefs': {
      for (final r in b._importRefs.entries)
        if (b.records.containsKey(r.value)) r.key: r.value,
    },
  if (b.merchantRules.isNotEmpty)
    'merchantRules': Map<String, String>.of(b.merchantRules),
  'merchants': Map<String, String>.of(b.merchants),
  if (b.shops.isNotEmpty) 'merchantShortcuts': b.shops.encode(b),
  if (b.titleMarks.isNotEmpty)
    'titleMarks': Map<String, String>.of(b.titleMarks),
  'rates': [
    for (final r in b.rates.entries) {'unit': r.key, ...encodeQuote(r.value)},
  ],
  'accounts': [
    for (final a in b.accounts)
      {
        'id': a.id,
        'name': a.name,
        'opening': a.opening,
        if (a.exactOpening != null) 'exactOpening': a.exactOpening!._encoded,
        'type': a.type.name,
        'unit': a.unit,
        'tail': a.tail,
        'style': a.style,
        'icon': a.icon,
        if (a.emblem.isNotEmpty) 'emblem': a.emblem,
        if (a.cardImage.isNotEmpty) 'cardImage': a.cardImage,
        if (a.bank != null) 'bank': a.bank,
        if (a.network != CardNetwork.none) 'network': a.network.name,
        'track': a.track,
        'included': a.included,
        'archived': a.archived,
        'note': a.note,
        'limit': a.limit,
        'dueDay': a.dueDay,
        if (a.principal > 0) 'principal': a.principal,
        if (a.origin.isNotEmpty) 'origin': a.origin,
      },
  ],
  'categories': [
    for (final c in b.categories)
      {
        'id': c.id,
        'name': c.name,
        'parent': c.parent,
        'icon': c.icon.name,
        'income': c.income,
        'hidden': c.hidden,
        'color': c.color,
        'symbol': c.symbol,
        if (c.emblem.isNotEmpty) 'emblem': c.emblem,
      },
  ],
  'entries': <Json>[],
  'plans': [
    if (!deferRecords)
      for (final e in b.plans.values) encodeEntry(e),
  ],
  'skipped': b.pausedAuto.toList(),
  'autoHolds': b.autoHolds.toList(),
  'templates': [
    for (final t in b.templates)
      {
        'active': t.active,
        if (t.askAccount && t.entry.account.isEmpty) 'askAccount': true,
        'entry': encodeEntry(t.entry),
        // A user-selected merchant belongs to this template. Copy no
        // other local preferences, especially credentials or drafts.
        if (b.options['quick.shop.${t.entry.id}'] case final String shop)
          'shop': shop,
      },
  ],
};

// Decoding is detached from the live book. Normalize type, enum and range
// errors so a malformed file can never reach the replacement path.
LedgerBook decodeBook(Json j) {
  try {
    return _decodeBook(j);
  } on TypeError {
    throw const FormatException('备份字段类型无效');
  } on ArgumentError {
    throw const FormatException('备份选项无效');
  } on StateError {
    throw const FormatException('备份引用无效');
  }
}

// Local snapshots already contain typed immutable entries. Validate the same
// references and bounds as an external file without reparsing thousands of
// ISO dates, building redundant indexes, or trusting mutable ledger maps.
void validateBookSnapshot(Json header, Entries entries, Entries plans) {
  _decodeBook(header, typedRows: entries, typedPlans: plans);
}

LedgerBook _decodeBook(Json j, {Entries? typedRows, Entries? typedPlans}) {
  if (j['format'] != 'ledger.book' ||
      j['version'] is! int ||
      (j['version'] != 1 && j['version'] != 2) ||
      j.containsKey('bookedRates') != (j['version'] == 2)) {
    throw const FormatException('不支持的备份版本');
  }
  final snapshots = j['version'] == 2 ? _readBookedRates(j) : null;
  final referenced = <BookedRates>{};
  final b = LedgerBook.blank(demo: j['demo'] as bool)
    ..next = _number(j, 'next', min: 1)
    ..budget = _number(j, 'budget')
    ..weekBudget = _number(j, 'weekly')
    ..base = _code(j, 'base')
    ..weekStart = _number(j, 'weekStart', min: 1, max: 7)
    ..statementDay = _number(j, 'statementDay', min: 1, max: 31);
  for (final item in _list(j, 'rates', limit: 80)) {
    final code = _code(item, 'unit');
    if (code == 'CNY' || b.rates.containsKey(code)) {
      throw const FormatException('报价重复');
    }
    b.rates[code] = decodeQuote(item);
  }
  if (b.rate(b.base) == null) throw const FormatException('缺少本位币报价');
  final names = <String>{};
  for (final a in _list(j, 'accounts', limit: 500)) {
    final id = _key(a);
    if (b.card(id) != null) throw const FormatException('重复的账户编号');
    final name = _str(a, 'name', max: 48);
    if (name.trim().isEmpty || !names.add(name.trim())) {
      throw const FormatException('账户名为空或重复');
    }
    if (a.containsKey('origin')) {
      _civil(_str(a, 'origin'));
    }
    final emblem = _str(a, 'emblem', max: 160000, or: '');
    b.validateEmblem(emblem);
    final cardImage = _str(a, 'cardImage', max: 512000, or: '');
    b.validateCardImage(cardImage);
    final scheme = _str(a, 'network', max: 32, or: 'none');
    final network = CardNetwork.values
        .where((v) => v.name == scheme)
        .firstOrNull;
    if (network == null) throw const FormatException('无效的卡组织');
    final opening = _number(a, 'opening', min: -maxUnits);
    b.accounts.add(
      Account(
        id,
        name,
        opening,
        exactOpening: _readExact(a, 'exactOpening', opening, opening: true),
        unit: _code(a, 'unit'),
        type: AccountType.values.byName(_str(a, 'type')),
        tail: _str(a, 'tail', max: 4),
        style: _number(a, 'style', max: 64),
        icon: _number(a, 'icon', max: 64),
        emblem: emblem,
        cardImage: cardImage,
        bank: a.containsKey('bank') ? _str(a, 'bank', max: 48).trim() : null,
        network: network,
        track: a['track'] as bool,
        included: a['included'] as bool,
        archived: a['archived'] as bool,
        note: _str(a, 'note', max: 500),
        limit: _number(a, 'limit'),
        dueDay: _number(a, 'dueDay', max: 31),
        principal: _number(a, 'principal', or: 0),
        origin: _str(a, 'origin', or: ''),
      ),
    );
  }
  b.categories.clear();
  for (final c in _list(j, 'categories', limit: 1500)) {
    final id = _key(c);
    if (b.category(id) != null) throw const FormatException('重复的分类');
    final emblem = _str(c, 'emblem', max: 160000, or: '');
    if (emblem.isNotEmpty) b.validateCategoryArt(emblem);
    b.categories.add(
      Category(
        id,
        _str(c, 'name', max: 48),
        Kind.values.byName(_str(c, 'icon')),
        parent: _str(c, 'parent'),
        income: c['income'] as bool,
        hidden: c['hidden'] as bool,
        color: _number(c, 'color', min: -1, max: 64),
        symbol: _number(c, 'symbol', max: 128),
        emblem: emblem,
      ),
    );
  }
  if (b.categories.isEmpty) {
    throw const FormatException('缺少分类');
  }
  for (final c in b.categories) {
    if (c.name.trim().isEmpty ||
        c.parent.isNotEmpty &&
            (b.category(c.parent)?.parent != '' ||
                b.category(c.parent)?.income != c.income)) {
      throw const FormatException('分类关系不完整');
    }
  }
  for (final cap in (j['caps'] as Json).entries) {
    final cat = b.category(cap.key);
    if (cat == null || cat.income || cat.parent.isNotEmpty) {
      throw const FormatException('缺少预算分类');
    }
    b.caps[cap.key] = _number(j['caps'] as Json, cap.key);
  }
  if (j.containsKey('titleMarks')) {
    final marks = j['titleMarks'];
    if (marks is! Json || marks.length > 512) {
      throw const FormatException('商户图标无效');
    }
    for (final e in marks.entries) {
      b.setTitleMark(e.key, _str(marks, e.key, max: 160000));
    }
  }
  if (j.containsKey('merchantShortcuts')) {
    b.shops.restore(b, j['merchantShortcuts']);
  }
  if (j.containsKey('merchantRules')) {
    for (final item in (j['merchantRules'] as Json).entries) {
      final rule = item.value;
      if (item.key.trim().isEmpty ||
          item.key.length > 140 ||
          rule is! String ||
          (rule != MerchantMemory.off &&
              rule != MerchantMemory.ambiguous &&
              b.category(rule)?.income != false)) {
        throw const FormatException('商家分类无效');
      }
      b.merchantRules[item.key] = rule;
    }
  }
  for (final e in (j['merchants'] as Json).entries) {
    if (e.key.trim().isEmpty ||
        e.key.length > 140 ||
        e.value is! String ||
        b.category(e.value) == null) {
      throw const FormatException('商户无效');
    }
    b.merchants[e.key] = e.value;
  }

  // Do not repeatedly sort the same date bucket when importing many rows
  // (e.g. a monthly statement with a common posting date).
  const totalLimit = 0x3fffffffffffffff;
  int total = 0;
  void addToTotal(int value) {
    final n = value.abs();
    if (n < 0 || n > totalLimit - total) {
      throw const FormatException('合计金额超出范围');
    }
    total += n;
  }

  for (final a in b.accounts) {
    addToTotal(a.opening);
  }
  final calendar = <String, int>{};
  for (final planned in [false, true]) {
    final limit = planned ? 2000 : 150000;
    final staged = planned ? typedPlans : typedRows;
    if (staged != null && staged.length > limit) {
      throw const FormatException('条目过多');
    }
    final rows =
        staged ??
        _list(j, planned ? 'plans' : 'entries', limit: limit).map(
          (v) => decodeEntry(
            v,
            dates: calendar,
            historical: planned ? null : snapshots,
          ),
        );
    for (final e in rows) {
      if (snapshots != null && e.bookedRates != null) {
        referenced.add(e.bookedRates!);
      }
      if (e.planned != planned) {
        throw const FormatException('账目类型无效');
      }
      if (e.id.isEmpty) throw const FormatException('记录编号为空');
      b.validate(e, historical: true);
      addToTotal(e.fen);
      addToTotal(e.raw);
      if (e.transfer) {
        addToTotal(e.received);
      }
      if (planned) {
        b.plans[e.id] = e;
      } else {
        final posted = b._freezeQuote(e);
        b.records[e.id] = posted;
        b._indexRefund(posted);
        if (typedRows == null) (b._days[e.day] ??= []).add(posted);
        if (e.occurrence.isNotEmpty) {
          b.linked[e.occurrence] = e.id;
        }
      }
    }
  }
  if (snapshots != null && snapshots.length != referenced.length) {
    throw const FormatException('有未使用的历史报价');
  }
  if (j.containsKey('recordCount') &&
          _number(j, 'recordCount') != b.records.length ||
      j.containsKey('planCount') && _number(j, 'planCount') != b.plans.length) {
    throw const FormatException('备份笔数不符');
  }
  for (final rows in b._days.values) {
    rows.sort(compareEntries);
  }
  void readMarks(String field, Set<String> target) {
    final values = (j[field] as List).cast<String>();
    if (values.length > 150000) {
      throw const FormatException('期次数量超出范围');
    }
    for (final key in values) {
      _occurrence(key, b);
      b._historicalPlans.add(key.split('@').first);
      if (!target.add(key) || b.linked.containsKey(key)) {
        throw const FormatException('期次状态冲突');
      }
    }
  }

  if (j.containsKey('autoHolds')) readMarks('autoHolds', b.autoHolds);
  readMarks('skipped', b.pausedAuto);
  final fees = <String>{};
  for (final e in b.records.values.followedBy(b.plans.values)) {
    if (e.occurrence.isNotEmpty) {
      _occurrence(e.occurrence, b);
      b._historicalPlans.add(e.occurrence.split('@').first);
    }
    if (e.link.isNotEmpty) {
      _checkLink(e, b, fees);
    }
  }
  if (j.containsKey('importRefs')) {
    final pattern = RegExp(r'^[a-f0-9]{64}-[1-9][0-9]{0,4}$');
    for (final r in (j['importRefs'] as Json).entries) {
      if (!pattern.hasMatch(r.key) || !b.records.containsKey(r.value)) {
        throw const FormatException('导入来源无效');
      }
      b.linkImport(r.key, r.value as String);
    }
  }
  for (final key in b._refunds.keys) {
    if (b.refunded(key) > b.records[key]!.raw) {
      throw const FormatException('累计退款超过原单金额');
    }
  }
  final templateIds = <String>{};
  for (final item in _list(j, 'templates')) {
    final e = decodeEntry(item['entry'] as Json);
    b.validate(e, historical: true);
    if (!e.counts ||
        !templateIds.add(e.id) ||
        e.link.isNotEmpty ||
        e.occurrence.isNotEmpty) {
      throw const FormatException('模板无效');
    }
    final ask = item['askAccount'] ?? false;
    if (ask is! bool || (ask && e.account.isNotEmpty)) {
      throw const FormatException('随手记账户设置无效');
    }
    b.templates.add(
      QuickItem(e, active: item['active'] as bool, askAccount: ask),
    );
    if (item.containsKey('shop')) {
      b.options['quick.shop.${e.id}'] = _str(item, 'shop', max: 140);
    }
  }
  b.touch();
  // Historical receipts keep the conversion that was saved at posting.
  if (!b.canValue()) throw const FormatException('合计金额超出范围');
  return b;
}

// A plan may have been deleted or rescheduled. Its settled receipts must
// survive, but an occurrence may never identify an unrelated transaction.
void _occurrence(String key, LedgerBook b) {
  final pair = key.split('@');
  if (pair.length != 2 ||
      !_validId(pair.first) ||
      b.records.containsKey(pair.first)) {
    throw const FormatException('期次编号无效');
  }
  _civil(pair.last);
}

void _checkLink(
  Entry e,
  LedgerBook b,
  Set<String> fees, {
  Map<String, Entry>? pending,
}) {
  final v = e.link.split(':');
  if (v.length < 2 || v.length > 3 || !_validId(v[1])) {
    throw const FormatException('关联编号无效');
  }
  if (e.isRefund) {
    final source = pending?[v[1]] ?? b.records[v[1]];
    if (source == null ||
        !b.ordinaryPurchase(source) ||
        v.length != 2 ||
        e.raw >= 0 ||
        e.unit != 'CNY' ||
        e.flow != Flow.expense ||
        e.occurrence.isNotEmpty ||
        e.categoryId != source.categoryId ||
        e.excludeBudget != source.excludeBudget ||
        e.day < source.day ||
        e.title != source.title ||
        e.kind != source.kind ||
        e.subtype != source.subtype ||
        e.billPrice != null ||
        b.card(e.account)?.type.receivableOrDebt == true) {
      throw const FormatException('退款与原单不符');
    }
    return;
  }
  if (v.first == 'fee') {
    final paired = pending?[v[1]] ?? b.records[v[1]];
    if (v.length != 2 ||
        paired == null ||
        paired.planned ||
        !paired.transfer ||
        e.flow != Flow.expense ||
        e.day != paired.day ||
        e.time != paired.time ||
        e.unit != paired.unit ||
        e.account !=
            (paired.settlementId != null &&
                    b.card(paired.settlementId!)?.type.claim == true
                ? paired.to
                : paired.account) ||
        !fees.add(v[1]) ||
        e.occurrence.isNotEmpty) {
      throw const FormatException('费用与转账不匹配');
    }
    return;
  }
  final account = b.card(v[1]);
  if (account == null ||
      !e.transfer ||
      !e.involves(account.id) ||
      e.targetUnit != e.unit) {
    throw const FormatException('往来账户不匹配');
  }
  switch (v.first) {
    case 'advance':
    case 'lend':
      if (v.length == 3 && v.first == 'advance') {
        // The expense can have been edited, fully allocated, or deleted.
        // This hint never authorizes an automatic change to that row.
        _readAdvanceOrigin(v.last, e);
      }
      if (e.planned ||
          (v.length != 2 && v.first != 'advance') ||
          (e.occurrence.isNotEmpty && v.first != 'advance') ||
          !account.type.receivableOrDebt ||
          (v.first == 'advance' && account.type != AccountType.advance) ||
          account.type.claim != (e.to == account.id)) {
        throw const FormatException('借款或垫付无效');
      }
    case 'settle':
      if (!(account.type.claim || account.type.debtLike) ||
          account.type.claim != (e.account == account.id)) {
        throw const FormatException('还款方向无效');
      }
      if (v.length == 3) {
        final last = int.tryParse(v[2]);
        if (last == null || last <= 0 || last > maxUnits) {
          throw const FormatException('尾款无效');
        }
      }
      // A confirmed instalment can carry its original tail metadata.
      if (e.planned &&
          (v.length != 3 ||
              e.limit < 1 ||
              e.limit > 600 ||
              (e.repeat != Repeat.monthly &&
                  !(e.repeat == Repeat.once && e.limit == 1)))) {
        throw const FormatException('还款期数无效');
      }
    default:
      throw const FormatException('关联类型无效');
  }
}
