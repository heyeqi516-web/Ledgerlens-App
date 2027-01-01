import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/period.dart';
import 'package:ledger/services.dart';

import 'book_test.dart' show basic, item;

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));
  test('tool permissions bind to destination and model, with no manual or proposals in ordinary questions', () async {
    final bodies = <Json>[];
    final service = OnlineServices(
      {'model.deepseek': 'deepseek-flash'},
      token: (_) async => 'dummy-offline-token',
      transport: (u, h, b) async {
        bodies.add(b!);
        return {
          'choices': [
            {
              'message': {'content': '{"answer":"OK"}'},
            },
          ],
        };
      },
    )..setAllowed(Online.chat, true);
    final book = basic();
    Future<String> prompt(String text) async {
      await service.planQuestion(text, book, permitted: () => true);
      final messages = bodies.last['messages'] as List;
      expect(messages, hasLength(2));
      expect(jsonDecode(messages.last['content']), {'问题': text});
      return messages.first['content'];
    }

    expect(service.providerId, 'deepseek');
    expect(service.canPropose, isFalse);
    expect(await prompt('新增一笔账'), isNot(contains('"prepare"')));
    service.prefs['chat.review'] = service.assistant.consent;
    expect(service.canPropose, isTrue);
    final statement = await prompt('本月花了多少钱');
    expect(statement, isNot(contains('"help"')));
    expect(statement, isNot(contains('"prepare"')));
    expect(await prompt('怎么开启水池'), contains('"help"'));
    expect(await prompt('新增一笔账'), contains('"prepare"'));
    service.prefs['model.deepseek'] = 'deepseek-v4-pro';
    expect(service.canPropose, isFalse);
    service.prefs['provider'] = 'moonshot';
    expect(service.canPropose, isFalse);
  });
  test('commands cannot grant access, supply chart values, delete, replace ids or expand a query', () {
    final b = basic();
    const add =
        '{"tool":"prepare","op":"add","flow":"expense","title":"便当","amount":"12.00"}';
    expect(() => ChatRequest.parse(add, b), throwsA(isA<ServiceFailure>()));
    for (final bad in [
      '{"tool":"help","topic":"unlisted"}',
      '{"tool":"help","topic":"backup","open":true}',
      '{"tool":"chart","kind":"pie","data":[1,2]}',
      '{"tool":"chart","kind":"code"}',
      '{"tool":"chart","kind":"line","period":"infinite"}',
      '{"tool":"prepare","op":"delete","match":"午餐"}',
      '{"tool":"prepare","op":"edit","id":"id","match":"午餐","amount":"25"}',
      '{"tool":"prepare","op":"add","title":"午餐","amount":"-1","flow":"expense"}',
      '{"tool":"prepare","op":"add","title":"午餐","amount":"3.01","unit":"JPY","flow":"expense"}',
      '{"tool":"prepare","op":"add","title":"午餐","amount":"30","flow":"transfer"}',
      '{"tool":"prepare","op":"add","title":"午餐","amount":"13","flow":"expense","period":"this_week"}',
      '{"tool":"prepare","op":"edit","title":"午餐","match":"餐饮","approve":true}',
    ]) {
      expect(
        () => ChatRequest.parse(bad, b, review: true),
        throwsA(isA<ServiceFailure>()),
        reason: bad,
      );
    }
    expect(b.records, isEmpty);
  });
  test('edits require an eligible live original, skip refunds and leave the book untouched', () {
    final b = basic();
    final before = b.add(item(2000, day: -1));
    final req = ChatRequest.parse(
      '{"tool":"prepare","op":"edit","match":"午餐","period":"yesterday","amount":"15.50","excludeBudget":true}',
      b,
      review: true,
    ).proposal!;
    expect(req.matches(b, SpendingIndex(b.all)), [before]);
    final preview = req.preview(b, original: before);
    expect((preview.raw, preview.excludeBudget), (1550, true));
    expect((before.raw, b.balance('a')), (2000, 18000));
    b.refund(before, 500, day: 0, time: '11:00', account: 'a');
    expect(req.matches(b, SpendingIndex(b.all)), isEmpty);
    expect(
      () => req.preview(b, original: before),
      throwsA(isA<ServiceFailure>()),
    );
  });
  test('plots use posted totals, histogram counts purchases, a net refund cannot create a negative pie', () {
    final b = basic();
    final purchase = b.add(item(2000, day: -2));
    b.refund(purchase, 500, day: 0, time: '11:00', account: 'a');
    b.add(const Entry(-1, '12:00', '地铁', 500, Kind.train, account: 'b'));
    b.add(item(1000, flow: Flow.income));
    b.transfer('a', 'b', 2500);
    final index = SpendingIndex(b.all);
    LedgerPlot render(ChartKind kind, {int start = -2}) => ChartQuery(
      kind,
      DaySpan(start, 0),
      false,
    ).calculate(b, index, '本周开销').plot!;
    final pie = render(ChartKind.pie);
    expect(pie.points.map((e) => e.value), [1500, 500]);
    final restored = LedgerPlot.restore(jsonDecode(jsonEncode(pie.encode())));
    expect(restored?.points, pie.points);
    expect(render(ChartKind.line).points.map((e) => e.value), [
      2000,
      500,
      -500,
    ]);
    expect(
      render(ChartKind.histogram).points.fold<int>(0, (a, p) => a + p.value),
      2,
    );
    expect(render(ChartKind.pie, start: 0).kind, ChartKind.bar);
    expect(ChartQuery.local(b, '近 7 天支出折线图')!.span.length, 7);
    expect(
      LedgerPlot.restore({
        'kind': 'pie',
        'unit': 'CNY',
        'points': [
          ['x', -2],
        ],
      }),
      isNull,
    );
    expect(
      LedgerPlot.restore({
        'kind': 'line',
        'unit': 'CNY',
        'points': List.filled(5000, ['x', 2]),
      }),
      isNull,
    );
  });
}
