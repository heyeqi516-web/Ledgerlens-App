part of 'book.dart';

// Existing personal books record a write-off as a negative adjustment with
// this reserved title. It removes a claim without any cash movement.
const _writeOffTitle = '应收核销';

// An optional origin accompanies *partial* advances only. The original
// expense is still an ordinary, editable journal row. Its id and original
// amount let us put portions back together without guessing by title/date.
typedef _AdvanceOrigin = ({String id, int raw});

_AdvanceOrigin _readAdvanceOrigin(String value, Entry e) {
  final fields = value.split('@');
  final raw = fields.length == 2 ? int.tryParse(fields.last) : null;
  if (raw == null ||
      raw.toString() != fields.last ||
      raw <= e.raw ||
      raw > maxUnits ||
      !_validId(fields.first) ||
      fields.first == e.id) {
    throw const FormatException('垫付分摊关联无效');
  }
  return (id: fields.first, raw: raw);
}

// Divide the historical, unrounded valuation in proportion to the original
// currency. Looking up a current rate here would reprice old receipts.
({int fen, ExactMinor? exact}) _advanceValue(Entry original, int raw) {
  if (original.unit == 'CNY') return (fen: raw, exact: null);
  final price = original.exactCny ?? ExactMinor._whole(original.fen);
  final n = price._n * BigInt.from(raw);
  final d = price._d * BigInt.from(original.raw);
  return (fen: _roundedRatio(n, d), exact: ExactMinor.fromRatio(n, d));
}

bool _samePurchase(Entry current, Entry part) {
  if (current.flow != Flow.expense ||
      current.link.isNotEmpty ||
      (current.occurrence.isNotEmpty && part.occurrence.isNotEmpty) ||
      current.day != part.day ||
      current.time != part.time ||
      current.account != part.account ||
      current.unit != part.unit ||
      current.hasQuote != part.hasQuote ||
      current.bookedRates != part.bookedRates ||
      current.title != part.title ||
      current.note != part.note ||
      current.kind != part.kind ||
      current.excludeBudget != part.excludeBudget ||
      current.categoryId != part.categoryId ||
      current.subtype != part.subtype) {
    return false;
  }
  final left = current.exactCny ?? ExactMinor._whole(current.fen);
  final right = part.exactCny ?? ExactMinor._whole(part.fen);
  return left._n * right._d * BigInt.from(part.raw) ==
      right._n * left._d * BigInt.from(current.raw);
}

extension DebtEvents on Entry {
  bool get claimWriteOff => correction && raw < 0 && title == _writeOffTitle;
  String? get advanceId =>
      link.startsWith('advance:') ? link.split(':')[1] : null;
  _AdvanceOrigin? get _origin {
    if (!link.startsWith('advance:')) return null;
    final parts = link.split(':');
    return parts.length == 3 ? _readAdvanceOrigin(parts.last, this) : null;
  }

  String? get settlementId =>
      link.startsWith('settle:') ? link.split(':')[1] : null;
  int get lastInstalment => int.tryParse(link.split(':').last) ?? raw;
}

extension Obligations on LedgerBook {
  List<Account> get usable =>
      activeAccounts.where((c) => !c.type.receivableOrDebt).toList();
  List<Account> get obligations => activeAccounts
      .where((c) => c.track && (c.type.claim || c.type.debtLike))
      .toList();
  int outstanding(Account c) =>
      math.max(0, (c.type.claim ? 1 : -1) * balance(c.id));
  int originalPrincipal(Account c) =>
      math.max(outstanding(c), c.principal > 0 ? c.principal : c.opening.abs());
  // Count repayments from actual transfers, never from balance differences.
  // A write-off or a manual balance correction is not money received. Cache
  // one pass so a long list of claims does not rescan the entire journal.
  ({int total, int paid, int writtenOff, int adjusted}) principalActivity(
    Account c,
  ) {
    final left = outstanding(c);
    final initial = c.principal > 0 ? c.principal : c.opening.abs();
    if (!c.type.receivableOrDebt) {
      final total = originalPrincipal(c);
      return (total: total, paid: total - left, writtenOff: 0, adjusted: 0);
    }
    var cached = _activityByBook[this];
    if (cached == null || cached.revision != revision) {
      final claims = <String>{}, debts = <String>{};
      for (final a in accounts) {
        if (a.type.receivableOrDebt) (a.type.claim ? claims : debts).add(a.id);
      }
      final paid = <String, int>{}, writtenOff = <String, int>{};
      for (final e in records.values) {
        if (e.claimWriteOff && claims.contains(e.account)) {
          writtenOff[e.account] = (writtenOff[e.account] ?? 0) - e.raw;
        } else if (e.transfer) {
          if (claims.contains(e.account)) {
            paid[e.account] = (paid[e.account] ?? 0) + e.raw;
          }
          if (debts.contains(e.to)) {
            paid[e.to] = (paid[e.to] ?? 0) + e.received;
          }
        }
      }
      cached = (revision: revision, paid: paid, writtenOff: writtenOff);
      _activityByBook[this] = cached;
    }
    final paid = cached.paid[c.id] ?? 0;
    final writtenOff = cached.writtenOff[c.id] ?? 0;
    final accounted = paid + writtenOff + left;
    return (
      total: math.max(initial, accounted),
      paid: paid,
      writtenOff: writtenOff,
      adjusted: initial == 0 ? 0 : accounted - initial,
    );
  }

