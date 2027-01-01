import 'dart:convert' show base64Decode, base64Encode;
import 'dart:math' as math;
import 'dart:typed_data' show ByteData;

import 'period.dart';

part 'model.dart';
part 'precision.dart';
part 'deal_rate.dart';
part 'booked_rates.dart';
part 'showcase.dart';
part 'accounts.dart';
part 'schedule.dart';
part 'liability.dart';
part 'analysis.dart';
part 'questions.dart';
part 'agent_data.dart';
part 'posting_edits.dart';
part 'payment_receipt.dart';
part 'matching.dart';
part 'intake.dart';
part 'receipt_scan.dart';
part 'refunds.dart';
part 'merchant_shelf.dart';
part 'serialization.dart';

// Amounts in the reporting ledger are integer fen. Native-currency account
// movements retain the actual smallest units and both sides of a transfer.
enum Kind {
  food('餐饮'),
  coffee('咖啡'),
  train('交通'),
  market('购物'),
  home('居家'),
  music('娱乐'),
  cloud('订阅'),
  pay('收入');

  const Kind(this.label);
  final String label;
}

enum Flow { expense, income, planned, transfer, adjustment }

final sampleDay = DateTime(2026, 12, 29);
DateTime today = sampleDay;
int _minPostingDay = firstDay;
int _maxPostingDay = lastDay;
void setBookDay(DateTime clock) {
  today = DateTime(clock.year, clock.month, clock.day);
  _minPostingDay = firstDay;
  _maxPostingDay = lastDay;
  _occurrenceDates.clear();
}

// Every active plan shares the same civil date for a given offset. Cache
// only the date text, never the plan identity or whether it was posted.
// Bound long forecasts and imports independently of their date span.
final _occurrenceDates = <int, String>{};
String _occurrenceStamp(int day) {
  final known = _occurrenceDates[day];
  if (known != null) return known;
  if (_occurrenceDates.length >= 366) _occurrenceDates.clear();
  return _occurrenceDates[day] = stamp(dateAt(day));
}

DateTime dateAt(int offset) =>
    DateTime(today.year, today.month, today.day + offset);
int dayOffset(DateTime date) => DateTime.utc(
  date.year,
  date.month,
  date.day,
).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
String week(DateTime date) => '周${'一二三四五六日'[date.weekday - 1]}';
String shortDate(DateTime date) => '${date.month}月${date.day}日';
String dayName(int index) => switch (index) {
  0 => '今天',
  -1 => '昨天',
  1 => '明天',
  _ => shortDate(dateAt(index)),
};
String two(int n) => n.toString().padLeft(2, '0');
String decimal(int fen, {bool compact = false}) {
  final n = fen.abs();
  final whole = (n ~/ 100).toString().replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (m) => '${m[1]!},',
  );
  return compact && n % 100 == 0 ? whole : '$whole.${two(n % 100)}';
}

int? parseAmount(String s) {
  if (!RegExp(r'^\d{1,9}(\.\d{1,2})?$').hasMatch(s.trim())) return null;
  final parts = s.trim().split('.');
  return int.parse(parts.first) * 100 +
      (parts.length == 2 ? int.parse(parts.last.padRight(2, '0')) : 0);
}

final _entryClock = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');

