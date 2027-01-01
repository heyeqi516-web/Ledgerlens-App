part of 'book.dart';

typedef Json = Map<String, dynamic>;
typedef Entries = List<Entry>;

enum Repeat {
  once('仅一次', 0),
  daily('每天', -1),
  weekly('每周', -7),
  monthly('每月', 1),
  quarterly('每季', 3),
  halfYearly('每半年', 6),
  yearly('每年', 12),
  every30Days('每 30 天', -30);

  const Repeat(this.label, this.interval);
  final String label;
  final int interval;
  int occurrence(int start, int n) {
    if (interval <= 0) return start - n * interval;
    final d = dateAt(start);
    final m = d.month + n * interval;
    return dayOffset(
      DateTime(d.year, m, math.min(d.day, DateTime(d.year, m + 1, 0).day)),
    );
  }

  int countTo(int start, int end) {
    if (end < start) return 0;
    if (this == once) return 1;
    if (interval < 0) return (end - start) ~/ -interval + 1;
    final a = dateAt(start), b = dateAt(end);
    final n = ((b.year - a.year) * 12 + b.month - a.month) ~/ interval;
    return occurrence(start, n) <= end ? n + 1 : n;
  }
}

// Only the classification changes when an existing credit is linked.
// Keep its original labels on that same row so unlink survives restore.
typedef IncomeLabels = ({
  String title,
  Kind kind,
  String category,
  String subtype,
  bool excluded,
});

class Entry {
  const Entry(
    this.day,
    this.time,
    this.title,
    this.fen,
    this.kind, {
    this.id = '',
    this.flow = Flow.expense,
    this.account = '微信钱包',
    this.to = '',
    this.note = '',
    this.unit = 'CNY',
    this.nativeAmount,
    this.quoted,
    this.bookedRates,
    this.exactCny,
    this.exactReceived,
    this.dealRate,
    this.settleCny = false,
    this.billPrice,
    this.intoAmount,
    this.targetUnit = 'CNY',
    this.categoryId = '',
    this.excludeBudget = false,
    this.subtype = '',
    this.plannedFlow = Flow.expense,
    this.repeat = Repeat.once,
    this.everyDays = 0,
    this.paused = false,
    this.limit = 0,
    this.auto = false,
    this.remind = false,
    this.occurrence = '',
    this.link = '',
    this.incomeLabels,
    this.reminderLead = 0,
  });
  final String id,
      title,
      time,
      account,
      to,
      note,
      unit,
      targetUnit,
      categoryId,
      subtype;
  final String occurrence, link;
  final IncomeLabels? incomeLabels;
  final int day, fen, limit, reminderLead;
  // Zero uses the built-in repeat rule; custom day intervals are stored
  // alongside Repeat.daily, avoiding an enum migration for older rules.
  final int everyDays;
  int get repeatInterval => everyDays > 0 ? -everyDays : repeat.interval;
  String get cycleLabel => everyDays > 1 ? '每 $everyDays 天' : repeat.label;
  int occurrenceDay(int index) =>
      everyDays > 0 ? day + everyDays * index : repeat.occurrence(day, index);
  int occurrenceCount(int through) => everyDays > 0
      ? through < day
            ? 0
            : (through - day) ~/ everyDays + 1
      : repeat.countTo(day, through);
  final int? nativeAmount, intoAmount;
  final Kind kind;
  final Flow flow, plannedFlow;
  final Repeat repeat;
  final bool paused, auto, remind, excludeBudget;
  bool get isRefund => link.startsWith('refund:');
  String? get refundOf => isRefund ? link.substring(7) : null;
  bool get budgetExpense => flow == Flow.expense && !excludeBudget;
  // A foreign payment can round to zero fen even with a genuine quote.
  // Keep that distinction after quotes expire or a new price is added.
  final bool? quoted;

  /// The prices actually available at posting, if recorded. Plans and
  /// templates are future instructions, so they never carry this reference.
  final BookedRates? bookedRates;
  final ExactMinor? exactCny, exactReceived;
  final DealRate? dealRate;
  // Plans keep their foreign price. Posted expenses move actual CNY and
  // retain the original price even if the plan is edited or deleted.
  final bool settleCny;
  final ({String unit, int raw})? billPrice;
  bool get hasQuote => unit == 'CNY' || fen != 0 || quoted == true;
  int get raw => nativeAmount ?? fen;
  int get received => intoAmount ?? raw;
  bool get planned => flow == Flow.planned;
  Flow get intent => planned ? plannedFlow : flow;
  bool get transfer => intent == Flow.transfer;
  bool get correction => flow == Flow.adjustment;
  bool get income => flow == Flow.income;
  bool get counts => flow == Flow.expense || income;
  bool involves(String key) => key.isNotEmpty && (account == key || to == key);
  String get sign => planned
      ? ''
      : transfer
      ? '⇄ '
      : correction
      ? (raw >= 0 ? '+' : '−')
      : income || isRefund
      ? '+'
      : '−';
  String get category => planned
      ? (plannedFlow == Flow.income
            ? '待收'
            : transfer
            ? '待转'
            : '待扣')
      : transfer
      ? '转账'
      : correction
      ? '余额调整'
      : subtype.isNotEmpty
      ? subtype
      : kind.label;
  String get occurrenceKey => '$id@${_occurrenceStamp(day)}';
  String amount(bool hide) => hide ? '••••' : '$sign${cash(raw.abs(), unit)}';
  int movement(String key) {
    if (key.isEmpty) return 0;
    if (account == key && settleCny) return -fen;
    if (account == key) return intent == Flow.income || correction ? raw : -raw;
    if (to == key && transfer) return received;
    return 0;
  }