  Entry writeOffClaim(Account c) {
    if (card(c.id) != c ||
        !c.track ||
        c.archived ||
        !c.type.claim ||
        outstanding(c) <= 0) {
      throw const FormatException('待收记录已变更，请重新打开');
    }
    return correct(c.id, 0, reason: _writeOffTitle)!;
  }

  void reverseWriteOff(Account c, Entry e) {
    if (card(c.id) != c ||
        !c.track ||
        c.archived ||
        !c.type.claim ||
        e.account != c.id ||
        !e.claimWriteOff ||
        records[e.id] != e) {
      throw const FormatException('核销记录已变更，请重新打开');
    }
    final next = balance(c.id) - e.raw;
    if (next.abs() > maxUnits || !canValue(proposed: c, balanceAfter: next)) {
      throw const FormatException('恢复后的余额超出范围');
    }
    remove(e);
  }

  Entry? paymentPlan(Account c) => plans.values
      .where((p) => p.settlementId == c.id && (p.paused || nextDue(p) != null))
      .firstOrNull;

  bool canAdvance(Entry e) {
    if (hasRefunds(e) ||
        e.flow != Flow.expense ||
        records[e.id] != e ||
        e.account.isEmpty ||
        e.link.isNotEmpty ||
        (e.occurrence.isNotEmpty && linked[e.occurrence] != e.id)) {
      return false;
    }
    final a = card(e.account);
    return a != null && !a.archived && a.track && !a.type.receivableOrDebt;
  }

  /// A single confirmed period may now consist of several real postings.
  /// Principal and reimbursements belong to the original payment, while
  /// later collections, fees and write-offs are separate events.
  ({Entries rows, int count, int total, int unpriced, bool estimated})
  chargeHistory(Entry plan) {
    final prefix = '${plan.id}@';
    final charges = all.where((e) => e.occurrence.startsWith(prefix)).toList();
    final groups = <String, Entry>{
      for (final e in charges)
        if (e._origin case final source?) source.id: e,
    };
    bool belongs(Entry e) {
      if (e.occurrence.isNotEmpty) return e.occurrence.startsWith(prefix);
      if (e.planned) return false;
      final id = e.flow == Flow.expense && e.link.isEmpty
          ? e.id
          : e._origin?.id;
      final owner = groups[id];
      return owner != null &&
          e.unit == owner.unit &&
          e.account == owner.account;
    }

    final rows = groups.isEmpty ? charges : all.where(belongs).toList();
    var amount = ExactMinor._whole(0);
    int unpriced = 0;
    bool estimated = false;
    for (final row in rows) {
      final value = _postedAmount(row);
      if (value == null) {
        unpriced++;
      } else {
        amount = amount._combine(value);
        estimated |= estimatesPosted(row);
      }
    }
    return (
      rows: rows,
      count: charges.length,
      total: amount.rounded,
      unpriced: unpriced,
      estimated: estimated,
    );
  }