class LedgerBook {
  factory LedgerBook.showcase({bool extended = false}) =>
      buildShowcase(extended: extended);
  LedgerBook.blank({this.demo = false});
  LedgerBook() : demo = true {
    budget = 800000;
    accounts.addAll([
      Account(
        '银行卡',
        '银行卡',
        450000,
        type: AccountType.bank,
        tail: '6286',
        style: 0,
        icon: 0,
      ),
      Account('微信钱包', '微信钱包', 275000, style: 1, icon: 1),
      Account(
        '交通卡',
        '交通卡',
        29800,
        type: AccountType.transit,
        tail: '0427',
        style: 2,
        icon: 2,
      ),
    ]);
    templates.addAll([
      QuickItem(const Entry(0, '08:00', '早餐', 1200, Kind.food, id: 'food-1')),
      QuickItem(
        const Entry(0, '10:00', '咖啡', 1850, Kind.coffee, id: 'coffee-1'),
      ),
      QuickItem(
        const Entry(
          0,
          '08:00',
          '地铁',
          600,
          Kind.train,
          id: 'train-1',
          account: '交通卡',
        ),
      ),
    ]);

    for (final e in const [
      Entry(0, '12:20', '小满食堂', 4200, Kind.food),
      Entry(0, '09:12', '独立咖啡馆', 1850, Kind.coffee, account: '银行卡'),
      Entry(0, '08:36', '地铁', 600, Kind.train, account: '交通卡'),
      Entry(-1, '20:10', '水电费', 15800, Kind.home, account: '银行卡'),
      Entry(-1, '13:10', '面馆', 2200, Kind.food),
      Entry(-1, '08:36', '地铁', 400, Kind.train, account: '交通卡'),
      Entry(
        -2,
        '10:08',
        '稿费',
        80000,
        Kind.pay,
        flow: Flow.income,
        account: '银行卡',
      ),
      Entry(
        1,
        '08:00',
        '云空间',
        2100,
        Kind.cloud,
        flow: Flow.planned,
        account: '银行卡',
      ),
      Entry(2, '10:00', '音乐会员', 1500, Kind.music, flow: Flow.planned),
      Entry(-4, '18:46', '社区超市', 9360, Kind.market),
      Entry(
        -14,
        '09:00',
        '工资',
        1200000,
        Kind.pay,
        flow: Flow.income,
        account: '银行卡',
      ),
      Entry(-27, '10:00', '房租', 300000, Kind.home, account: '银行卡'),
      Entry(-32, '16:40', '书店', 7500, Kind.market),
    ]) {
      add(e);
    }
    for (var i = 5; i <= 28; i++) {
      add(Entry(-i, '08:36', '地铁', 600, Kind.train, account: '交通卡'));
      add(
        Entry(-i, '12:20', i.isEven ? '小满食堂' : '面馆', 2500 + i * 40, Kind.food),
      );
      if (i % 3 != 0) {
        add(
          Entry(
            -i,
            '17:30',
            i.isEven ? '社区超市' : '水果店',
            4500 + i * 25,
            Kind.market,
          ),
        );
      }
    }
    final balance = 538350 - month(today).sum(Flow.expense);
    add(Entry(-8, '15:20', '生活用品', balance, Kind.home));
  }

  bool demo;
  final records = <String, Entry>{};
  final plans = <String, Entry>{};
  final _refunds = <String, List<Entry>>{};
  final linked = <String, String>{};
  final pausedAuto = <String>{};
  final autoHolds = <String>{};
  // A removed plan can leave receipts or skipped dates behind. Its
  // identifier must never be assigned to an unrelated single posting.
  final _historicalPlans = <String>{};
  final _days = <int, Entries>{};
  List<int>? _descendingDays;
  final _visibleDays = <int, Entries>{};
  final accounts = <Account>[];
  final templates = <QuickItem>[];
  final categories = starterCategories();
  final caps = <String, int>{};
  final rates = <String, Quote>{};
  BookedRates? _latestPostingRates;
  final options = <String, dynamic>{};
  final shops = MerchantShelf();
  final _importRefs = <String, String>{};
  final _importedIds = <String>{};
  bool imported(Entry row) => _importedIds.contains(row.id);
  bool seenImport(String key) => records.containsKey(_importRefs[key]);
  void linkImport(String key, String id) {
    _importRefs[key] = id;
    _importedIds.add(id);
  }

  final merchantRules = <String, String>{};
  final merchants = <String, String>{};
  final titleMarks = <String, String>{};
  Json? draft;
  String base = 'CNY';
  int budget = 0, weekBudget = 0, weekStart = 1, statementDay = 1;
  int next = 1, revision = 0;
  Entries? _ordered, _nextBills;
  Map<String, int>? _balances;
  Map<String, ExactMinor>? _balanceTails;
  Set<String>? _reconciled;
  String newId([String prefix = 'e']) {
    String value;
    do {
      value = '$prefix${next++}';
    } while (records.containsKey(value) ||
        plans.containsKey(value) ||
        _historicalPlans.contains(value) ||
        categories.any((c) => c.id == value) ||
        accounts.any((a) => a.id == value) ||
        templates.any((t) => t.entry.id == value));
    return value;
  }

