import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/period.dart';
import 'package:ledger/services.dart';

import 'book_test.dart' show basic, item;

void main() {
  late LedgerBook b;
  late OnlineServices ai;
  late ChatReadSession session;
  final sent = <Json>[];
  late Json response;
  setUp(() {
    setBookDay(sampleDay);
    b = basic();
    sent.clear();
    response = {'answer': '无法修改'};
    ai = OnlineServices(
      {'model.deepseek': 'deepseek-flash'},
      token: (_) async => 'demo-test',
      transport: (_, _, body) async {
        sent.add(body!);
        return {
          'choices': [
            {
              'message': {'content': jsonEncode(response)},
            },
          ],
        };
      },
    )..setAllowed(Online.chat, true);
    ai.prefs['chat.review'] = ai.reviewScope;
    session = ChatReadSession(b, 'thread', conversationScope(ai), 1);
  });
  tearDown(() => setBookDay(sampleDay));

  Future<ChatRequest> ask(String s) => ai.planQuestion(
    s,
    b,
    permitted: () => true,
    focus: session.focus,
    session: session,
  );
  void track({int limit = 100}) {
    const span = DaySpan(-1, -1);
    session.track(
      const ChatFocus(span, '昨天的明细', fields: {ChatField.details}),
      ChatDetails.select(b, '昨天的明细', SpendingIndex(b.all), span, limit: limit),
    );
  }

  List<Entry> selected(ChatRequest p) =>
      p.proposal!.matches(b, SpendingIndex(b.all));

  test('only approved rows resolve pronouns, aliases, sibling results and dated edits', () async {
    final breakfast = b.add(item(1350, day: -1).copy(title: '早饭'));
    final lunch = b.add(item(2300, day: -1));
    b.add(item(1350).copy(title: '早餐'));
    track();
    final first = await ask('那你可以帮我删掉早餐吗');
    expect(selected(first), [breakfast]);
    session.bind(selected(first));
    for (final q in ['你可以帮我删掉吗', '你帮我删一下，谢谢', '把13.5元那笔删掉', '帮我删除上一笔']) {
      expect(selected(await ask(q)), [breakfast], reason: q);
    }
    expect(selected(await ask('那把午餐改成25呢')), [lunch]);
    final adjust = await ask('把上一笔金额设为30元');
    expect(adjust.proposal!.preview(b, original: breakfast).raw, 3000);
    final budget = await ask('把这笔排除预算');
    expect(
      budget.proposal!.preview(b, original: breakfast).excludeBudget,
      isTrue,
    );
    final category = await ask('把这笔的类别改成餐饮');
    expect(category.proposal!.category, '餐饮');
    expect((await ask('把这笔的名称改成早点')).proposal!.title, '早点');
    expect(sent, isEmpty);
    expect(b.records[breakfast.id], same(breakfast));
    b.add(item(20));
    expect((await ask('请删掉这笔')).proposal, isNull);
    expect(sent, isEmpty);
  });

  test(
    'duplicate merchants require choice and unseen or excluded rows stay out',
    () async {
      final one = b.add(item(1300, day: -1));
      final two = b.add(item(1300, day: -1));
      track();
      expect(selected(await ask('删掉午饭')), unorderedEquals([one, two]));
      expect(selected(await ask('把第2笔删掉')), unorderedEquals([one, two]));
      track(limit: 1);
      expect(selected(await ask('把这笔改成14')), hasLength(1));
      session.clear();
      expect((await ask('帮我删掉')).proposal, isNull);
      b.refund(one, 100, day: 0, time: '10:00', account: 'a');
      track();
      expect((await ask('帮我删掉午餐')).proposal, isNull);
      expect(sent, isEmpty);
    },
  );

  test(
    'change tool sees one operation and no data, bad draft values fail closed',
    () async {
      b.add(item(1000, day: -1).copy(title: '不可外传'));
      const add = {
        'tool': 'prepare',
        'op': 'add',
        'title': '午餐',
        'amount': '16.50',
        'flow': 'expense',
        'period': 'today',
      };
      response = add;
      expect((await ask('帮我记一笔午餐')).proposal, isNull);
      expect(jsonEncode(sent.single), isNot(contains('不可外传')));
      final tool = (sent.single['tools'] as List).single['function'];
      expect(tool['name'], 'prepare_change');
      expect(tool['parameters']['properties']['op']['enum'], ['add']);
      expect((await ask('帮我把昨天午餐的金额调为20元')).proposal, isNull);
      for (final (q, fields) in <(String, Json)>[
        ('帮我记一笔午餐18元，不计预算', {'excludeBudget': true}),
        ('帮我记一笔午餐16.50元，不计预算', {'excludeBudget': false}),
        ('帮我记一笔午餐16.50元，不计预算', {'excludeBudget': true, 'title': '夜宵'}),
        ('帮我记一笔午餐16.50美元', {'unit': 'CNY'}),
        ('帮我记一笔昨天午餐16.50元，餐饮', {'period': 'today'}),
      ]) {
        response = {...add, ...fields};
        expect((await ask(q)).proposal, isNull, reason: q);
      }
      response = {...add, 'amount': 18, 'excludeBudget': true};
      expect((await ask('帮我记一笔午餐18元，不计预算')).proposal!.amount, '18');
      expect(b.records, hasLength(1));
    },
  );

  test(
    'standalone day cannot override the year of a previous explicit period',
    () async {
      setBookDay(DateTime(2027, 1, 10));
      b.add(item(1200, day: -7).copy(title: '早餐'));
      final previous = dayOffset(DateTime(2026, 1, 3));
      final original = b.add(item(1300, day: previous).copy(title: '早餐'));
      session = ChatReadSession(b, 'thread', conversationScope(ai), 1);
      session.track(ChatFocus(Period.month.at(previous), '2026年1月'), null);
      response = {
        'tool': 'prepare',
        'op': 'delete',
        'match': '早餐',
        'period': {'start': '2026-01-03', 'end': '2026-01-03'},
      };
      expect(selected(await ask('删除1月3日早餐')), [original]);
    },
  );
  test('a precise clarification can fill the next review without resending past text', () async {
    final meal = b.add(item(1300, day: -1));
    expect((await ask('帮我删一下')).proposal, isNull);
    expect(selected(await ask('昨天的午餐')), [meal]);
    expect((await ask('把这笔改成18元')).proposal, isNull);
    final edit = await ask('昨天午餐');
    expect(edit.proposal!.preview(b, original: meal).raw, 1800);
    expect(sent, isEmpty);
    expect((await ask('帮我记一笔早餐')).proposal, isNull);
    expect((await ask('8.50元')).proposal!.preview(b).raw, 850);
    expect(sent, hasLength(1));
    await ask('帮我删掉');
    session.clear();
    expect((await ask('昨天的午餐')).proposal, isNull);
    expect(b.records[meal.id], same(meal));
  });
}