  Account openObligation({
    required String name,
    required AccountType type,
    required int raw,
    required String unit,
    int day = 0,
    String note = '',
    String emblem = '',
    Account? peer,
    Entry? advance,
  }) {
    if (name.trim().isEmpty ||
        name.trim().length > 48 ||
        accounts.any((c) => c.name == name.trim())) {
      throw const FormatException('请填写不重复的名称');
    }
    if (raw <= 0 ||
        raw > maxUnits ||
        day > 0 ||
        day < firstDay ||
        !currencies.containsKey(unit) ||
        !type.receivableOrDebt ||
        note.length > 500) {
      throw const FormatException('请检查本金、币种和记账日期');
    }
    if (peer != null &&
        (card(peer.id) != peer ||
            peer.archived ||
            peer.unit != unit ||
            peer.type.receivableOrDebt ||
            !peer.track)) {
      throw const FormatException('请选择跟踪余额的同币种付款账户');
    }
    if (advance != null && raw > advance.raw) {
      throw const FormatException('垫付不能超过这笔支出');
    }
    if (advance != null &&
        (!canAdvance(advance) ||
            type != AccountType.advance ||
            advance.unit != unit ||
            peer == null ||
            peer.id != advance.account)) {
      throw const FormatException('这笔支出无法转换为垫付');
    }
    validateEmblem(emblem);
    final claim = type.claim;
    final c = Account(
      newId('d'),
      name.trim(),
      peer != null
          ? 0
          : claim
          ? raw
          : -raw,
      type: type,
      unit: unit,
      style: claim ? 1 : 2,
      icon: claim ? 5 : 0,
      note: note.trim(),
      emblem: emblem,
      principal: raw,
      origin: stamp(dateAt(day)),
    );
    accounts.add(c);
    try {
      if (peer != null) {
        final e = Entry(
          advance?.day ?? day,
          advance?.time ?? clockTime(),
          advance?.title ?? '${type.label} · ${c.name}',
          advance?.fen ?? convert(raw, unit) ?? 0,
          advance?.kind ?? Kind.train,
          flow: Flow.transfer,
          account: claim ? peer.id : c.id,
          to: claim ? c.id : peer.id,
          unit: unit,
          targetUnit: unit,
          nativeAmount: raw,
          intoAmount: raw,
          quoted: advance?.hasQuote,
          exactCny: advance?.raw == raw ? advance?.exactCny : null,
          bookedRates: advance?.bookedRates,
          link: '${advance == null ? 'lend' : 'advance'}:${c.id}',
          categoryId: advance?.categoryId ?? '',
          subtype: advance?.subtype ?? '',
          // Transfers never consume a budget. Keep the expense's original
          // choice for a possible reversal, including after a restart.
          excludeBudget: advance?.excludeBudget ?? false,
          note: advance?.note ?? note,
        );
        if (advance != null) {
          _assignAdvance(advance, e);
        } else {
          add(e);
        }
      }
    } on Object {
      accounts.remove(c);
      rethrow;
    }
    touch();
    return c;
  }

  int _allocated(String id) {
    int assigned = 0;
    for (final e in records.values) {
      if (e._origin?.id == id) {
        assigned += e.raw;
        if (assigned > maxUnits) {
          throw const FormatException('分摊总额超出范围');
        }
      }
    }
    return assigned;
  }

  void _assignAdvance(Entry purchase, Entry transfer) {
    final spent = purchase.raw - transfer.raw;
    final previous = _allocated(purchase.id);
    if (spent == 0 && previous == 0) {
      // Keep the exact id and the old two-component link for a full claim.
      final whole = transfer.copy(
        id: purchase.id,
        occurrence: purchase.occurrence,
        billPrice: purchase.billPrice,
      );
      _checkBatch([whole], remove: [purchase]);
      _detach(purchase);
      _insert(whole);
      return;
    }
    final origin = '${purchase.id}@${purchase.raw + previous}';
    final moved = _advanceValue(purchase, transfer.raw);
    final claim = transfer.copy(
      id: newId(),
      fen: moved.fen,
      nativeAmount: transfer.raw,
      exactCny: moved.exact,
      quoted: purchase.hasQuote,
      bookedRates: purchase.bookedRates,
      link: '${transfer.link}:$origin',
      // The personal part is freely editable and deletable. Keep the paid
      // occurrence on the protected transfer for as long as a share exists.
      occurrence: purchase.occurrence,
      billPrice: purchase.billPrice,
    );
    final insert = [claim];
    if (spent > 0) {
      final left = _advanceValue(purchase, spent);
      insert.add(
        purchase.copy(
          nativeAmount: spent,
          fen: left.fen,
          exactCny: left.exact,
          quoted: purchase.hasQuote,
          bookedRates: purchase.bookedRates,
          occurrence: '',
        ),
      );
    }
    _checkBatch(insert, remove: [purchase]);
    _detach(purchase);
    for (final item in insert) {
      _insert(item);
    }
  }

  // Paused and ended schedules are intentionally absent from the list of
  // upcoming bills. They still refer to this claim until explicitly removed.
  Entries collectionPlans(Account c) => plans.values
      .where((p) => p.settlementId == c.id && p.account == c.id)
      .toList();