  Category? category(String id) =>
      categories.where((e) => e.id == id).firstOrNull;
  String labelOf(Entry e) =>
      e.counts ? category(e.categoryId)?.name ?? e.category : e.category;
  String categoryKey(Entry e) =>
      e.categoryId.isEmpty ? e.kind.name : e.categoryId;
  void touch() {
    revision++;
    _ordered = null;
    _nextBills = null;
    _balances = null;
    _balanceTails = null;
    _reconciled = null;
    _visibleDays.clear();
  }

  // One outstanding occurrence per plan, in the same order as all.
  // Keep this independent of posted history for summary, settings and wallet.
  Entries get nextBills => _nextBills ??= List<Entry>.unmodifiable(
    <Entry>[
      for (final p in plans.values)
        if (nextDue(p) case final Entry next) next,
    ]..sort(compareEntries),
  );

  Entries get all => _ordered ??= _mergeDays();
  List<int> get _reverseDays =>
      _descendingDays ??= (_days.keys.toList()..sort((a, b) => b.compareTo(a)));

  // A save used to sort every historical posting again. Both insert and
  // decode already order the day buckets by time and ID. Copy those runs
  // intact and only merge individual rows on days shared with a due item.
  // Return a new list so an older statement cannot mutate under an open UI.
  Entries _mergeDays() {
    final due = nextBills;
    if (records.isEmpty) return due.toList();
    // The validation-only decoder intentionally omits its secondary index.
    if (_days.isEmpty) return [...records.values, ...due]..sort(compareEntries);
    final dates = _reverseDays;
    final results = List<Entry>.filled(
      records.length + due.length,
      records.values.first,
      growable: true,
    );
    var out = 0, future = 0;
    for (final day in dates) {
      final bucket = _days[day]!;
      if (bucket.isEmpty) continue;
      while (future < due.length && due[future].day > day) {
        results[out++] = due[future++];
      }
      if (future >= due.length || due[future].day < day) {
        for (final e in bucket) {
          results[out++] = e;
        }
      } else {
        for (final e in bucket) {
          while (future < due.length && compareEntries(due[future], e) < 0) {
            results[out++] = due[future++];
          }
          results[out++] = e;
        }
      }
    }
    while (future < due.length) {
      results[out++] = due[future++];
    }
    assert(out == results.length);
    return results;
  }

  Entries _newDay(int day) {
    _descendingDays = null;
    return _days[day] = <Entry>[];
  }

  // The deck needs one slot per occupied civil day, even on large imports.
  // An empty bucket can remain after removing the last entry of a day.
  Iterable<int> get postedDays =>
      _days.entries.where((row) => row.value.isNotEmpty).map((row) => row.key);

  /// Posted rows are already ordered on insert and load. Read-only callers
  /// that have their own schedule projection need not expand every plan.
  Entries postedOn(int day) => _days[day] ?? const [];

  Entries on(int day) {
    if (plans.isEmpty) return postedOn(day);
    if (_visibleDays.length > 800) _visibleDays.clear();
    return _visibleDays.putIfAbsent(
      day,
      () => [...?_days[day], ...upcoming(day, day)]..sort(compareEntries),
    );
  }

  Entries month(DateTime m) {
    final span = Period.month.at(dayOffset(m));
    return [
      for (final e in all)
        if (e.counts && span.contains(e.day)) e,
    ];
  }

  Iterable<Entry> budgetRows(
    DaySpan span, {
    String? categoryId,
    Iterable<Entry>? candidates,
  }) => (candidates ?? records.values).where((e) {
    if (!e.budgetExpense || !span.contains(e.day)) return false;
    if (categoryId == null) return true;
    final id = categoryKey(e);
    return id == categoryId || category(id)?.parent == categoryId;
  });

  int spent(DaySpan span, {String? categoryId}) =>
      preciseSum(budgetRows(span, categoryId: categoryId));

