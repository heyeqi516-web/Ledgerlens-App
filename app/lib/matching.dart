part of 'book.dart';

/// Similarity asks for review. Only a known source can suppress a replay.
class ReceiptMatch {
  const ReceiptMatch(this.entry, this.reason);
  final Entry entry;
  final String reason;
  static int minute(String time) {
    final t = time.split(':');
    return (int.tryParse(t.first) ?? 0) * 60 + (int.tryParse(t.last) ?? 0);
  }

  static final _suffix = RegExp(r'[\(（][^\)）]*[\)）]$');
  static String merchant(String title) =>
      title.trim().replaceFirst(_suffix, '').trim().toLowerCase();
  // In a statement a returned payment may still be labelled as income.
  // Match the original cash direction, independently of report grouping.
  static Flow _direction(Entry row) => row.isRefund ? Flow.income : row.flow;
  static String _name(Entry row) =>
      merchant(row.incomeLabels?.title ?? row.title);
  static Iterable<int> _days(int day) => [day, day - 1, day + 1];

  static ReceiptMatch? find(
    LedgerBook book,
    Entry row, {
    bool cautious = false,
    Iterable<Entry>? candidates,
  }) {
    final clock = minute(row.time),
        name = _name(row),
        direction = _direction(row);
    ReceiptMatch? weak;
    for (final item in candidates ?? _days(row.day).expand(book.postedOn)) {
      if (!item.counts ||
          _direction(item) != direction ||
          item.unit != row.unit ||
          item.raw.abs() != row.raw.abs()) {
        continue;
      }
      final gap = ((row.day - item.day) * 1440 + clock - minute(item.time))
          .abs();
      final same =
          name.isNotEmpty &&
          (name == merchant(item.title) ||
              (item.incomeLabels != null && name == _name(item)));
      if (same && gap <= 2) {
        if (item.account.isNotEmpty &&
            row.account.isNotEmpty &&
            item.account != row.account) {
          weak = ReceiptMatch(item, '账户不同');
          continue;
        }
        if (item.isRefund) return ReceiptMatch(item, '已登记退款');
        return ReceiptMatch(item, gap == 0 ? '同一时间 · 同额' : '同商家 · 相隔 $gap 分钟');
      }
      if (cautious && (gap <= 10 || same && item.day == row.day)) {
        weak ??= ReceiptMatch(item, same ? '同日 · 同商家' : '时间相近 · 同额');
      }
    }
    return weak;
  }
}

/// Batch imports reuse the same comparison rules as a single receipt, but
/// narrow candidates once instead of repeatedly reading every row on a day.
class ReceiptIndex {
  final _rows = <(int, int, Flow, String), Entries>{};
  void add(Entry item) {
    if (item.unit != 'CNY' || !item.counts) return;
    final direction = ReceiptMatch._direction(item);
    final name = ReceiptMatch._name(item);
    void index(String title) =>
        (_rows[(item.day, item.raw.abs(), direction, title)] ??= []).add(item);
    index(name);
    if (item.incomeLabels != null) {
      final other = ReceiptMatch.merchant(item.title);
      if (name != other) index(other);
    }
  }

  ReceiptMatch? match(LedgerBook book, Entry row) {
    final name = ReceiptMatch._name(row);
    final direction = ReceiptMatch._direction(row);
    return ReceiptMatch.find(
      book,
      row,
      candidates: ReceiptMatch._days(row.day).expand(
        (day) =>
            _rows[(day, row.raw.abs(), direction, name)] ?? const <Entry>[],
      ),
    );
  }
}
