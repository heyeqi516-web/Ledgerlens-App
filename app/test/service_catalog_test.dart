import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Flow;
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show Amount, device, resolvedMark, Overview;

import 'pass_test.dart' show png;

import 'bills_test.dart' show start, by, hit, pop;

Future<void> search(WidgetTester t, String text) async {
  await t.enterText(by('service-search'), text);
  await t.pumpAndSettle();
}

Future<void> pick(WidgetTester t, String name) async {
  await hit(t, by('select-service-$name'));
}

String field(WidgetTester t, String key) => t
    .widget<EditableText>(
      find.descendant(of: by(key), matching: find.byType(EditableText)),
    )
    .controller
    .text;

(int, String) amount(WidgetTester t) {
  final widget = t.widget<Amount>(
    find.descendant(of: by('bill-amount'), matching: find.byType(Amount)),
  );
  return (widget.fen, widget.unit);
}

void main() {
  setUp(() => setBookDay(sampleDay));
  testWidgets(
    'an alias rename keeps its own mark, and masked plans reveal no price option',
    (t) async {
      final b = await start(t, '周期账单');
      final mobile = b.plans.values.firstWhere((p) => p.title == '中国移动话费');
      final named = mobile.copy(title: '中国移动话费 · 家庭');
      b.replace(mobile, named);
      b.setTitleMark(named.title, png);
      final dynamic owner = t.state(find.byType(Overview, skipOffstage: false));
      owner.change(() => owner.hidden = true);
      await t.pumpAndSettle();
      await hit(t, by('bill-row-${mobile.id}'));
      await hit(t, by('bill-edit'));
      expect(find.text('常见套餐'), findsNothing);
      expect(find.textContaining('58.00', findRichText: true), findsNothing);
      await t.enterText(
        find.descendant(
          of: by('bill-alias'),
          matching: find.byType(EditableText),
        ),
        '家里',
      );
      await t.pumpAndSettle();
      const renamed = '中国移动话费 · 家里';
      expect(b.titleMarks[renamed], isNull);
      await hit(t, by('bill-save'));
      expect(b.plans[mobile.id]!.title, renamed);
      expect(b.titleMarks[renamed], png);
      expect(b.titleMarks[named.title], png);
      expect(b.plans[mobile.id]!.raw, mobile.raw);
    },
  );
  testWidgets(
    'Gemini uses the shared picker and keeps artwork in the draft until saved',
    (t) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        device,
        (call) async => call.method == 'pickEmblem' ? png : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(device, null));
      final book = await start(t, '加账单', narrow: true);
      final ids = book.plans.keys.toSet();
      await search(t, 'Gemini');
      await pick(t, 'Gemini');
      expect(field(t, 'bill-name'), 'Google AI Pro');
      await hit(t, by('bill-mark'));
      expect(field(t, 'mark-query'), 'Gemini');
      await hit(t, by('mark-photo'));
      expect(resolvedMark(book, 'Google AI Pro'), isNull);
      await hit(t, by('bill-date-1'));
      expect(by('bill-save').hitTestable(), findsOneWidget);
      await hit(t, by('bill-save'));
      final bill = book.plans.values.singleWhere((p) => !ids.contains(p.id));
      expect(resolvedMark(book, bill.title), png);
      expect((bill.raw, bill.unit), (1999, 'USD'));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'game filters use regions; aliases, punctuation and back preserve the query',
    (t) async {
      final book = await start(t, '游戏充值', narrow: true);
      final before = (book.records.length, book.plans.length);
      String count(String group) =>
          t.widget<Text>(by('catalog-count-$group')).data!;
      expect(count('国服'), '96');
      await hit(t, by('catalog-filter-二次元'));
      expect(count('国服'), '61');
      await search(t, '星铁');
      expect(by('select-service-崩坏：星穹铁道'), findsOneWidget);
      await pick(t, '崩坏：星穹铁道');
      expect(find.text('列车补给凭证'), findsOneWidget);
      await pop(t);
      expect(field(t, 'service-search'), '星铁');
      await hit(t, by('catalog-filter-热门'));
      expect(by('select-service-崩坏：星穹铁道'), findsNothing);
      expect(by('service-new-expense'), findsOneWidget);
      await hit(t, by('service-clear'));
      expect(count('国服'), '35');
      await pick(t, '王者荣耀');
      expect(by('game-auto-monthly'), findsNothing);
      expect(by('tier-充值档位-118'), findsOneWidget);
      expect(find.text('3480点券'), findsOneWidget);
      await pop(t);
      await search(t, 'ＰＯＫＥＭＯＮ go');
      expect(count('国际服'), '1');
      await pick(t, 'Pokémon GO');
      expect(by('tier-充值档位-0.99'), findsOneWidget);
      expect(find.text('100 PokéCoins'), findsOneWidget);
      await pop(t);
      expect(field(t, 'service-search'), 'ＰＯＫＥＭＯＮ go');
      expect((book.records.length, book.plans.length), before);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'tapping a pass amount opens a one-off expense, never a recurring plan',
    (t) async {
      final book = await start(t, '游戏充值');
      final initial = book.plans.length;
      final ids = book.records.keys.toSet();
      await pick(t, '原神');
      await hit(t, by('tier-月卡-30'));
      expect(by('bill-save'), findsNothing);
      expect(by('key-完成'), findsOneWidget);
      expect(find.text('空月祝福'), findsOneWidget);
      expect(book.records.length, ids.length);
      await hit(t, by('key-完成'));
      final item = book.records.values.singleWhere((e) => !ids.contains(e.id));
      expect(
        (item.title, item.note, item.raw, item.categoryId, item.flow),
        ('原神', '空月祝福', 3000, 'music', Flow.expense),
      );
      expect(book.plans.length, initial);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'game membership navigation skips purchase tiers and a blank plan invents no price',
    (t) async {
      final book = await start(t, '加账单');
      final before = book.plans.length;
      await hit(t, find.text('游戏月卡'));
      await pick(t, '原神');
      expect(by('game-tiers'), findsNothing);
      expect(field(t, 'bill-name'), '原神 月卡');
      expect(amount(t), (3000, 'CNY'));
      expect(find.text('每 30 天'), findsOneWidget);
      await pop(t);
      expect(find.text('游戏月卡'), findsOneWidget);
      await hit(t, by('catalog-filter-热门'));
      await pick(t, '王者荣耀');
      expect(field(t, 'bill-name'), '王者荣耀');
      expect(amount(t), (0, 'CNY'));
      expect(find.text('常见套餐'), findsNothing);
      await pop(t);
      await pop(t);
      expect(find.text('添加周期账单'), findsOneWidget);
      expect(book.plans.length, before);
      expect(t.takeException(), isNull);
    },
  );

  for (final (game, query, code, raw, tier, note) in [
    ('雀魂', '雀魂', 'USD', 99, '0.99', '60 Jade'),
    ('Fate/Grand Order', '日服 fgo', 'JPY', 480, '480', '聖晶石 5個'),
  ]) {
    testWidgets(
      'one-off $code price uses the chosen account and minor units exactly',
      (t) async {
        final book = await start(t, '游戏充值');
        book.options['recent'] = '支付宝';
        final ids = book.records.keys.toSet();
        final expected = book.convert(raw, code);
        expect(expected, isNotNull);
        await search(t, query);
        await pick(t, game);
        await hit(t, by('tier-充值档位-$tier'));
        expect(find.text(note), findsOneWidget);
        await hit(t, by('key-完成'));
        final item = book.records.values.singleWhere(
          (e) => !ids.contains(e.id),
        );
        expect(
          (item.title, item.unit, item.raw, item.fen, item.account),
          (game, 'CNY', expected, expected, '支付宝'),
        );
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'a multi-tier game renews the selected membership every 30 days',
    (t) async {
      final book = await start(t, '游戏充值', narrow: true);
      final ids = book.plans.keys.toSet();
      await search(t, 'Roblox');
      await pick(t, 'Roblox');
      await hit(t, by('game-auto-monthly'));
      expect(amount(t), (499, 'USD'));
      await hit(t, by('bill-package-toggle'));
      await hit(t, by('bill-package-1'));
      expect(amount(t), (999, 'USD'));
      await hit(t, by('bill-date-1'));
      await hit(t, by('bill-save'));
      final item = book.plans.values.singleWhere((e) => !ids.contains(e.id));
      expect(
        (item.raw, item.unit, item.repeat, item.note),
        (999, 'USD', Repeat.every30Days, 'Roblox Premium 1000 One Month'),
      );
      expect(book.occurrences(item, 0, 65).map((e) => e.day), [1, 31, 61]);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'the bottom of a tall game sheet remains usable with large type',
    (t) async {
      final book = await start(t, '游戏充值', narrow: true);
      final ids = book.records.keys.toSet();
      await search(t, '每月宝石');
      await pick(t, '公主连结：Re:Dive');
      await hit(t, by('tier-礼包-518'));
      expect(find.text('每月宝石优惠'), findsOneWidget);
      await hit(t, by('key-完成'));
      final item = book.records.values.singleWhere((e) => !ids.contains(e.id));
      expect((item.raw, item.unit, item.note), (51800, 'CNY', '每月宝石优惠'));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'a TWD item uses its currency precision and leaves no charge on back',
    (t) async {
      final book = await start(t, '游戏充值');
      final before = book.records.length;
      await search(t, '代号鸢');
      await pick(t, '代号鸢');
      expect(find.text(r'NT$170'), findsNWidgets(2));
      expect(by('tier-礼包-170'), findsOneWidget);
      await pop(t);
      expect(book.records.length, before);
      expect(field(t, 'service-search'), '代号鸢');
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('a missing conversion cannot charge the yen face value in CNY', (
    t,
  ) async {
    final book = await start(t, '游戏充值');
    book.options['recent'] = '支付宝';
    book.rates.remove('JPY');
    final before = book.records.length;
    await search(t, '日服 FGO');
    await pick(t, 'Fate/Grand Order');
    await hit(t, by('tier-充值档位-480'));
    await hit(t, by('key-完成'));
    expect(by('key-完成'), findsOneWidget);
    expect(book.records.length, before);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'full Japanese title and publisher search can find shortened labels',
    (t) async {
      await start(t, '游戏充值', narrow: true);
      await search(t, 'Magia Exedra');
      await pick(t, '小圆');
      expect(find.text('魔法少女小圆 Magia Exedra'), findsOneWidget);
      expect(by('tier-充值档位-4900'), findsOneWidget);
      await pop(t);
      await search(t, 'Bandai Namco 日服');
      expect(by('select-service-航海王'), findsOneWidget);
      expect(by('select-service-航海王热血航线'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'alternate annual plan and manual service use different form defaults',
    (t) async {
      final book = await start(t, '加账单', narrow: true);
      final before = book.plans.length;
      await search(t, 'cn2 gia');
      await pick(t, '搬瓦工');
      expect(amount(t), (4999, 'USD'));
      await hit(t, by('bill-package-toggle'));
      await hit(t, by('bill-package-1'));
      expect(field(t, 'bill-name'), 'CN2 GIA-E 年付');
      expect(amount(t), (16999, 'USD'));
      await pop(t);
      await search(t, 'JetBrains');
      await pick(t, 'JetBrains');
      expect(amount(t), (0, 'CNY'));
      expect(find.text('常见套餐'), findsNothing);
      await hit(t, by('bill-save'));
      expect(find.text('请填写金额'), findsOneWidget);
      expect(book.plans.length, before);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'annual preset updates the title, interval and price; cancelled form can resume',
    (t) async {
      final book = await start(t, '加账单', narrow: true);
      final ids = book.plans.keys.toSet();
      await search(t, 'Anthropic');
      await pick(t, 'Claude');
      expect(field(t, 'bill-name'), 'Claude Pro');
      expect(amount(t), (2000, 'USD'));
      await hit(t, by('bill-package-toggle'));
      await hit(t, by('bill-package-3'));
      await hit(t, by('bill-package-toggle'));
      expect(by('bill-package-3'), findsOneWidget);
      expect(by('bill-package-0'), findsNothing);
      expect(field(t, 'bill-name'), 'Claude Pro 年付');
      expect(amount(t), (20000, 'USD'));
      await hit(t, by('bill-date-1'));
      await pop(t);
      expect(field(t, 'service-search'), 'Anthropic');
      expect(book.plans.length, ids.length);
      await hit(t, find.text('接着填'));
      expect(field(t, 'bill-name'), 'Claude Pro 年付');
      expect(amount(t), (20000, 'USD'));
      await hit(t, by('bill-save'));
      final bill = book.plans.values.singleWhere((p) => !ids.contains(p.id));
      expect(
        (bill.day, bill.unit, bill.raw, bill.repeat, bill.subtype),
        (1, 'USD', 20000, Repeat.yearly, 'AI 工具'),
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'storage packages can be searched by alternate title and changed without saving',
    (t) async {
      final book = await start(t, '加账单');
      final before = book.plans.length;
      await search(t, 'iCloud 2TB');
      await pick(t, 'iCloud+');
      expect(field(t, 'bill-name'), 'iCloud+ 200GB');
      expect(amount(t), (2100, 'CNY'));
      await hit(t, by('bill-package-toggle'));
      await hit(t, by('bill-package-1'));
      expect(field(t, 'bill-name'), 'iCloud+ 2TB');
      expect(amount(t), (6800, 'CNY'));
      await pop(t);
      expect(book.plans.length, before);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'an unmatched search retains letter case for expenses and income',
    (t) async {
      final book = await start(t, '加账单', narrow: true);
      final before = book.plans.length;
      const name = 'Workshop 5G-Xtra';
      await search(t, name);
      expect(find.text('添加周期支出'), findsOneWidget);
      expect(find.text('添加周期收入'), findsOneWidget);
      expect(
        find.descendant(
          of: by('service-new-income'),
          matching: find.textContaining('自动记'),
        ),
        findsNothing,
      );
      await hit(t, by('service-new-expense'));
      expect(field(t, 'bill-name'), name);
      expect(find.text('下次扣款'), findsOneWidget);
      await pop(t);
      await hit(t, by('service-new-income'));
      expect(field(t, 'bill-name'), name);
      expect(find.text('下次收款'), findsOneWidget);
      await pop(t);
      expect(field(t, 'service-search'), name);
      expect(book.plans.length, before);
      expect(t.takeException(), isNull);
    },
  );
}
