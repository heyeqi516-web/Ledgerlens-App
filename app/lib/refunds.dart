part of 'book.dart';

/// A refund is a signed expense on its settlement day. Wallet movement,
/// booked amounts and the budget index then agree without special UI sums.
extension Refunds on LedgerBook {
  void _indexRefund(Entry row) {
    if (row.refundOf case final id?) {
      (_refunds[id] ??= []).add(row);
    }
  }

  bool ordinaryPurchase(Entry e) =>
      e.flow == Flow.expense &&
      e.raw > 0 &&
      e.link.isEmpty &&
      e.occurrence.isEmpty &&
      e.billPrice == null &&
      e.unit == 'CNY' &&
      card(e.account)?.type.receivableOrDebt != true;
  bool compatiblePurchase(Entry old, Entry next) =>
      ordinaryPurchase(next) && old.raw == next.raw && old.day == next.day;
  bool hasRefunds(Entry e) => _refunds.containsKey(e.id);
  List<Entry> refundsOf(Entry e) =>
      List.unmodifiable(_refunds[e.id] ?? const <Entry>[]);
  int refunded(String id, {Set<String> except = const {}}) =>
      (_refunds[id] ?? const <Entry>[]).fold<int>(
        0,
        (sum, row) => except.contains(row.id) ? sum : sum - row.raw,
      );
  bool _availableCredit(Entry credit, int firstDay, int remaining) =>
      credit.income &&
      credit.unit == 'CNY' &&
      credit.raw > 0 &&
      credit.raw <= remaining &&
      credit.day >= firstDay &&
      credit.day <= 0 &&
      credit.link.isEmpty &&
      credit.occurrence.isEmpty &&
      card(credit.account)?.type.receivableOrDebt != true;

  Iterable<Entry> existingCredits(Entry purchase) sync* {
    final left = purchase.raw - refunded(purchase.id);
    for (final day in _reverseDays) {
      if (day < purchase.day) break;
      for (final credit in postedOn(day)) {
        if (_availableCredit(credit, purchase.day, left)) yield credit;
      }
    }
  }

  Entry linkCredit(Entry purchase, Entry credit) {
    if (!identical(records[purchase.id], purchase) ||
        !ordinaryPurchase(purchase) ||
        !_availableCredit(
          credit,
          purchase.day,
          purchase.raw - refunded(purchase.id),
        )) {
      throw const FormatException('请核对收入和原单');
    }
    return _switchCredit(
      credit,
      credit.copy(
        title: purchase.title,
        kind: purchase.kind,
        flow: Flow.expense,
        categoryId: purchase.categoryId,
        subtype: purchase.subtype,
        excludeBudget: purchase.excludeBudget,
        fen: -credit.raw,
        bookedRates: credit.bookedRates,
        link: 'refund:${purchase.id}',
        incomeLabels: (
          title: credit.title,
          kind: credit.kind,
          category: credit.categoryId,
          subtype: credit.subtype,
          excluded: credit.excludeBudget,
        ),
      ),
    );
  }

  Entry unlinkCredit(Entry refund) {
    final prior = refund.incomeLabels;
    if (prior == null || !refund.isRefund) {
      throw const FormatException('原收入不存在');
    }
    return _switchCredit(
      refund,
      refund.copy(
        title: prior.title,
        kind: prior.kind,
        categoryId: prior.category,
        subtype: prior.subtype,
        flow: Flow.income,
        excludeBudget: prior.excluded,
        fen: -refund.raw,
        bookedRates: refund.bookedRates,
        link: '',
      ),
    );
  }

  Entry _switchCredit(Entry old, Entry next) {
    // The only change is the classification. Keep the posting identity,
    // settlement account, timestamp, rates and source fingerprint.
    _checkBatch([next], remove: [old], historical: true);
    _detach(old);
    return _insert(next);
  }

  Entry refund(
    Entry purchase,
    int amount, {
    required int day,
    required String time,
    required String account,
  }) {
    if (!identical(records[purchase.id], purchase) ||
        !ordinaryPurchase(purchase)) {
      throw const FormatException('请重新打开原单');
    }
    if (day < purchase.day) {
      throw const FormatException('退款日期早于消费');
    }
    if (day > 0) throw const FormatException('退款日期不能晚于今天');
    if (amount <= 0) throw const FormatException('请填写退款金额');
    if (amount > purchase.raw - refunded(purchase.id)) {
      throw const FormatException('超过可退金额');
    }
    return postEntry(
      Entry(
        day,
        time,
        purchase.title,
        -amount,
        purchase.kind,
        account: account,
        categoryId: purchase.categoryId,
        subtype: purchase.subtype,
        excludeBudget: purchase.excludeBudget,
        link: 'refund:${purchase.id}',
      ),
    );
  }
}
