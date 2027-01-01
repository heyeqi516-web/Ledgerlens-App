part of 'main.dart';

/// A future bank repayment belongs to the wallet. It becomes a receipt only
/// after posting. Recurring expenses and income stay visible in advance.
Entries _ticketItems(LedgerBook book, int day) {
  final entries = book.on(day);
  if (!entries.any(_scheduledSettlement)) return entries;
  return entries.where((e) => !_scheduledSettlement(e)).toList(growable: false);
}

bool _scheduledSettlement(Entry e) => e.planned && e.settlementId != null;

/// Calendar labels advance in days. The upper stack advances in tickets.
/// Keep the mapping continuous between the two, including a drag reversal.
/// Rebuilt on book changes, never once per pointer event.
class ReceiptRoll {
  ReceiptRoll(this.book, {bool calendarDays = false})
    : revision = book.revision {
    // Bound the scan to the physical roll even on a decades-long import.
    final occupied = <int>{
      for (int d = -history; d <= horizon; d++)
        if (book.postedOn(d).isNotEmpty) d,
    };
    final future = <int>{};
    final end = math.min(horizon, lastDay);
    var projected = 0;
    for (final plan in book.plans.values) {
      if (plan.settlementId != null || plan.paused) continue;
      if (!_complete && future.length == end + 1) break;
      // Expand each recurrence once for the entire strip, including overdue
      // charges on days that also have actual receipts. Only future plans
      // can create *new* stops on the roll.
      final start = _complete ? -history : 0;
      for (final item in book.occurrences(plan, start, end)) {
        if (item.day >= 0) future.add(item.day);
        if (!_complete) continue;
        if (++projected > _projectionLimit) {
          // Thousands of daily plans can otherwise retain hundreds of
          // thousands of copied entries. Never return a partial day.
          _complete = false;
          _scheduled.clear();
          continue;
        }
        (_scheduled[item.day] ??= []).add(item);
      }
    }
    pendingOnly = future.difference(occupied);
    _hasToday = occupied.contains(0) || future.contains(0);
    occupied.add(0);
    occupied.addAll(future);
    days = calendarDays
        ? List.unmodifiable([
            for (var i = math.max(-history, firstDay); i <= end; i++) i,
          ])
        : List.unmodifiable(occupied.toList()..sort());
    _occupied = occupied;
  }

  // Only the overview roll has these stops. History, scheduled items and
  // calendar lookup stay unbounded by the physical range of the ruler.
  static const history = 92;
  static const horizon = 62;
  final LedgerBook book;
  final int revision;
  late final List<int> days;
  late final Set<int> _occupied, pendingOnly;

  bool hasDot(int day) => _occupied.contains(day) && (day != 0 || _hasToday);
  late final bool _hasToday;

  static const _projectionLimit = 2048;
  final _scheduled = <int, Entries>{};
  final _merged = <int, Entries>{};
  final _epoch = today;
  bool _complete = true;

  /// Preview rows follow the same ordering and exclusion as the day sheet.
  /// Return the ledger's already sorted bucket for purely posted days.
  Entries items(int day) {
    if (!_complete ||
        revision != book.revision ||
        today != _epoch ||
        day < -history ||
        day > horizon) {
      return _ticketItems(book, day);
    }
    final pending = _scheduled[day];
    if (pending == null) return book.postedOn(day);
    return _merged.putIfAbsent(day, () {
      final rows = [...book.postedOn(day), ...pending]..sort(compareEntries);
      return rows;
    });
  }

  int dayAt(int slot) => days[slot.clamp(0, days.length - 1)];

  double slotAt(double day) {
    if (day <= days.first) return 0;
    if (day >= days.last) return days.length - 1.0;
    var lo = 0, hi = days.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) >> 1;
      if (days[mid] <= day) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return lo + (day - days[lo]) / (days[hi] - days[lo]);
  }

  double dateAtSlot(double index) {
    if (index <= 0) return days.first.toDouble();
    if (index >= days.length - 1) return days.last.toDouble();
    final lower = index.floor();
    return days[lower] + (days[lower + 1] - days[lower]) * (index - lower);
  }

  int nearest(double day) => dayAt(slotAt(day).round());

  /// The same three-day gap counts as one ticket here and three ruler ticks.
  double dragTicket(int origin, double current, double slots) {
    final anchor = slotAt(origin.toDouble());
    return dateAtSlot((slotAt(current) + slots).clamp(anchor - 1, anchor + 1));
  }

  int releaseTicket(int origin, double current, double pixelsPerSecond) {
    final delta = slotAt(current) - slotAt(origin.toDouble());
    final flick = pixelsPerSecond.abs() > 500;
    // A quick reversal is a brake. Do not traverse two faces on release
    // unless the finger itself has already dragged back through the origin.
    if (flick && delta * pixelsPerSecond < 0) return origin;
    final direction = flick
        ? pixelsPerSecond.sign
        : delta.abs() > .25
        ? delta.sign
        : 0;
    return step(origin, direction.toInt());
  }

  /// Project along days before snapping to an occupied ticket.
  int releaseRuler(double position, double speed) {
    final glide = (speed * .218).clamp(-12.0, 12.0);
    final stop = position + glide;
    final slot = slotAt(stop);
    final fraction = slot - slot.floor();
    // A decisive fling over a gap favours the sheet in flight.
    final gap = dayAt(slot.ceil()) - dayAt(slot.floor());
    final lead = gap > 1
        ? ((speed.abs() - 19) / 20).clamp(0.0, 1.0) * .10 * speed.sign
        : 0.0;
    return dayAt(slot.floor() + (fraction + lead >= .5 ? 1 : 0));
  }

  int step(int day, int by) => dayAt(slotAt(day.toDouble()).round() + by);
}

/// The spring traverses paper slots at a steady pace, regardless of whether
/// two adjacent receipts are a day or a year apart.
class _TicketSpring extends Simulation {
  _TicketSpring(this._roll, this._spring);
  final ReceiptRoll _roll;
  final SpringSimulation _spring;

  @override
  double x(double time) => _roll.dateAtSlot(_spring.x(time));

  @override
  double dx(double time) {
    final current = _spring.x(time).floor();
    return _spring.dx(time) * (_roll.dayAt(current + 1) - _roll.dayAt(current));
  }

  @override
  bool isDone(double time) => _spring.isDone(time);
}