  int get monthRemaining => budget - spent(Period.month.at(0));
  int get dailyRoom =>
      math.max(0, (monthRemaining / (Period.month.at(0).end + 1)).round());
  int get unallocated => budget - caps.values.fold(0, (a, b) => a + b);
  // Resolve each boundary from the configured date, never from an already
  // shortened February. A 31st cycle must return to the 31st in March.
  int _statementStart(int year, int month) {
    final last = DateTime(year, month + 1, 0).day;
    return dayOffset(DateTime(year, month, math.min(last, statementDay)));
  }

  DaySpan _statementMonth(int year, int month) => DaySpan(
    _statementStart(year, month),
    _statementStart(year, month + 1) - 1,
  );

  DaySpan statement(int day, {int shift = 0}) {
    final d = dateAt(day);
    final before = day < _statementStart(d.year, d.month);
    return _statementMonth(d.year, d.month + shift - (before ? 1 : 0));
  }

  void validate(Entry e, {String? replacing, bool historical = false}) =>
      _validatePosting(e, replacing: replacing, historical: historical);

  void _validatePosting(
    Entry e, {
    String? replacing,
    String? inheritedCharge,
    bool historical = false,
  }) {
    _validatePrecision(e);
    if (e.incomeLabels case final prior?) {
      if (!e.isRefund ||
          prior.title.trim().isEmpty ||
          prior.title.length > 140 ||
          prior.subtype.length > 160 ||
          prior.category.isNotEmpty &&
              category(prior.category)?.income != true) {
        throw const FormatException('原收入信息无效');
      }
    }
    if (e.id.isNotEmpty &&
        (!_validId(e.id) ||
            !e.planned && _historicalPlans.contains(e.id) ||
            e.id != replacing &&
                (records.containsKey(e.id) || plans.containsKey(e.id)))) {
      throw const FormatException('无效或重复的记录编号');
    }
    if (e.day < _minPostingDay ||
        e.day > _maxPostingDay ||
        !_entryClock.hasMatch(e.time)) {
      throw const FormatException('时间不正确');
    }
    if (e.title.trim().isEmpty ||
        e.title.length > 140 ||
        e.note.length > 1024 ||
        e.link.length > 160 ||
        e.occurrence.length > 160 ||
        e.subtype.length > 160) {
      throw const FormatException('名称或备注无效');
    }
    if (e.raw > maxUnits ||
        e.raw < -maxUnits ||
        e.fen > maxUnits * 100 ||
        e.fen < -maxUnits * 100 ||
        e.received > maxUnits ||
        e.received < -maxUnits ||
        e.raw == 0 ||
        (e.unit == 'CNY' && e.raw != e.fen) ||
        (!e.correction && !e.isRefund && (e.raw < 0 || e.fen < 0)) ||
        (e.correction && e.fen != 0 && e.raw.sign != e.fen.sign)) {
      throw const FormatException('请输入有效金额');
    }
    final source = e.account.isEmpty ? null : card(e.account);
    if (e.settleCny &&
            (source?.unit != 'CNY' || source!.type.receivableOrDebt) ||
        !e.settleCny && e.account.isNotEmpty && source?.unit != e.unit ||
        !currencies.containsKey(e.unit) ||
        (!e.transfer && e.to.isNotEmpty)) {
      throw const FormatException('账户或币种无效');
    }
    final target = e.transfer ? card(e.to) : null;
    if (!historical && (source?.archived == true || target?.archived == true)) {
      final old = replacing == null
          ? null
          : records[replacing] ?? plans[replacing];
      // Archiving prevents new movements, but a note edit or a pause must
      // remain possible without changing the account's historical balance.
      if (old == null ||
          old.intent != e.intent ||
          old.planned != e.planned ||
          old.account != e.account ||
          old.to != e.to ||
          old.raw != e.raw ||
          old.received != e.received) {
        throw const FormatException('请先恢复归档账户或更换账户');
      }
    }
    if (e.transfer) {
      if (source == null ||
          target == null ||
          e.account == e.to ||
          target.unit != e.targetUnit ||
          !currencies.containsKey(e.targetUnit) ||
          e.received <= 0) {
        throw const FormatException('请选择不同的转出和转入账户');
      }
      if (e.unit == e.targetUnit && e.raw != e.received) {
        throw const FormatException('同币转账金额不一致');
      }
    }
    if (e.correction && e.account.isEmpty) {
      throw const FormatException('请先选择账户');
    }
    if (e.categoryId.isNotEmpty) {
      final cat = category(e.categoryId);
      if (cat == null ||
          !e.transfer &&
              !e.correction &&
              cat.income != (e.intent == Flow.income)) {
        throw const FormatException('分类引用无效');
      }
    }
    if (e.everyDays != 0 &&
        (!e.planned ||
            e.repeat != Repeat.daily ||
            e.everyDays < 1 ||
            e.everyDays > 9999)) {
      throw const FormatException('请填写 1 至 9999 天的间隔');
    }
    if (e.planned &&
        (e.limit < 0 ||
            e.limit > 9999 ||
            e.reminderLead < 0 ||
            e.reminderLead > 31 ||
            e.occurrence.isNotEmpty ||
            e.intent == Flow.planned ||
            e.intent == Flow.adjustment)) {
      throw const FormatException('计划设置无效');
    }
    if (e.occurrence.isNotEmpty &&
        (linked.containsKey(e.occurrence) &&
                linked[e.occurrence] != replacing &&
                linked[e.occurrence] != inheritedCharge ||
            pausedAuto.contains(e.occurrence))) {
      throw const FormatException('这一期已处理');
    }
  }

