part of 'services.dart';

/// Short-lived read authority. It is deliberately separate from the
/// persisted transcript and from the permission to propose changes.
class ChatReadSession {
  ChatReadSession(this.book, this.thread, this.destination, this.epoch)
    : _day = today;
  final LedgerBook book;
  final String thread, destination;
  final int epoch;
  final DateTime _day;
  final _grants = <ChatGrant>[];
  ChatFocus? focus;
  List<Entry> _targets = const [], _results = const [];
  List<Entry> get resultRows => stale
      ? const []
      : _results.isNotEmpty
      ? _results
      : targets;
  int? _revision;
  // Only the next user turn can fill a missing target or price.
  ({String op, String question, int revision})? _unfinished;
  bool get stale => _revision != null && _revision != book.revision;
  List<Entry> get targets => book.revision == _revision ? _targets : const [];

  // Referents come only from local rows behind the last relevant answer.
  // No parsing of generated text, no IDs in prompts or restored chat actions.
  void track(ChatFocus? query, ChatDetails? disclosed) {
    focus = query;
    _results = _targets = disclosed?.entries ?? const [];
    _revision = book.revision;
  }

  void bind(List<Entry> entries) {
    if (stale ||
        entries.isEmpty ||
        entries.any((row) => !_results.contains(row))) {
      _results = const [];
    }
    _targets = List.unmodifiable(entries);
    _revision = book.revision;
  }

  bool matches(
    LedgerBook ledger,
    String conversation,
    String scope,
    int privacyEpoch,
  ) =>
      identical(book, ledger) &&
      thread == conversation &&
      destination == scope &&
      epoch == privacyEpoch &&
      _day == today;

  void clear() {
    _grants.clear();
    _unfinished = null;
    track(null, null);
  }

  Iterable<ChatGrant> grantsFor(ChatRequest request) =>
      _grants.reversed.where((grant) => grant.covers(book.revision, request));

  void allow({
    required DaySpan? period,
    required Set<ChatField> fields,
    required ChatDetails? details,
    required int limit,
    required bool conversation,
  }) {
    if (fields.isEmpty || limit < 1 || limit > maxChatDetails) {
      throw ArgumentError('Invalid ledger access scope');
    }
    if (_grants.length >= 12) _grants.removeAt(0);
    _grants.add(
      ChatGrant._(
        book.revision,
        period,
        Set.unmodifiable(fields),
        fields.contains(ChatField.details) ? details : null,
        limit,
        conversation,
      ),
    );
  }
}

class ChatGrant {
  ChatGrant._(
    this.revision,
    this.period,
    this.fields,
    this.details,
    this.limit,
    this.conversation,
  );
  final int revision, limit;
  final DaySpan? period;
  final Set<ChatField> fields;
  final ChatDetails? details;
  final bool conversation;

  bool coversRows(ChatDetails? next) {
    if (next == null) return true;
    final prior = details;
    if (prior == null || prior.count < next.count) return false;
    if (prior.entries.isNotEmpty && next.entries.isNotEmpty) {
      // Check individual identities even with duplicate display strings.
      // A narrower date or merchant may select an already disclosed row
      // from a truncated month. Unseen rows and new fields still need consent.
      if (next.notes && !prior.notes || next.accounts && !prior.accounts) {
        return false;
      }
      final seen = Set<Entry>.identity()..addAll(prior.entries);
      return next.entries.every(seen.contains);
    }
    if (prior.subject != next.subject &&
        (prior.subject.isNotEmpty || prior.rows.length < prior.count)) {
      return false;
    }
    final seen = prior.rows.toSet();
    if (prior.notes && !next.notes) {
      for (final row in prior.rows) {
        seen.add(row.split(' · 备注：').first);
      }
    }
    return next.rows.every(seen.contains);
  }

  bool covers(int currentRevision, ChatRequest request) =>
      conversation ||
      (revision == currentRevision &&
          fields.containsAll(request.fields) &&
          (request.period == null ||
              period != null &&
                  period!.contains(request.period!.start) &&
                  period!.contains(request.period!.end)));
}