  void restoreExpense(Entry e, Account c, {Entries cancelPlans = const []}) {
    if (card(c.id) != c ||
        c.type != AccountType.advance ||
        e.advanceId != c.id ||
        records[e.id] != e ||
        e.to != c.id ||
        feeOf(e) != null ||
        records.values.any((a) => a.id != e.id && a.involves(c.id)) ||
        templates.any((t) => t.entry.involves(c.id))) {
      throw const FormatException('请先撤回相关收款、核销或余额调整');
    }
    final confirmed = cancelPlans.toSet();
    if (confirmed.length != cancelPlans.length ||
        cancelPlans.any(
          (p) =>
              p.settlementId != c.id ||
              p.account != c.id ||
              !identical(plans[p.id], p),
        ) ||
        plans.values.any((p) => p.involves(c.id) && !confirmed.contains(p))) {
      throw const FormatException('收款计划已变化，请重新确认');
    }
    final origin = e._origin;
    Entry? merge;
    String id = e.id;
    if (origin != null) {
      final other = records[origin.id];
      final expected = origin.raw - _allocated(origin.id);
      // A refund anchors the personal remainder's amount and identifier.
      // In that case restore this portion as its own expense.
      if (other != null &&
          other.raw == expected &&
          !hasRefunds(other) &&
          _samePurchase(other, e)) {
        merge = other;
        id = other.id;
      } else if (expected == 0 &&
          other == null &&
          !plans.containsKey(origin.id) &&
          !_historicalPlans.contains(origin.id)) {
        // The final share consumed the entire expense. The first portion to
        // return recreates it, irrespective of the order of cancellations.
        id = origin.id;
      }
      // A changed or deleted remainder is never overwritten or recreated.
      // Only this portion goes back to the expense journal.
    }
    // If several people shared a bill, cancelling the first reimbursement
    // must not put the only paid marker back on a deletable personal row.
    // A later split of an edited expense on another card is not a sibling.
    final successor = origin == null || e.occurrence.isEmpty
        ? null
        : records.values
              .where(
                (row) =>
                    row.id != e.id &&
                    row.account == e.account &&
                    row.unit == e.unit &&
                    row.occurrence.isEmpty &&
                    row._origin?.id == origin.id,
              )
              .firstOrNull;
    final raw = e.raw + (merge?.raw ?? 0);
    final value = _advanceValue(e, raw);
    final expense = Entry(
      e.day,
      e.time,
      e.title,
      value.fen,
      e.kind,
      id: id,
      account: e.account,
      unit: e.unit,
      nativeAmount: raw,
      exactCny: value.exact,
      quoted: e.hasQuote,
      bookedRates: e.bookedRates,
      occurrence: e.occurrence.isNotEmpty && successor == null
          ? e.occurrence
          : merge?.occurrence ?? '',
      billPrice: successor == null ? e.billPrice ?? merge?.billPrice : null,
      categoryId: e.categoryId,
      subtype: e.subtype,
      excludeBudget: e.excludeBudget,
      note: e.note,
    );
    final remove = [e, ?merge, ?successor, ...cancelPlans];
    final insert = [
      expense,
      ?successor?.copy(occurrence: e.occurrence, billPrice: e.billPrice),
    ];
    _checkBatch(insert, remove: remove);
    for (final prior in remove) {
      _detach(prior);
    }
    for (final row in insert) {
      _insert(row);
    }
    accounts.remove(c);
    touch();
  }

  void checkPayment(Account c, Account peer, int raw) {
    if (card(c.id) != c ||
        card(peer.id) != peer ||
        c.archived ||
        peer.archived ||
        c.id == peer.id ||
        !(c.type.claim || c.type.debtLike) ||
        !peer.track ||
        peer.type.receivableOrDebt ||
        c.unit != peer.unit) {
      throw const FormatException('请选择跟踪余额的同币种账户');
    }
    if (raw <= 0 || raw > outstanding(c)) {
      throw const FormatException('金额不能大于剩余本金');
    }
  }

  Entry arrange(
    Account c,
    Account peer, {
    required int start,
    required int periods,
    String time = '09:00',
    bool remind = false,
    int reminderLead = 0,
    bool auto = false,
  }) {
    final left = outstanding(c);
    checkPayment(c, peer, left);
    if (periods < 1 ||
        periods > 600 ||
        periods > left ||
        start < firstDay ||
        Repeat.monthly.occurrence(start, periods - 1) > lastDay) {
      throw const FormatException('请检查首期日期和期数');
    }
    if (paymentPlan(c) != null) throw const FormatException('请先结束旧计划');
    final raw = left ~/ periods;
    final tail = left - raw * (periods - 1);
    final claim = c.type.claim;
    final p = add(
      Entry(
        start,
        time,
        '${claim ? '收回' : '还款'} · ${c.name}',
        convert(raw, c.unit) ?? 0,
        Kind.train,
        flow: Flow.planned,
        plannedFlow: Flow.transfer,
        account: claim ? c.id : peer.id,
        to: claim ? peer.id : c.id,
        unit: c.unit,
        targetUnit: c.unit,
        nativeAmount: raw,
        intoAmount: raw,
        repeat: periods == 1 ? Repeat.once : Repeat.monthly,
        limit: periods,
        link: 'settle:${c.id}:$tail',
        auto: auto,
        remind: remind,
        reminderLead: reminderLead,
      ),
    );
    c.dueDay = dateAt(start).day;
    touch();
    return p;
  }