  Entry _freezeQuote(Entry e) {
    if (e.unit == 'CNY' || e.fen != 0 || e.quoted != null) return e;
    return e.copy(quoted: rate(e.unit) != null);
  }

  // Check a paired write before mutating any balance, date bucket, or link.
  // This also protects undo if a newer edit has occupied either identifier.
  void _checkBatch(
    Entries insert, {
    Entries remove = const [],
    bool historical = false,
  }) {
    final oldIds = remove.map((e) => e.id).toSet();
    final ids = <String>{};
    final occurrences = <String>{};
    int receipts = records.length, scheduled = plans.length;
    for (final e in remove) {
      // The transfer owns the fee. Its editor can replace or remove both
      // rows, but a stale child action cannot detach the charge on its own.
      if (e.link.startsWith('fee:') && !oldIds.contains(e.link.substring(4))) {
        throw const FormatException('请一并编辑转账及手续费');
      }
      if (hasRefunds(e) &&
          !insert.any((r) => r.id == e.id && compatiblePurchase(e, r))) {
        throw const FormatException('请先撤销关联退款');
      }
      if (!identical(records[e.id] ?? plans[e.id], e)) {
        throw const FormatException('原记录已更改');
      }
      if (e.planned) {
        scheduled--;
      } else {
        receipts--;
      }
    }
    for (final e in insert) {
      if (e.id.isEmpty ||
          !ids.add(e.id) ||
          e.occurrence.isNotEmpty && !occurrences.add(e.occurrence)) {
        throw const FormatException('记录编号或期次冲突');
      }
      // Moving a portion to a claim or returning it must not reopen the
      // charge. Only the exact holder removed in this batch can pass its
      // occurrence to one replacement, including a sibling reimbursement.
      String? inheritedCharge;
      if (e.occurrence.isNotEmpty && remove.isNotEmpty) {
        final prior = remove
            .where((old) => old.occurrence == e.occurrence)
            .firstOrNull;
        if (prior == null) throw const FormatException('修改记录不能变更账单期次');
        if (prior.account == e.account &&
            prior.unit == e.unit &&
            (prior.advanceId != null && e.flow == Flow.expense ||
                prior.flow == Flow.expense && e.advanceId != null ||
                prior._origin != null && prior._origin?.id == e._origin?.id)) {
          inheritedCharge = prior.id;
        }
      }
      _validatePosting(
        e,
        replacing: oldIds.contains(e.id) ? e.id : null,
        inheritedCharge: inheritedCharge,
        historical: historical,
      );
      if (e.occurrence.isNotEmpty) {
        _occurrence(e.occurrence, this);
        final plan = e.occurrence.split('@').first;
        if (insert.any((row) => !row.planned && row.id == plan)) {
          throw const FormatException('记录编号与期次冲突');
        }
      }
      if (e.planned) {
        scheduled++;
      } else {
        receipts++;
      }
    }
    // Editing or splitting a paid bill may move its marker to a sibling.
    // Only an explicit withdrawal may reopen that occurrence for posting.
    for (final old in remove) {
      if (old.occurrence.isNotEmpty && !occurrences.contains(old.occurrence)) {
        throw const FormatException('请先撤销本期入账');
      }
    }
    if (receipts > 150000 || scheduled > 2000) {
      throw const FormatException('账本条目已达上限');
    }
    if (insert.any((e) => e.link.isNotEmpty)) {
      final pending = {for (final e in insert) e.id: e};
      final fees = <String>{};
      final amounts = <String, int>{};
      for (final e in insert) {
        if (e.refundOf case final id?) {
          final total = (amounts[id] ?? refunded(id, except: oldIds)) - e.raw;
          amounts[id] = total;
          if (total > (records[id]?.raw ?? 0)) {
            throw const FormatException('超过可退金额');
          }
        }
      }
      if (insert.any((e) => e.link.startsWith('fee:'))) {
        for (final e in records.values) {
          if (e.link.startsWith('fee:') && !oldIds.contains(e.id)) {
            fees.add(e.link.substring(4));
          }
        }
      }
      for (final e in insert) {
        if (e.link.isNotEmpty) _checkLink(e, this, fees, pending: pending);
      }
    }
  }