  Entry copy({
    Kind? kind,
    String? id,
    int? day,
    String? time,
    Flow? flow,
    bool? paused,
    String? occurrence,
    ({String unit, int raw})? billPrice,
    String? title,
    String? account,
    Flow? plannedFlow,
    Repeat? repeat,
    int? everyDays,
    int? limit,
    bool? auto,
    bool? remind,
    String? subtype,
    String? categoryId,
    bool? excludeBudget,
    int? fen,
    int? nativeAmount,
    bool? quoted,
    BookedRates? bookedRates,
    bool resetRates = false,
    ExactMinor? exactCny,
    ExactMinor? exactReceived,
    int? intoAmount,
    String? note,
    String? link,
    IncomeLabels? incomeLabels,
  }) => Entry(
    day ?? this.day,
    time ?? this.time,
    title ?? this.title,
    fen ?? this.fen,
    kind ?? this.kind,
    id: id ?? this.id,
    flow: flow ?? this.flow,
    account: account ?? this.account,
    to: to,
    unit: unit,
    targetUnit: targetUnit,
    settleCny: settleCny,
    billPrice: (occurrence ?? this.occurrence).isEmpty
        ? null
        : billPrice ?? this.billPrice,
    nativeAmount:
        nativeAmount ??
        (unit == 'CNY' && fen != null ? fen : this.nativeAmount),
    quoted: quoted ?? this.quoted,
    bookedRates: resetRates
        ? bookedRates
        : bookedRates ??
              ((flow == null || flow == this.flow) &&
                      (nativeAmount == null || nativeAmount == raw) &&
                      (fen == null || fen == this.fen)
                  ? this.bookedRates
                  : null),
    exactCny:
        exactCny ??
        (quoted != false &&
                (flow == null || flow == this.flow) &&
                (nativeAmount == null || nativeAmount == raw) &&
                (fen == null || fen == this.fen)
            ? this.exactCny
            : null),
    dealRate:
        dealRate != null &&
            ((flow ?? this.flow) == Flow.planned
                    ? (plannedFlow ?? this.plannedFlow)
                    : flow ?? this.flow) ==
                Flow.transfer &&
            (nativeAmount ?? (unit == 'CNY' ? fen : null) ?? raw) == raw &&
            (intoAmount ?? received) == received
        ? dealRate
        : null,
    exactReceived:
        exactReceived ??
        ((flow == null || flow == this.flow) &&
                (nativeAmount == null || nativeAmount == raw) &&
                (fen == null || fen == this.fen) &&
                (intoAmount == null || intoAmount == received)
            ? this.exactReceived
            : null),
    intoAmount:
        intoAmount ??
        (transfer && unit == targetUnit
            ? nativeAmount ?? (unit == 'CNY' ? fen : null) ?? this.intoAmount
            : this.intoAmount),
    categoryId: categoryId ?? this.categoryId,
    excludeBudget: excludeBudget ?? this.excludeBudget,
    subtype: subtype ?? this.subtype,
    plannedFlow: plannedFlow ?? this.plannedFlow,
    repeat: repeat ?? this.repeat,
    everyDays:
        everyDays ??
        ((repeat ?? this.repeat) == Repeat.daily &&
                (flow ?? this.flow) == Flow.planned
            ? this.everyDays
            : 0),
    limit: limit ?? this.limit,
    paused: paused ?? this.paused,
    auto: auto ?? this.auto,
    remind: remind ?? this.remind,
    occurrence: occurrence ?? this.occurrence,
    note: note ?? this.note,
    link: link ?? this.link,
    incomeLabels: link == '' ? null : incomeLabels ?? this.incomeLabels,
    reminderLead: reminderLead,
  );
}

extension Totals on Entries {
  int sum(Flow flow) {
    final total = FenTotal();
    for (final e in this) {
      if (e.flow == flow) total.add(e);
    }
    return total.value;
  }

