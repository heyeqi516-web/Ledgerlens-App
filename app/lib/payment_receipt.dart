part of 'book.dart';

class PaymentReceipt {
  const PaymentReceipt(
    this.id,
    this.source,
    this.time,
    this.name,
    this.fen,
    this.strict,
    this.grant, {
    this.once,
  });
  final String? once;
  PaymentReceipt forAccount(String? id) =>
      PaymentReceipt(this.id, source, time, name, fen, strict, grant, once: id);
  final String id, source, name, grant;
  final DateTime time;
  final int fen;
  final bool strict;
  String get label => source == 'wx' ? '微信支付' : '支付宝';
  int get day => dayOffset(time);
  String get clock => '${two(time.hour)}:${two(time.minute)}';

  static PaymentReceipt? read(dynamic row) {
    if (row is! Json) return null;
    final id = row['id'],
        source = row['source'],
        ms = row['time'],
        name = row['name'],
        fen = row['fen'],
        grant = row['grant'];
    if (id is! String ||
        !RegExp(r'^[a-f0-9]{32}$').hasMatch(id) ||
        source is! String ||
        !const {'wx', 'ali'}.contains(source) ||
        ms is! int ||
        ms <= 0 ||
        ms > 7258118400000 ||
        name is! String ||
        name.length > 40 ||
        fen is! int ||
        fen <= 0 ||
        fen > maxUnits ||
        grant is! String) {
      return null;
    }
    return PaymentReceipt(
      id,
      source,
      DateTime.fromMillisecondsSinceEpoch(ms),
      name,
      fen,
      row['strict'] == true,
      grant,
    );
  }

  Entry candidate(LedgerBook b) => Entry(
    day,
    clock,
    name.isEmpty ? label : name,
    fen,
    Kind.market,
    account: account(b),
  );
  ReceiptMatch? match(LedgerBook b) =>
      ReceiptMatch.find(b, candidate(b), cautious: true);

  bool possibleDuplicate(LedgerBook book) =>
      match(book) != null ||
      book.plans.values.any(
        (e) =>
            e.unit == 'CNY' &&
            e.raw == fen &&
            e.intent == Flow.expense &&
            !e.paused,
      );

  String get accountKey => 'payment.$source.account';
  String account(LedgerBook book) =>
      once ?? book.options[accountKey] as String? ?? '';
  static bool usable(Account? a) =>
      a != null && !a.archived && a.unit == 'CNY' && !a.type.receivableOrDebt;
  bool validAccount(LedgerBook b) =>
      account(b).isEmpty || usable(b.card(account(b)));
  bool canPost(LedgerBook b) =>
      once == null &&
      !b.demo &&
      b.options['payment.auto'] == true &&
      b.options['payment.$source'] == true &&
      grant.isNotEmpty &&
      b.options['payment.grant'] == grant &&
      strict &&
      name.isNotEmpty &&
      day <= 0 &&
      day >= -7 &&
      validAccount(b) &&
      !processed(b) &&
      !possibleDuplicate(b);

  bool processed(LedgerBook b) =>
      (b.options['payment.seen'] as List?)?.contains(id) == true;
  void mark(LedgerBook b) {
    final ids = [...(b.options['payment.seen'] as List? ?? const []), id];
    b.options['payment.seen'] = ids.length > 800
        ? ids.sublist(ids.length - 800)
        : ids;
  }

  Category? category(LedgerBook b) {
    bool usable(Category c) =>
        !c.hidden &&
        !c.income &&
        (c.parent.isEmpty || b.category(c.parent)?.hidden == false);
    final known = b.suggestMerchant(name);
    if (known != null) return known;
    for (final k in ['misc', 'other', 'market']) {
      final c = b.category(k);
      if (c != null && usable(c)) return c;
    }
    return b.categories.where(usable).firstOrNull;
  }

  Entry post(LedgerBook b, {Category? selected}) {
    if (b.demo || processed(b) || !validAccount(b)) {
      throw const FormatException('请重新核对账户和记录');
    }
    final cat = selected ?? category(b);
    if (cat == null ||
        cat.hidden ||
        cat.income ||
        (cat.parent.isNotEmpty && b.category(cat.parent)?.hidden != false) ||
        !identical(b.category(cat.id), cat)) {
      throw const FormatException('请确认支出分类');
    }
    final e = b.postEntry(
      Entry(
        day,
        clock,
        name.isEmpty ? label : name,
        fen,
        cat.icon,
        categoryId: cat.id,
        subtype: cat.name,
        account: account(b),
      ),
    );
    if (selected != null) b.rememberMerchant(name, cat);
    mark(b);
    return e;
  }
}