  Entry add(Entry e, {bool captureQuote = true}) {
    if (e.id.isEmpty) e = e.copy(id: newId());
    e = captureQuote ? _pricePosting(e) : _freezeQuote(e);
    if (e.occurrence.isNotEmpty || e.link.isNotEmpty) {
      _checkBatch([e]);
    } else {
      validate(e);
      if ((e.planned ? plans.length : records.length) >=
          (e.planned ? 2000 : 150000)) {
        throw const FormatException('账本条目已达上限');
      }
    }
    return _insert(e);
  }

  Entry _insert(Entry e) {
    if (e.planned) {
      plans[e.id] = e;
    } else {
      records[e.id] = e;
      _indexRefund(e);
      final entries = _days[e.day] ?? _newDay(e.day);
      // A bulk import may include many entries on one day. Preserve sort
      // order at insertion instead of sorting the entire bucket every time.
      int lo = 0, hi = entries.length;
      while (lo < hi) {
        final mid = (lo + hi) ~/ 2;
        if (compareEntries(e, entries[mid]) < 0) {
          hi = mid;
        } else {
          lo = mid + 1;
        }
      }
      entries.insert(lo, e);
      if (e.occurrence.isNotEmpty) {
        _historicalPlans.add(e.occurrence.split('@').first);
        linked[e.occurrence] = e.id;
        autoHolds.remove(e.occurrence);
      }
    }
    touch();
    return e;
  }

  Entry replace(Entry old, Entry next) {
    final original = records[old.id] ?? plans[old.id];
    if (!identical(old, original)) {
      throw const FormatException('原记录已更改，请重新打开');
    }
    if (old.isRefund || hasRefunds(old)) throw const FormatException('请在原单中修改');
    final updated = _pricePosting(next.copy(id: old.id), previous: old);
    _checkBatch([updated], remove: [old]);
    if (old.transfer && !old.planned && feeOf(old) != null) {
      throw const FormatException('请一并编辑转账及手续费');
    }
    _detach(old);
    return _insert(updated);
  }

  void _detach(Entry old) {
    if (old.planned) {
      if (pausedAuto.any((key) => key.startsWith('${old.id}@'))) {
        _historicalPlans.add(old.id);
      }
      plans.remove(old.id);
    } else {
      records.remove(old.id);
      if (old.refundOf case final id?) {
        _refunds[id]?.remove(old);
        if (_refunds[id]?.isEmpty == true) _refunds.remove(id);
      }
      _days[old.day]?.remove(old);
      if (old.occurrence.isNotEmpty) linked.remove(old.occurrence);
    }
    touch();
  }

  bool remove(Entry e) {
    if (!identical(records[e.id] ?? plans[e.id], e)) return false;
    return withdraw(e).isNotEmpty;
  }
}

typedef SampleBook = LedgerBook;