  int postedSum(Flow flow) =>
      fold(0, (n, e) => n + (e.flow == flow ? e.fen : 0));
  Entries get actual => where((e) => !e.planned).toList();
  Entries get posted => where((e) => e.counts).toList();
  Entries get pending => where((e) => e.planned).toList();
}

class Category {
  Category(
    this.id,
    this.name,
    this.icon, {
    this.parent = '',
    this.income = false,
    this.hidden = false,
    this.color = -1,
    this.symbol = 0,
    this.emblem = '',
  });
  String emblem;
  final String id;
  String name, parent;
  Kind icon;
  bool income, hidden;
  int color, symbol;
}

List<Category> starterCategories() => [
  for (final k in Kind.values.where((v) => v != Kind.pay))
    Category(k.name, k.label, k),
  for (final pair in [
    ('daily', '日用', Kind.market),
    ('phone', '通讯', Kind.cloud),
    ('doctor', '医疗', Kind.home),
    ('learning', '学习', Kind.market),
    ('trip', '旅行', Kind.train),
    ('fitness', '运动', Kind.music),
    ('gift', '人情', Kind.market),
    ('game', '游戏', Kind.music),
    ('misc', '其他', Kind.home),
  ])
    Category(pair.$1, pair.$2, pair.$3),
  for (final pair in [
    ('pay', '工资'),
    ('freelance', '兼职'),
    ('interest', '利息'),
    ('bonus', '奖金'),
    ('refund', '退款'),
    ('cash', '其他收入'),
  ])
    Category(pair.$1, pair.$2, Kind.pay, income: true),
];

class QuickItem {
  QuickItem(this.entry, {this.active = true, this.askAccount = false});
  Entry entry;
  bool active;
  // Legacy unbound templates intentionally post without a balance change.
  bool askAccount;
}

int? calculate(String input, {int digits = 2}) {
  final s = input
      .trim()
      .replaceAll(' ', '')
      .replaceAll('−', '-')
      .replaceAll('＋', '+');
  if (s.isEmpty || s.length > 96) return null;
  final terms = s.split(RegExp('(?=[+-])'));
  var sum = 0;
  for (final term in terms) {
    final n = parseUnits(term.replaceFirst(RegExp('^[+-]'), ''), digits);
    if (n == null) return null;
    sum += term.startsWith('-') ? -n : n;
    if (sum.abs() > maxUnits) return null;
  }
  return sum;
}

const maxUnits = 99999999999999;
int? parseUnits(String text, int digits, {bool signed = false}) {
  final str = text.trim();
  if (!RegExp(signed ? r'^-?\d+(\.\d+)?$' : r'^\d+(\.\d+)?$').hasMatch(str) ||
      str.length > 21) {
    return null;
  }
  final parts = str.replaceAll('-', '').split('.');
  final fraction = parts.length > 1 ? parts.last : '';
  if (fraction.length > digits) return null;
  final n = int.tryParse(parts.first + fraction.padRight(digits, '0'));
  if (n == null || n > maxUnits) return null;
  return str.startsWith('-') ? -n : n;
}

int places(String code) => switch (code) {
  'BTC' || 'ETH' || 'SOL' || 'DOGE' || 'USDT' || 'USDC' || 'BNB' => 8,
  'JPY' || 'KRW' => 0,
  _ => 2,
};
String rawUnits(int n, int p, {bool group = false, bool compact = true}) {
  final digits = n.abs().toString().padLeft(p + 1, '0');
  var whole = digits.substring(0, digits.length - p);
  if (group) {
    whole = whole.replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+$)'),
      (m) => '${m[1]!},',
    );
  }
  var f = digits.substring(digits.length - p);
  if (compact) f = f.replaceFirst(RegExp(r'0+$'), '');
  return '${n < 0 ? "-" : ""}$whole${f.isEmpty ? "" : ".$f"}';
}

String symbolOf(String code) => switch (code) {
  'CNY' => '¥',
  'USD' => r'$',
  'EUR' => '€',
  'GBP' => '£',
  'HKD' => r'HK$',
  'TWD' => r'NT$',
  'MYR' => 'RM',
  'CAD' => r'CA$',
  'JPY' => 'JP¥',
  'TRY' => '₺',
  'KRW' => '₩',
  'BTC' => '₿',
  _ => '$code ',
};
String cash(int units, String code) =>
    '${units < 0 ? "−" : ""}${symbolOf(code)}${rawUnits(units.abs(), places(code), group: true, compact: places(code) > 2)}';
String clockTime() {
  final n = DateTime.now();
  return '${two(n.hour)}:${two(n.minute)}';
}

int compareEntries(Entry a, Entry b) {
  final d = b.day.compareTo(a.day);
  if (d != 0) return d;
  final time = b.time.compareTo(a.time);
  return time == 0 ? b.id.compareTo(a.id) : time;
}