  // The amount owed already excludes posted payments. Only reserve
  // earlier, unposted instalments before a projection's first visible day.
  int _principalBefore(Entry p, int index) {
    final c = card(p.settlementId!);
    if (c == null) return 0;
    int remaining = outstanding(c);
    if (index == 0) return remaining;
    if (linked.isEmpty && pausedAuto.isEmpty) {
      return math.max(0, remaining - p.raw * index);
    }
    var cache = _instalmentKeys[p];
    if (cache == null || cache.epoch != today) {
      cache = (epoch: today, keys: <String>[]);
      _instalmentKeys[p] = cache;
    }
    final keys = cache.keys;
    for (int n = 0; n < index && remaining > 0; n++) {
      if (n == keys.length) {
        keys.add('${p.id}@${stamp(dateAt(p.repeat.occurrence(p.day, n)))}');
      }
      if (!linked.containsKey(keys[n]) && !pausedAuto.contains(keys[n])) {
        remaining -= p.raw;
      }
    }
    return math.max(0, remaining);
  }

  int instalment(Entry p, int index) {
    if (p.settlementId == null) return p.raw;
    if (index < 0 || index >= p.limit) return 0;
    return math.min(
      _principalBefore(p, index),
      index == p.limit - 1 ? p.lastInstalment : p.raw,
    );
  }

  Entries settle(
    Account c,
    Account peer,
    int raw, {
    int fee = 0,
    int day = 0,
    String? time,
    String note = '',
    Entry? due,
  }) {
    checkPayment(c, peer, raw);
    if (day > 0 ||
        fee < 0 ||
        fee > maxUnits ||
        fee > 0 && rate(c.unit) == null) {
      throw const FormatException('请检查日期、手续费或报价');
    }
    final claim = c.type.claim;
    if (due != null) {
      final plan = plans[due.id];
      final actual = plan == null
          ? null
          : occurrences(plan, due.day, due.day).firstOrNull;
      if (due.settlementId != c.id ||
          actual == null ||
          actual.settlementId != c.id ||
          actual.raw != due.raw) {
        throw const FormatException('这期已处理或发生变更');
      }
      // A partial prepayment reduces the principal without skipping an entire
      // scheduled period. Remaining payments shorten automatically at the tail.
      if (raw < actual.raw) due = null;
    }
    final id = newId(), when = time ?? clockTime();
    final main = Entry(
      day,
      when,
      '${claim ? '收回' : '还款'} · ${c.name}',
      convert(raw, c.unit) ?? 0,
      Kind.train,
      id: id,
      flow: Flow.transfer,
      account: claim ? c.id : peer.id,
      to: claim ? peer.id : c.id,
      unit: c.unit,
      targetUnit: c.unit,
      nativeAmount: raw,
      intoAmount: raw,
      link: 'settle:${c.id}',
      note: note,
      occurrence: due?.occurrenceKey ?? '',
    );
    final rows = [
      main,
      if (fee > 0)
        Entry(
          day,
          when,
          '${c.name} · 利息与费用',
          convert(fee, c.unit)!,
          Kind.home,
          id: newId(),
          account: peer.id,
          unit: c.unit,
          nativeAmount: fee,
          link: 'fee:$id',
        ),
    ];
    final priced = [for (final item in rows) _pricePosting(item)];
    _checkBatch(priced);
    return [for (final item in priced) _insert(item)];
  }

  void reversePayment(Entry e) {
    if (e.settlementId == null || records[e.id] != e) return;
    withdraw(e);
  }
}

final _activityByBook =
    Expando<
      ({int revision, Map<String, int> paid, Map<String, int> writtenOff})
    >();

// Immutable plans have at most 600 periods. Reuse civil keys across repeated
// confirmations and forget the cache as soon as that plan leaves memory.
final _instalmentKeys = Expando<({DateTime epoch, List<String> keys})>();
