part of 'book.dart';

bool canBillInCny(String code) =>
    code != 'CNY' && currencies.containsKey(code) && !coinIds.containsKey(code);

class Forecast {
  Forecast(
    this.initial,
    this.finalBalance,
    this.minimum,
    this.lowDay,
    this.firstShortage,
    this.steps,
  );
  final int initial, finalBalance, minimum;
  final int? lowDay, firstShortage;
  final List<({Entry entry, int balance})> steps;
  int get gap => math.max(0, -minimum);
}

/// One immutable horizon shared by the portfolio, account pickers and chart.
/// Exact opening residues are retained until the final display conversion.
class CashOutlook {
  const CashOutlook._(
    this.end,
    this.accounts,
    this.unassigned,
    this.untracked,
    this.missing,
    this.net,
  );
  final int end, net;
  final Map<Account, Forecast> accounts;
  final Entries unassigned, untracked;
  final Set<String> missing;
}

extension Schedule on LedgerBook {
  // Include today and the next 29 calendar days. Never mutate the book.
  Entries get recurringDebits => upcoming(0, 29)
      .where((e) => e.intent == Flow.expense && e.settlementId == null)
      .toList();

  CashOutlook outlook(int end) {
    final until = end.clamp(0, lastDay);
    final ordered = upcoming(firstDay, until);
    final tracks = <String, Entries>{
      for (final a in accounts)
        if (a.track) a.id: <Entry>[],
    };
    final free = <Entry>[], off = <Entry>[];
    final missing = <String>{};
    for (final e in ordered) {
      if (e.account.isEmpty) {
        free.add(e);
        continue;
      }
      final source = tracks[e.account],
          other = e.transfer ? tracks[e.to] : null;
      source?.add(e);
      if (source != null && e.settleCny && e.fen == 0) missing.add(e.unit);
      other?.add(e);
      if (source == null || e.transfer && other == null) off.add(e);
    }
    final projections = <Account, Forecast>{};
    var net = ExactMinor._whole(0);
    for (final a in accounts) {
      final moves = tracks[a.id];
      if (moves == null) continue;
      final path = _timeline(a, moves);
      projections[a] = path;
      if (!a.included) continue;
      // Both sides of a transfer appear exactly once, in their own units.
      // Never manufacture an FX quote or include a plan without an account.
      final value = _valuation(
        _exactBalance(a, path.finalBalance),
        a.unit,
        base,
      );
      if (value == null) {
        missing.add(a.unit);
      } else {
        net = net._combine(value);
      }
    }
    return CashOutlook._(
      until,
      Map.unmodifiable(projections),
      List.unmodifiable(free),
      List.unmodifiable(off),
      Set.unmodifiable(missing),
      net.rounded,
    );
  }

  bool pending(Entry e) {
    if (!e.planned) return false;
    // A fresh schedule has no exceptions to look up. Avoid converting a
    // civil date to a string for every projected occurrence on the roll.
    if (linked.isEmpty && pausedAuto.isEmpty) return true;
    final key = e.occurrenceKey;
    return !linked.containsKey(key) && !pausedAuto.contains(key);
  }

  Iterable<Entry> occurrences(Entry p, int start, int end) sync* {
    if (!p.planned || p.paused || start > end) return;
    int n = p.occurrenceCount(start - 1);
    final limit = p.occurrenceCount(math.min(end, lastDay));
    if (n >= limit || p.limit != 0 && n >= p.limit) return;
    final loan = p.settlementId != null;
    // Only the forecast is repriced. The contract and past debits are immutable.
    final forecast = p.settleCny ? p.copy(fen: convert(p.raw, p.unit) ?? 0) : p;
    var available = loan ? _principalBefore(p, n) : 0;
    for (; n < limit && (p.limit == 0 || n < p.limit); n++) {
      final e = n == 0 ? forecast : forecast.copy(day: p.occurrenceDay(n));
      if (!pending(e)) continue;
      if (loan) {
        final amount = math.min(
          available,
          n == p.limit - 1 ? p.lastInstalment : p.raw,
        );
        if (amount == 0) break;
        available -= amount;
        yield e.copy(
          nativeAmount: amount,
          intoAmount: amount,
          fen: convert(amount, p.unit) ?? 0,
        );
      } else {
        yield e;
      }
    }
  }

  Entry? nextDue(Entry plan) =>
      occurrences(plan, plan.day, lastDay).firstOrNull;
  Entries upcoming(int start, int end, {bool autoOnly = false}) {
    final items = [
      for (final p in plans.values)
        if (!autoOnly || p.auto) ...occurrences(p, start, end),
    ];
    items.sort((a, b) {
      final day = a.day.compareTo(b.day);
      if (day != 0) return day;
      final t = a.time.compareTo(b.time);
      if (t != 0) return t;
      if (a.intent != b.intent) {
        if (a.intent == Flow.income) return 1;
        if (b.intent == Flow.income) return -1;
      }
      return a.id.compareTo(b.id);
    });
    return items;
  }

  // A provider timestamp is an instant, while an imported date may already
  // be a civil day. Never use today's price to silently backfill older bills.
  int? billDebitFen(Entry due, int day) {
    if (!due.settleCny) return null;
    final quote = rates[due.unit];
    if (quote == null) return null;
    final when = DateTime.tryParse(quote.date)?.toLocal();
    if (when == null || dayOffset(when) != day) return null;
    final value = convert(due.raw, due.unit);
    return value != null && value > 0 && value <= maxUnits ? value : null;
  }

