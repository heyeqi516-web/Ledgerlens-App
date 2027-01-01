import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';

import 'book_test.dart' show basic;

void main() {
  late LedgerBook book;
  List<ReceiptScan> read(String text) => ReceiptScan.parse(book, text);
  setUp(() {
    setBookDay(sampleDay);
    book = basic();
  });
  tearDown(() => setBookDay(sampleDay));

  test(
    'unknown card tails never fall back to a different card at the same bank',
    () {
      book.accounts.add(Account('bank', '工资卡', 0, bank: '测试银行'));
      book.accounts.add(Account('other', '备用卡', 0, bank: '测试银行', tail: '1179'));
      final receipt = read('支付成功\n实付 23.16\n支付方式 测试银行储蓄卡(9517)').single;
      expect(receipt.draft.account, isEmpty);
    },
  );
  test('expense in CNY uses the signed settlement, not prices or FX rates', () {
    final hit = read('''
09:34
全部账单
가상상점 Ltd
-8.82
原价 9.50人民币 (1200韩元)
市场汇率 1韩元 = 0.007300人民币
优惠 0.68人民币
当前状态 支付成功
支付时间 2025年5月6日 08:33:51
商户主体 가상상점 Ltd
交易单号 90000000000000000001234
''').single;
    expect(hit.draft.amount, 882);
    expect(hit.draft.title, '가상상점 Ltd');
    expect(hit.draft.day, dayOffset(DateTime(2025, 5, 6)));
    expect(hit.draft.clock, '08:33');
    expect(hit.hasDate, isTrue);
    expect(hit.inferredYear, isFalse);
    expect(hit.hasTime, isTrue);
    expect(hit.uncertainFlow, isFalse);
  });

  test(
    'separate notifications, dual clock formats, missing and masked merchants',
    () {
      book.accounts.add(Account('test', '常用卡', 0, bank: '测试银行', tail: '3579'));
      final hits = read('''
微信支付
查看账单详情
6月15日 上午10:32
山野茶坊
付款金额
￥ 196.53
支付方式 测试银行信用卡(3579)
查看账单详情
6月24日 下午15:19
微信支付凭证
付款金额
帮助中心
￥76.00 支付有优惠
支付方式 测试银行信用卡(1357)
查看账单详情
''');
      expect(hits.map((s) => s.draft.amount), [19653, 7600]);
      expect(hits.map((s) => s.draft.title), ['山野茶坊', '']);
      expect(hits.map((s) => s.draft.clock), ['10:32', '15:19']);
      expect(hits.map((s) => s.draft.account), ['test', '']);
      expect(hits.map((s) => dateAt(s.draft.day)), [
        DateTime(2026, 6, 15),
        DateTime(2026, 6, 24),
      ]);
      expect(
        hits.every((s) => s.hasDate && s.inferredYear && !s.uncertainFlow),
        isTrue,
      );
    },
  );

  test(
    'heading amount wins over original item price, coupon and advertising',
    () {
      final hit = read('''
20:17
4G
完成
支 付 成 功
¥12.90
北区拌面  ¥ 13.00
天天返活动红包 -¥0.10
交易方式 花呗
支付有福利
9.9元 超值早餐
订单号 123456789
''').single;
      expect(hit.draft.amount, 1290);
      expect(hit.draft.title, '北区拌面');
      expect(hit.hasDate, isFalse);
      expect(hit.hasTime, isFalse);
      expect(hit.uncertainFlow, isFalse);
    },
  );

  for (final withDates in [true, false]) {
    test('ledger rows keep signs and ordering, dates=$withDates', () {
      final lines = [
        '6:21',
        '全部 服务中 待评价',
        '本月',
        '支出 ¥294.00 收入 ¥500.00 月账单',
        'O 发普通红包 -159.00',
        '人情来往',
        if (withDates) '07-12 08:53',
        'O 收到普通红包 +163.00',
        '人情往来',
        if (withDates) '07-11 22:12',
        '发普通红包 -135.00',
        '人情往来',
        if (withDates) '07-11 14:25',
        '转账-对方 +92.00',
        '其他',
        if (withDates) '07-11 07:00',
        '收到普通红包 +195.00',
        '人情往来',
        if (withDates) '07-09 08:21',
        '账单 统计',
      ];
      final hits = read(lines.join('\n'));
      expect(hits.map((s) => s.draft.amount), [
        15900,
        16300,
        13500,
        9200,
        19500,
      ]);
      expect(hits.map((s) => s.draft.income), [false, true, false, true, true]);
      expect(hits.map((s) => s.draft.title), [
        '发普通红包',
        '收到普通红包',
        '发普通红包',
        '转账-对方',
        '收到普通红包',
      ]);
      expect(hits.map((s) => s.uncertainFlow), [
        false,
        false,
        false,
        true,
        false,
      ]);
      expect(hits[3].warning, contains('转账'));
      expect(
        hits.every(
          (s) => s.inferredYear == withDates && s.hasTime == withDates,
        ),
        isTrue,
      );
      if (withDates) {
        expect(hits.map((s) => s.draft.clock), [
          '08:53',
          '22:12',
          '14:25',
          '07:00',
          '08:21',
        ]);
      }
    });
  }

  test('a signed detail and a masked payee have distinct provenance', () {
    final detail = read('''
10:33
账单详情
新叶生鲜
-27.50
交易成功
支付时间 2024-08-19 21:13:45
付款方式 余额宝
商品说明 新叶生鲜当面付款
收款方全称 虚构连锁店有限公司
支付有福利
9.9 元 早餐
''').single;
    expect(detail.draft.amount, 2750);
    expect(detail.draft.title, '新叶生鲜');
    expect(detail.draft.clock, '21:13');
    expect(detail.draft.day, dayOffset(DateTime(2024, 8, 19)));
    final payee = read('14:39\n支付成功\n*103.00\n收款方\n快乐店(**虚)').single;
    expect(payee.draft.title, '快乐店(**虚)');
    expect(payee.draft.amount, 10300);
    expect(payee.hasTime, isFalse);
    final sparse = read('9:15\n支付成功\n*103.00\n2\n快乐店(*虚 )').single;
    expect(sparse.draft.title, '快乐店(*虚)');
    expect(sparse.draft.amount, 10300);
  });

  test(
    'notification delimiters survive damaged currency marks and missing labels',
    () {
      final hits = read('''
查看账单详情
190.33
测试银行信用卡
查看账单详情
微信支付凭证
帮助中心
关 76 00 支付有优惠
测试银行信用卡
查看账单详情
''');
      expect(hits.map((s) => s.draft.amount), [19033, 7600]);
      expect(hits.every((s) => !s.hasDate && !s.hasTime), isTrue);
    },
  );

  test(
    'missing settlement never borrows a coupon, ID or crossed out amount',
    () {
      final incomplete = read('支付成功\n原价\n¥30.00\n优惠\n-¥5.00\n交易单号\n12345678')
          .single;
      expect(incomplete.draft.incomplete, isTrue);
      expect(incomplete.draft.candidates, isEmpty);
      final one = read('支付失败\n-10.00\n支付成功\n-15.00').single;
      expect(one.draft.amount, 1500);
      final explicit = read('付款金额:１２.００元 优惠:3.00元').single;
      expect(explicit.draft.amount, 1200);
      expect(explicit.draft.transcript, isNull);
    },
  );

  test(
    'time is separate from the status bar and date rollover is explicit',
    () {
      setBookDay(DateTime(2027, 1, 4));
      final parsed = read('10:25\n12月29日 下午3:08\n付款金额\n¥22.30').single;
      expect(dateAt(parsed.draft.day), DateTime(2026, 12, 29));
      expect(parsed.inferredYear, isTrue);
      expect(parsed.draft.clock, '15:08');
      final invalid = read('交易成功\n-20.50\n交易时间 2026-02-30 09:55:01').single;
      expect(invalid.hasDate, isFalse);
      expect(invalid.warning, contains('日期'));
      expect(invalid.draft.clock, '09:55');
      final time = read('6:23\n支付成功\n¥12.00\n支付时间\n12:05').single;
      expect(time.hasDate, isFalse);
      expect(time.hasTime, isTrue);
      expect(time.draft.clock, '12:05');
      final sameDay = read('支付成功\n实付 19元\n交易时间 2027.01.04 07:59').single;
      expect(sameDay.hasDate, isTrue);
      expect(sameDay.draft.day, 0);
      expect(sameDay.inferredYear, isFalse);
    },
  );

  test(
    'OCR spacing and a damaged time label do not merge separate purchases',
    () {
      final receipt = read(
        '9:21\n全部账单\n-7.76\n当前 屎 态 支付 成 功\n支付 讲 闻 2025 年 5 月 5 日 09:33:53',
      ).single;
      expect(receipt.draft.amount, 776);
      expect(receipt.draft.clock, '09:33');
      expect(dateAt(receipt.draft.day), DateTime(2025, 5, 5));
      final two = read(
        '6 月 18 日 上 午 10:17\n付款 金额\n¥197.73\n6 月 26 日 下 午 15:18\n微 信 支 付 凭 证\n付款 金额\n¥83.00',
      );
      expect(two.map((r) => r.draft.amount), [19773, 8300]);
      expect(two.map((r) => r.draft.clock), ['10:17', '15:18']);
      final promo = read(
        '支付 成 功\n¥17.90\n北 家 拌 面 ¥18.00\n天 天 返 活动 红包 -¥0.10\n交易 方式 花 鹃',
      ).single;
      expect(promo.draft.title, '北家拌面');
      expect(promo.draft.amount, 1790);
      final list = read(
        '支出 Y 200.00 收入 300.00\n星野食堂 -10.00\n07-19 08:53\n图书店 +31.00\n07-13 23:11\n转账 同学 +10.00\n07-11 10:05',
      );
      expect(list.map((r) => r.draft.amount), [1000, 3100, 1000]);
      expect(list.map((r) => r.draft.clock), ['08:53', '23:11', '10:05']);
      expect(list.last.uncertainFlow, isTrue);
      final simple = read('-27.50\n交易 成 功\n支付 时 间 2024-08-07 21:18:45').single;
      expect(simple.draft.amount, 2750);
      expect(simple.draft.clock, '21:18');
      expect(read('支付 成 功\n¥104.00').single.draft.amount, 10400);
    },
  );

  test('compact OCR timestamps split, but plain identifiers stay intact', () {
    final list = read('账单\n面包 -8.50\n07-1408:33\n收入补贴 +110.50\n07-1313:05');
    expect(list.map((e) => e.draft.clock), ['08:33', '13:05']);
    expect(list.every((s) => s.inferredYear), isTrue);
    expect(read('付款金额 ¥21.00\n流水号 1007-1408:33').single.hasDate, isFalse);
  });

  test('unclear FX price requires a manual check of the isolated payment', () {
    final one = read(
      '账单详情\n[]1Ab\n-7.55\n1800韩元)\n市场汇率 1韩元=0.005人民币\n支付成功\n商家全称 ]A Local Transit',
    ).single;
    expect(one.draft.amount, 755);
    expect(one.warning, contains('人民币'));
    expect(one.draft.title, 'Local Transit');
    expect(read('支付成功\n-1799.00韩元\n汇率 0.005人民币'), isEmpty);
    expect(read('支付成功\n韩元\n-1799.00\n汇率 0.005人民币'), isEmpty);
  });

  test('labels are not merchants, category hints respect prior rules', () {
    for (final word in ['实付', '实收', '实付金额', '实际付款']) {
      final hit = read('支付成功\n$word 15.25\n支付时间 2025-03-05 10:25').single;
      expect(hit.draft.title, isEmpty, reason: word);
    }
    const text = '支付成功\n北街餐厅\n实付 15.00';
    expect(read(text).single.draft.category?.id, 'food');
    book.setMerchantRule('北街餐厅', MerchantMemory.off);
    expect(read(text).single.draft.category, isNull);
  });

  test('legacy explicit amounts and ambiguous drafts remain editable', () {
    final withDiscount = read('支付成功\n付款金额 ¥25.30\n优惠 ¥2.20\n实付金额:23.10元')
        .single;
    expect(withDiscount.draft.amount, 2310);
    expect(read('账单详情\n支出\n¥582.00\n收入\n¥488.00'), isEmpty);
    final d = read(
      '支付成功\n订单金额 ¥30.00\n优惠 ¥5.00\n实付\n￥ 25.00\n商家：瑞幸咖啡\n交易时间 2026年12月28日 17:58:03\n订单号 90000000',
    ).single.draft;
    expect((d.amount, d.title, d.day, d.clock), (2500, '瑞幸咖啡', -1, '17:58'));
    expect(read('支付成功\n-36.00').single.draft.amount, 3600);
    final ambiguous = read('支付成功 ¥20.00 ¥60.00').single.draft;
    expect(ambiguous.amount, 0);
    expect(ambiguous.candidates, [2000, 6000]);
    expect(read('支付成功\n商家：测试茶坊').single.draft.incomplete, isTrue);
    expect(read('收款成功\n¥13.00').single.draft.income, isTrue);
    expect(book.records, isEmpty);
  });

  test('unrelated images, reversals, declines and unsupported currencies do not post', () {
    for (final message in [
      '',
      '广告\n9.99元',
      '便当 ¥20.00',
      '订单号 99999999',
      '支付失败 ¥20.00',
      '交易成功\n退款 ¥20.00',
      '转账 ¥40.00',
      '待付款 实付20元',
      '支付成功 USD 30.00',
      '支付成功\n日元¥1200.00',
      '账单详情\n本月\n支出￥262.30\n收入￥500.00',
    ]) {
      expect(read(message), isEmpty, reason: message);
    }
  });
}
