import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/period.dart';
import 'package:ledger/services.dart';

void main() {
  late LedgerBook book;
  late ChatFocus month;
  late ChatReadSession session;
  setUp(() {
    setBookDay(DateTime(2026, 12, 29));
    book = LedgerBook.blank();
    month = ChatFocus(
      book.statement(0),
      '本月花了多少？',
      fields: const {ChatField.summary},
    );
    session = ChatReadSession(book, 'test', 'service', 1);
    session.allow(
      period: month.period,
      fields: month.fields,
      details: null,
      limit: 100,
      conversation: false,
    );
  });
  tearDown(() => setBookDay(sampleDay));

  ChatRequest ask(
    String q, {
    required ChatFocus? after,
    String period = 'this_month',
    List<String> fields = const ['summary', 'categories', 'memory'],
  }) => ChatFocus.resolve(
    ChatRequest.parse(jsonEncode({'period': period, 'fields': fields}), book),
    book,
    q,
    after,
  );

  DaySpan day(int month, int day, [int year = 2026]) {
    final d = dayOffset(DateTime(year, month, day));
    return DaySpan(d, d);
  }

  test(
    'a date alone narrows the approved task instead of sharing past replies',
    () {
      for (final text in [
        '那25号呢？',
        '25日',
        '25',
        '只看 25 号',
        '那25呢',
        '12 月 25 日呢？',
        '12月25',
        '2026-12-25',
        '12/25',
        'What about the 25th?',
        '那25号花了多少？',
        '12月25日支出多少',
        'How much did I spend on the 25th?',
      ]) {
        final request = ask(text, after: month);
        expect(request.period, day(12, 25), reason: text);
        expect(request.fields, {ChatField.summary}, reason: text);
        expect(session.grantsFor(request), hasLength(1), reason: text);
        final shared = request.sections(
          book,
          text,
          request.period,
          SpendingIndex(book.all),
          ['private'],
        );
        expect(
          jsonEncode(shared.values.toList()),
          isNot(contains('private')),
          reason: text,
        );
      }
      expect(
        ask('那25号呢', after: month, fields: ['memory']).fields,
        month.fields,
      );
      expect(ask('昨天呢', after: month).period, day(12, 28));
      expect(ask('What about today?', after: month).period, day(12, 29));
    },
  );

  test('a changed month or a different field still needs a new grant', () {
    for (final text in [
      '11月25日',
      '上月25号',
      '11/25',
      '2026.11.25',
      '25th of last month',
      'What about November 25th?',
      '25th of Nov 2026',
    ]) {
      final request = ask(text, after: month);
      expect(request.period, day(11, 25), reason: text);
      expect(session.grantsFor(request), isEmpty, reason: text);
    }
    final dayFocus = ChatFocus(day(12, 25), '25号', fields: month.fields);
    expect(ask('那26号呢', after: dayFocus).period, day(12, 26));
    expect(ask('那本月呢', after: dayFocus, period: 'today').period, month.period);
    expect(
      ask('What about last month?', after: dayFocus).period,
      book.statement(0, shift: -1),
    );
    expect(ask('11月呢', after: dayFocus).period, book.statement(0, shift: -1));
    final justTotal = ask(
      '那25号花了多少钱？',
      after: month,
      fields: ['memory', 'details', 'categories', 'assets'],
    );
    expect(justTotal.fields, {ChatField.summary});
    expect(session.grantsFor(justTotal), hasLength(1));
    final byCategory = ask('25号按分类看', after: month);
    expect(byCategory.fields, contains(ChatField.categories));
    expect(session.grantsFor(byCategory), isEmpty);
    final details = ask('那25号买了什么？', after: month);
    expect(details.fields, {ChatField.details});
    expect(session.grantsFor(details), isEmpty);
  });

  test('use the actual approved range for split months and years; reject invalid or ambiguous dates', () {
    setBookDay(DateTime(2027, 1, 10));
    book.statementDay = 20;
    final statement = ChatFocus(
      book.statement(0),
      '本月消费',
      fields: month.fields,
    );
    expect(ask('25号', after: statement).period, day(12, 25));
    expect(ask('12月25号', after: statement).period, day(12, 25));
    expect(ask('今年12月25号', after: statement).period, day(12, 25, 2027));
    expect(ask('12/25', after: statement).period, day(12, 25));
    expect(ask('5号', after: statement).period, day(1, 5, 2027));
    expect(ask('本月25号', after: statement).period, day(1, 25, 2027));
    expect(ask('上月25号', after: statement).period, day(12, 25));
    final chosen = ChatFocus(
      Period.month.at(day(2, 5).start),
      '上个月',
      fields: month.fields,
    );
    expect(ask('25号呢', after: chosen).period, day(2, 25));
    for (final text in ['31号', '0号', '32日', '2月29日', '2025-02-29', '13/25']) {
      expect(
        () => ask(text, after: chosen),
        throwsA(isA<ServiceFailure>()),
        reason: text,
      );
    }
    final wide = ChatFocus(Period.year.at(0), '今年', fields: month.fields);
    expect(() => ask('25号', after: wide), throwsA(isA<ServiceFailure>()));
    expect(ask('2024年2月29日', after: wide).period, day(2, 29, 2024));
    expect(
      ask('12月24号至25号', after: month).period,
      DaySpan(day(12, 24).start, day(12, 25).end),
    );
  });

  test(
    'date-only details keep the local subject, not the note or account flags',
    () {
      final prior = ChatFocus(
        month.period,
        '本月早餐吃了什么，备注和账户呢',
        fields: const {ChatField.details},
      );
      final request = ask('那25号呢？', after: prior);
      expect(request.fields, {ChatField.details});
      final filter = ChatFocus.filter('那25号呢？', prior, book);
      expect(filter, contains('早餐'));
      expect(filter, isNot(contains('备注')));
      expect(filter, isNot(contains('账户')));
      expect(ChatFocus.explicitDay('青禾7号店', book, month.period), isNull);
      expect(ChatFocus.explicitDay('消费25元', book, month.period), isNull);
    },
  );

  test('omitting the day suffix must not disclose an entire month', () {
    for (final text in [
      '12月25早餐吃了什么',
      '12 月 25 午餐',
      '12月25支出了多少',
      '12月25查看明细',
    ]) {
      expect(ask(text, after: month).period, day(12, 25), reason: text);
    }
    for (final text in ['12月25元的消费', '12月25.50元', '12月25笔记录']) {
      expect(ask(text, after: month).period, month.period, reason: text);
    }
    expect(
      ask('12月24到25早餐', after: month).period,
      DaySpan(day(12, 24).start, day(12, 25).start),
    );
    expect(() => ask('2月31早餐', after: month), throwsA(isA<ServiceFailure>()));
  });

  test('an ambiguous New Year range never turns into a reversed year', () {
    setBookDay(DateTime(2027, 1, 10));
    for (final text in [
      '12月31日到1月2日明细',
      '12月31到1月2早餐',
      '12/31到1/2',
      '12月31日至2日',
      '2027-12-31至2027-01-02',
    ]) {
      expect(
        () => ask(text, after: null),
        throwsA(isA<ServiceFailure>()),
        reason: text,
      );
    }
    final span = ask('2026年12月31日到2027年1月2日明细', after: null).period!;
    expect(span.length, 3);
    expect(span.start, day(12, 31).start);
    expect(span.end, day(1, 2, 2027).end);
  });

  test('real history requests retain consent; first query and optional history remain reviewable', () {
    final original = ask('看看本月的分类', after: null);
    expect(original.fields, contains(ChatField.memory));
    final recall = ask('回顾聊天记录，25号支出和之前回答一致吗？', after: month);
    expect(recall.fields, contains(ChatField.memory));
    expect(session.grantsFor(recall), isEmpty);
    final english = ask(
      'Compare yesterday with your previous answer',
      after: month,
    );
    expect(english.fields, contains(ChatField.memory));
    for (final q in ['我之前问过哪些问题', '我之前问过25号早餐吃了什么吗？']) {
      final chat = ask(q, after: month, fields: ['memory']);
      expect(chat.period, isNull);
      expect(chat.fields, {ChatField.memory});
    }
  });
}