  // A reconciled historical charge may already have a final CNY amount.
  // Do not infer fractional cents from a later quote for those postings.
  Entry? confirm(Entry due, {int? actualDay, String? time, int? settledFen}) {
    final p = plans[due.id];
    if (p == null || p.paused || !pending(due)) return null;
    final scheduled = occurrences(p, due.day, due.day).firstOrNull;
    // A sheet may have remained open across edits or an archive. The
    // submitted occurrence must still describe the same posting.
    if (scheduled == null ||
        scheduled.raw != due.raw ||
        scheduled.received != due.received ||
        scheduled.unit != due.unit ||
        scheduled.targetUnit != due.targetUnit ||
        scheduled.account != due.account ||
        scheduled.settleCny != due.settleCny ||
        scheduled.to != due.to ||
        scheduled.intent != due.intent ||
        scheduled.title != due.title ||
        scheduled.repeat != due.repeat ||
        scheduled.everyDays != due.everyDays ||
        scheduled.kind != due.kind ||
        scheduled.categoryId != due.categoryId ||
        scheduled.subtype != due.subtype ||
        scheduled.excludeBudget != due.excludeBudget ||
        scheduled.time != due.time ||
        scheduled.link != due.link ||
        card(p.account)?.archived == true ||
        card(p.to)?.archived == true) {
      return null;
    }
    if (scheduled.settleCny) {
      final day = actualDay ?? 0;
      final debit = settledFen ?? billDebitFen(scheduled, day);
      if (debit == null) return null;
      if (debit <= 0 || debit > maxUnits) {
        throw const FormatException('请核对人民币实扣金额');
      }
      return add(
        Entry(
          day,
          time ?? clockTime(),
          scheduled.title,
          debit,
          scheduled.kind,
          account: scheduled.account,
          categoryId: scheduled.categoryId,
          subtype: scheduled.subtype,
          note: scheduled.note,
          excludeBudget: scheduled.excludeBudget,
          occurrence: scheduled.occurrenceKey,
          billPrice: (unit: scheduled.unit, raw: scheduled.raw),
        ),
      );
    }
    final e = scheduled.copy(
      id: newId(),
      day: actualDay ?? 0,
      time: time ?? clockTime(),
      flow: p.plannedFlow,
      repeat: Repeat.once,
      occurrence: scheduled.occurrenceKey,
      limit: 0,
      auto: false,
      remind: false,
      // Snapshot the quote at posting time, never reprice an existing entry.
      fen:
          settledFen ?? convert(scheduled.raw, scheduled.unit) ?? scheduled.fen,
      quoted:
          settledFen != null ||
          rate(scheduled.unit) != null ||
          scheduled.hasQuote,
    );
    return add(e, captureQuote: settledFen == null);
  }

  bool needsBillRate(int start, DateTime now) {
    final day = dayOffset(now);
    if (start > day) return false;
    final time = '${two(now.hour)}:${two(now.minute)}';
    for (final p in plans.values) {
      if (!p.auto ||
          !p.settleCny ||
          p.paused ||
          p.time.compareTo(time) > 0 ||
          rates[p.unit]?.manual == true ||
          billDebitFen(p, day) != null) {
        continue;
      }
      final due = occurrences(p, day, day).firstOrNull;
      if (due != null && !autoHolds.contains(due.occurrenceKey)) return true;
    }
    return false;
  }

  int postDue({required int start, DateTime? clock, void Function(Entry)? onPost}) {
    final now = clock ?? DateTime.now();
    final cutoff = dayOffset(now);
    final time = '${two(now.hour)}:${two(now.minute)}';
    int n = 0;
    for (final item in upcoming(start, cutoff, autoOnly: true)) {
      if (autoHolds.contains(item.occurrenceKey) ||
          !item.auto ||
          item.day == cutoff && item.time.compareTo(time) > 0) {
        continue;
      }
      final actual = confirm(item, actualDay:item.day,time:item.time);
      if(actual!=null) { n++; onPost?.call(actual); }
    }
    return n;
  }

  Forecast forecast(Account a, int end) =>
      _timeline(a, upcoming(firstDay, end));

  // The pass answers "Can I cover my bills?" while the detail includes
  // other movements as well (instalments, transfers and expected income).
  Forecast billForecast(Account a, int end) => _timeline(
    a,
    upcoming(firstDay, end).where((e) => e.intent == Flow.expense),
  );

  Forecast _timeline(Account a, Iterable<Entry> items) {
    final initial = balance(a.id);
    int low = initial, current = initial;
    int? firstShortage = current < 0 ? 0 : null, lowDay;
    final steps = <({Entry entry, int balance})>[];
    for (final e in items) {
      if (!e.involves(a.id)) continue;
      current += e.movement(a.id);
      if (current < 0) firstShortage ??= e.day;
      if (current < low) {
        lowDay = e.day;
        low = current;
      }
      steps.add((entry: e, balance: current));
    }
    return Forecast(initial, current, low, lowDay, firstShortage, steps);
  }

  Map<Account, Forecast> fundingGaps() {
    final previous = _gapCache[this];
    if (previous != null &&
        previous.revision == revision &&
        previous.epoch == today) {
      return previous.data;
    }
    final timeline = upcoming(
      firstDay,
      dayOffset(DateTime(today.year, today.month + 2, 0)),
    );
    final gaps = <Account, Forecast>{};
    for (final card in usable) {
      if (!card.track || card.type.debtLike) continue;
      final f = _timeline(card, timeline);
      if (f.gap > 0 && f.steps.isNotEmpty) gaps[card] = f;
    }
    _gapCache[this] = (epoch: today, revision: revision, data: gaps);
    return gaps;
  }
}

final _gapCache =
    Expando<({DateTime epoch, int revision, Map<Account, Forecast> data})>();
