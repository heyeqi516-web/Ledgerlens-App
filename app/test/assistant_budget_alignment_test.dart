import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show ClassicInsights, desktopDigest;
import 'package:ledger/period.dart';
import 'package:ledger/services.dart';

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));

  Json field(LedgerBook b, String selection, {String period = 'this_month'}) {
    final request = ChatRequest.parse(
      '{"fields":["$selection"],"period":"$period"}',
      b,
    );
    return request
        .sections(b, '', request.period, SpendingIndex(b.all), [])
        .values
        .single;
  }

  test(
    'relative budgets follow calendar months but spending retains payday',
    () {
      setBookDay(DateTime(2026, 12, 5));
      final book = LedgerBook.blank()
        ..statementDay = 15
        ..budget = 10000;
      for (final month in [10, 11, 12]) {
        book.add(
          Entry(
            dayOffset(DateTime(2026, month, 3)),
            '12:01',
            '午餐',
            month * 100,
            Kind.food,
            account: '',
          ),
        );
      }
      for (final (q, shift) in [
        ('上上月', -2),
        ('上月', -1),
        ('上个月', -1),
        ('本月', 0),
        ('下月', 1),
      ]) {
        expect(
          book.answer('$q预算还剩多少').span,
          Period.month.at(0, shift: shift),
          reason: q,
        );
      }
      expect(book.answer('上月预算').text, contains('已花 ¥11.00'));
      expect(field(book, 'budget', period: 'last_month')['计入预算的支出'], '¥11.00');
      expect(book.answer('上月支出').span, book.statement(0, shift: -1));
      expect(book.answer('这个月花了多少').span, book.statement(0));
      expect(book.answer('本周预算').action, '每周预算');
    },
  );

  const overseas = Entry(
    0,
    '12:05',
    '海外消费',
    0,
    Kind.market,
    unit: 'USD',
    account: '',
    nativeAmount: 1200,
    quoted: false,
  );
  const lunch = Entry(0, '12:01', '午餐', 1030, Kind.food, account: '');

  test('unknown prices never mean zero or an exact remaining amount', () {
    final b = LedgerBook.blank()
      ..budget = 1000
      ..weekBudget = 1000;
    b.add(overseas, captureQuote: false);
    expect(field(b, 'budget'), {'预算': '¥10.00', '计入预算的支出': '待折合'});
    expect(field(b, 'budget', period: 'this_week')['计入预算的支出'], '待折合');
    expect(
      b.answer('本月预算还剩多少').text,
      allOf(contains('未折合'), isNot(contains('每天可用')), isNot(contains('剩余 ¥'))),
    );
    b.add(lunch);
    b.add(
      const Entry(
        0,
        '14:00',
        '收入',
        3500,
        Kind.pay,
        account: '',
        flow: Flow.income,
      ),
    );
    final summary = field(b, 'summary');
    expect(summary['支出'], '待折合');
    expect(summary['结余'], '待折合');
    expect(summary['收入'], '¥35.00');
    expect(summary.containsKey('预算'), false);
    final cats = field(b, 'categories')['分类支出'] as Map;
    expect(cats.values, unorderedEquals(['¥10.30', '待折合']));
    final stats = SpendingIndex(b.all);
    expect(ClassicInsights(b, stats).find('budget'), isNull);
    final digest = desktopDigest(b, stats, {}, hidden: false);
    expect(
      digest['budgets'][digest['budgetDates'][stamp(today)]]['unavailable'],
      true,
    );
  });

  test(
    'an excluded unpriced purchase leaves exact net budget and advice intact',
    () {
      final b = LedgerBook.blank()..budget = 1000;
      b.add(overseas.copy(excludeBudget: true), captureQuote: false);
      final purchase = b.add(lunch);
      final refund = b.refund(purchase, 10, day: 0, time: '13:45', account: '');
      expect(field(b, 'budget')['计入预算的支出'], '¥10.20');
      expect(field(b, 'summary')['支出'], '待折合');
      expect(b.answer('本月预算').text, contains('超出 ¥0.20'));
      final tip = ClassicInsights(b, SpendingIndex(b.all)).find('budget')!;
      expect(tip.title, '本月已超预算 ¥0.20');
      expect(tip.rows, unorderedEquals([purchase, refund]));
    },
  );

  test('unpriced native amounts become exact in their own reporting unit', () {
    final b = LedgerBook.blank()..budget = 1000;
    b.add(overseas, captureQuote: false);
    b.rates['USD'] = const Quote(5000000, '2026-12-29', 'manual');
    b.base = 'USD';
    b.touch();
    expect(field(b, 'budget')['计入预算的支出'], r'$12.00');
    expect(field(b, 'summary')['支出'], r'$12.00');
    expect(
      ClassicInsights(b, SpendingIndex(b.all)).find('budget')!.title,
      r'本月已超预算 $10.00',
    );
  });

  test(
    'the outbound request never uses zero in place of missing budget prices',
    () async {
      final b = LedgerBook.blank()..budget = 1000;
      b.add(overseas, captureQuote: false);
      final online = OnlineServices(
        {'provider': 'deepseek', 'model.deepseek': 'deepseek-flash'},
        token: (_) async => 'fake',
        transport: (url, headers, body) async {
          final messages = body!['messages'] as List;
          expect(
            messages.first['content'],
            allOf(contains('不能按零计算'), contains('不推算剩余')),
          );
          final payload = jsonDecode(messages.last['content']) as Map;
          expect(payload['计入预算的支出'], '待折合');
          expect(payload.toString(), isNot(contains('¥0.00')));
          return {
            'choices': [
              {
                'message': {'content': '未折合'},
              },
            ],
          };
        },
      )..setAllowed(Online.chat, true);
      addTearDown(online.close);
      expect(
        await online.answerOnline({'问题': '预算还剩多少', ...field(b, 'budget')}),
        '未折合',
      );
    },
  );

  test('asset summaries indicate missing quotes without exposing accounts', () {
    final b = LedgerBook.blank();
    b.accounts.add(Account('usd', '旅行卡', 5000, unit: 'USD'));
    final assets = field(b, 'assets');
    expect(assets.keys, ['资产汇总']);
    expect(assets['资产汇总']['说明'], contains('仅汇总已折合账户'));
    expect(assets.toString(), isNot(contains('旅行卡')));
    expect(assets.toString(), isNot(contains('USD')));
    b.rates['USD'] = const Quote(5000000, '2026-12-29', 'manual');
    b.touch();
    expect(field(b, 'assets')['资产汇总']['说明'], isNull);
  });

  test('estimated postings carry the estimate marker only where relevant', () {
    final b = LedgerBook.blank()..budget = 1000;
    b.add(lunch, captureQuote: false);
    b.rates['USD'] = const Quote(5000000, '2026-12-29', 'manual');
    b.base = 'USD';
    b.touch();
    expect(field(b, 'budget')['计入预算的支出'], r'≈$2.06');
    final summary = field(b, 'summary');
    expect(summary['支出'], r'≈$2.06');
    expect(summary['收入'], r'$0.00');
    expect((field(b, 'categories')['分类支出'] as Map).values.single, r'≈$2.06');
    expect(b.answer('本月预算').text, contains(r'超出 ≈$0.06'));
    expect(
      ClassicInsights(b, SpendingIndex(b.all)).find('budget')!.title,
      r'本月已超预算 ≈$0.06',
    );
  });
}
