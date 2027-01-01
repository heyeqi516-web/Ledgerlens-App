part of 'book.dart';

typedef ReviewRow = ({Entry before, Entry after});

/// Shared accounting boundary for search selection and agent suggestions.
/// Each caller retains its own authorization and selection policy.
class PostingEdits {
  PostingEdits(this.book);
  final LedgerBook book;
  int _indexVersion = -1;
  final _advances = <String>{};
  bool eligible(Entry e) {
    if (_indexVersion != book.revision) {
      _advances.clear();
      for (final row in book.records.values) {
        if (row._origin case final source?) _advances.add(source.id);
      }
      _indexVersion = book.revision;
    }
    return e.counts &&
        e.occurrence.isEmpty &&
        e.link.isEmpty &&
        !book.hasRefunds(e) &&
        !_advances.contains(e.id);
  }

  bool visible(Category c) =>
      !c.hidden &&
      (c.parent.isEmpty || book.category(c.parent)?.hidden == false);

  Entry changed(Entry e, {String? categoryId, bool? exclude}) {
    if (!eligible(e) || book.records[e.id] != e) {
      throw const FormatException('流水已变化或有关联记录');
    }
    var next = e;
    if (categoryId != null) {
      final c = book.category(categoryId);
      if (c == null || !visible(c) || c.income != e.income) {
        throw const FormatException('分类与收支不符');
      }
      if (book.categoryKey(e) != categoryId) {
        next = e.copy(kind: c.icon, categoryId: c.id, subtype: c.name);
      }
    }
    if (exclude != null) {
      if (e.income) throw const FormatException('收入不占用预算');
      if (e.excludeBudget != exclude) next = next.copy(excludeBudget: exclude);
    }
    return next;
  }

  List<ReviewRow> preview(
    Iterable<Entry> rows, {
    String? categoryId,
    bool? exclude,
  }) {
    final changes = <ReviewRow>[];
    for (final row in rows) {
      final next = changed(row, categoryId: categoryId, exclude: exclude);
      if (!identical(row, next)) changes.add((before: row, after: next));
    }
    return changes;
  }

  void commit(List<ReviewRow> pending, int version) {
    if (pending.isEmpty || version != book.revision) {
      throw const FormatException('账本已变动');
    }
    for (final row in pending) {
      if (row.before.id != row.after.id || !eligible(row.before)) {
        throw const FormatException('记录已失效');
      }
    }
    final before = pending.map((r) => r.before).toList();
    final after = pending.map((r) => r.after).toList();
    book._replacePostingBatch(before, after, historical: true);
  }
}

/// Snapshots are taken at commit, not when the editor opens. Reinstating a
/// refund or fee separately could leave the parent and its links inconsistent.
class PostingUndo {
  const PostingUndo._(this._book, this._before, this._after);
  final LedgerBook _book;
  final Entries _before, _after;

  bool restore(LedgerBook book) {
    if (!identical(book, _book)) return false;
    final parent = _after.first;
    // _checkBatch verifies each saved row by identity. Also reject a new
    // companion that was not present when the edit was committed.
    final refunds = book._refunds[parent.id]?.length ?? 0;
    final fee = book.feeOf(parent);
    if (_after.length != 1 + refunds + (fee == null ? 0 : 1)) return false;
    try {
      book._replacePostingBatch(_after, _before, historical: true);
      return true;
    } on FormatException {
      return false;
    }
  }
}

extension _PostingBatch on LedgerBook {
  void _replacePostingBatch(
    Entries before,
    Entries after, {
    bool historical = false,
  }) {
    _checkBatch(after, remove: before, historical: historical);
    for (final e in before) {
      _detach(e);
    }
    for (final e in after) {
      _insert(e);
    }
  }
}

/// Validate the whole selection before any balance is touched.
extension ReviewedReceipts on LedgerBook {
  Entries postReceipts(Entries entries) {
    if (entries.isEmpty) throw const FormatException('请选择要记入的账单');
    final saved = <Entry>[];
    final edits = PostingEdits(this);
    for (final e in entries) {
      final c = category(e.categoryId);
      if (!e.counts ||
          e.day > 0 ||
          e.raw <= 0 ||
          e.id.isNotEmpty ||
          e.link.isNotEmpty ||
          e.occurrence.isNotEmpty ||
          e.incomeLabels != null ||
          c == null ||
          !edits.visible(c) ||
          c.income != e.income ||
          (e.account.isNotEmpty && card(e.account)?.archived != false)) {
        throw const FormatException('请核对日期、金额、账户和分类');
      }
      saved.add(_pricePosting(e.copy(id: newId())));
    }
    _replacePostingBatch(const [], saved);
    return saved;
  }

  bool undoReceipts(Entries saved) {
    if (saved.isEmpty || !saved.every(PostingEdits(this).eligible)) {
      return false;
    }
    try {
      _replacePostingBatch(saved, const []);
      return true;
    } on FormatException {
      return false;
    }
  }
}
