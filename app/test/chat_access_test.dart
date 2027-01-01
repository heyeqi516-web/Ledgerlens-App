import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/services.dart';
import 'package:ledger/period.dart';

import 'book_test.dart' show basic, item;

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));

  test('chat access ends at the ledger, destination, thread, privacy or date boundary', () {
    final b = basic();
    final session = ChatReadSession(b, 'thread', 'service', 1);
    expect(session.matches(b, 'thread', 'service', 1), isTrue);
    expect(session.matches(basic(), 'thread', 'service', 1), isFalse);
    expect(session.matches(b, 'thread', 'other', 1), isFalse);
    expect(session.matches(b, 'other', 'service', 1), isFalse);
    expect(session.matches(b, 'thread', 'service', 2), isFalse);
    setBookDay(sampleDay.add(const Duration(days: 1)));
    expect(session.matches(b, 'thread', 'service', 1), isFalse);
  });

  test('grant covers only approved dates, fields and details, then expires on edit', () {
    final b = basic();
    final session = ChatReadSession(b, 'thread', 'service', 1);
    final q = ChatRequest.parse('{"fields":["details"],"period":"today"}', b);
    final extra = ChatRequest.parse(
      '{"fields":["details","summary"],"period":"today"}',
      b,
    );
    final wider = ChatRequest.parse(
      '{"fields":["details"],"period":"this_month"}',
      b,
    );
    session.allow(
      period: q.period,
      fields: q.fields,
      details: const ChatDetails(['早餐 · 备注：鸡蛋'], 1, '早餐', notes: true),
      limit: 25,
      conversation: false,
    );
    final g = session.grantsFor(q).single;
    expect(session.grantsFor(extra), isEmpty);
    expect(session.grantsFor(wider), isEmpty);
    expect(g.coversRows(const ChatDetails(['早餐'], 1, '早餐')), isTrue);
    expect(
      g.coversRows(const ChatDetails(['早餐 · 备注：新内容'], 1, '早餐', notes: true)),
      isFalse,
    );
    expect(g.coversRows(const ChatDetails(['午饭'], 1, '午饭')), isFalse);
    b.add(item(370));
    expect(session.grantsFor(q), isEmpty);
  });

  test('explicit conversation access retains the user cap and clears together with the local focus', () {
    final b = basic();
    final session = ChatReadSession(b, 'thread', 'service', 2);
    final q = ChatRequest.parse('{"fields":["summary"],"period":"today"}', b);
    session.focus = ChatFocus(q.period!, '今天');
    session.allow(
      period: q.period,
      fields: q.fields,
      details: null,
      limit: 37,
      conversation: true,
    );
    b.add(item(300));
    final other = ChatRequest.parse(
      '{"fields":["details"],"period":"this_month"}',
      b,
    );
    expect(session.grantsFor(other).single.limit, 37);
    session.clear();
    expect(session.focus, isNull);
    expect(session.grantsFor(other), isEmpty);
  });

  test(
    'a capped month covers visible rows only, without new account or note data',
    () {
      final b = basic();
      b.add(item(1400, day: -1));
      b.add(item(1400, day: 0).copy(title: '早餐', note: '鸡蛋'));
      final index = SpendingIndex(b.all);
      final session = ChatReadSession(b, 'thread', 'service', 1);
      final query = ChatRequest.parse(
        '{"fields":["details"],"period":"this_month"}',
        b,
      );
      session.allow(
        period: query.period,
        fields: query.fields,
        details: ChatDetails.select(b, '本月明细', index, query.period!, limit: 1),
        limit: 1,
        conversation: false,
      );
      final grant = session.grantsFor(query).single;
      bool allowed(String q, int d) =>
          grant.coversRows(ChatDetails.select(b, q, index, DaySpan(d, d)));
      expect(allowed('早餐', 0), isTrue);
      expect(allowed('早餐的备注', 0), isFalse);
      expect(allowed('早餐用的账户', 0), isFalse);
      expect(allowed('午餐', -1), isFalse);
    },
  );
}
