import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show Overview, device;
import 'package:ledger/storage.dart';
import 'package:ledger/services.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'classic_ui_test.dart' show openAction, back;
import 'overview_test.dart' show boot;
import 'entry_parity_test.dart' show reopenEntryBook;
import 'posting_test.dart' show tap;

Finder _by(String key) => find.byKey(Key(key));
dynamic _owner(WidgetTester t) => t.state(find.byType(Overview));
LedgerBook _book(WidgetTester t) => _owner(t).book as LedgerBook;

Future<void> _boot(WidgetTester t) async {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(device, (call) async {
    if (call.method == 'secret' && call.arguments['operation'] == 'exists') {
      return false;
    }
    return null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(device, null));
  await boot(t, classic: true, size: const Size(360, 745));
}

Future<void> _searchMenu(WidgetTester t, String title) async {
  await tap(t, const Key('dock-search'));
  await t.enterText(_by('global-query'), title);
  await t.pumpAndSettle();
  await tap(t, Key('action-$title'));
}

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));

  testWidgets(
    'pinned results, edit and undo share the same saved transactions',
    (t) async {
      await _boot(t);
      final b = _book(t);
      final row = b.postEntry(
        const Entry(
          0,
          '09:03',
          '微光餐厅',
          2000,
          Kind.food,
          account: '',
          categoryId: 'food',
        ),
      );
      await tap(t, const Key('dock-search'));
      await t.enterText(_by('global-query'), '微光餐厅');
      await t.pumpAndSettle();
      Future<void> press(String label) async {
        await t.tap(find.text(label).last);
        await t.pumpAndSettle();
      }

      await tap(t, const Key('search-options'));
      await press('保存筛选');
      expect(b.options['search.pins'], ['微光餐厅']);
      await tap(t, const Key('search-options'));
      await press('批量编辑');
      await tap(t, Key('select-${row.id}'));
      await press('排除预算');
      expect(b.records[row.id]!.excludeBudget, false);
      await press('确认修改');
      expect(b.records[row.id]!.excludeBudget, true);
      await press('撤销');
      expect(b.records[row.id]!.excludeBudget, false);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'F44 amount search and the monthly assistant agree after one quick entry and undo',
    (t) async {
      await _boot(t);
      final b = _book(t);
      await tap(t, const Key('dock-search'));
      await t.enterText(_by('global-query'), '15.90');
      await t.pumpAndSettle();
      expect(find.textContaining('15 笔 · 支出 ¥238.50'), findsOneWidget);
      await back(t);
      await tap(t, const Key('drawer-grip'));
      final coffee = b.templates.firstWhere(
        (item) => item.active && item.entry.raw == 1590,
      );
      await tap(t, Key('quick-${coffee.entry.id}'));
      final answer = b.answer('这个月花了多少？');
      expect(answer.rows.length, 161);
      final hits = FinderIndex(b).filter('15.90').actual;
      expect((hits.length, hits.sum(Flow.expense)), (16, 25440));
      expect(
        answer.text,
        allOf(
          contains('13,105.16'),
          contains('23,717.30'),
          contains('10,612.14'),
        ),
      );
      await tap(t, '撤销');
      final reset = b.answer('这个月花了多少？');
      expect(reset.rows.length, 160);
      expect(reset.text, allOf(contains('13,089.26'), contains('10,628.04')));
      await t.pump(const Duration(milliseconds: 500));
      await tap(t, Key('quick-${coffee.entry.id}'));
      await tap(t, const Key('drawer-grip'));
      await tap(t, const Key('dock-search'));
      await t.enterText(_by('global-query'), '15.90');
      await t.pumpAndSettle();
      expect(find.textContaining('16 笔 · 支出 ¥254.40'), findsOneWidget);
    },
  );

  testWidgets(
    'F44 keyboard return honours the latest search before a large ledger has settled',
    (t) async {
      await _boot(t);
      final b = _book(t);
      for (int i = 0; i < 1050; i++) {
        b.add(Entry(-110, '07:00', '导入行$i', 500, Kind.food, account: ''));
      }
      b.add(const Entry(0, '14:30', '南山甲店', 2100, Kind.food, account: ''));
      b.add(const Entry(0, '14:31', '南山乙店', 2600, Kind.food, account: ''));
      await tap(t, const Key('dock-search'));
      final field = _by('global-query');
      await t.enterText(field, '南山甲店');
      await t.pump(const Duration(milliseconds: 160));
      expect(find.text('南山甲店'), findsWidgets);
      await t.enterText(field, '南山乙店');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      expect(find.text('再记一笔'), findsOneWidget);
      expect(find.text('南山乙店'), findsWidgets);
      expect(find.text('南山甲店'), findsNothing);
      await back(t);
      expect(find.textContaining('支出 ¥26.00'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F44 F45 submitting empty or whitespace text cannot start an expense',
    (t) async {
      await _boot(t);
      await tap(t, const Key('dock-search'));
      final field = _by('global-query');
      await t.enterText(field, '   ');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      expect(field, findsOneWidget);
      expect(_by('merchant'), findsNothing);
      expect(_by('action-记支出'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'exact command stays above matching transactions and handles return',
    (t) async {
      await _boot(t);
      final b = _book(t);
      for (var i = 0; i < 35; i++) {
        b.add(Entry(-i, '08:30', '测试转账备注', 100, Kind.market, account: ''));
      }
      await tap(t, const Key('dock-search'));
      await t.enterText(_by('global-query'), '转账');
      await t.pumpAndSettle();
      expect(_by('action-转账').hitTestable(), findsOneWidget);
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      expect(_by('from'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F44 all matching rows count while a separate plan stays excluded',
    (t) async {
      await _boot(t);
      final b = _book(t);
      b.add(const Entry(-44, '06:20', '独立早餐台', 11111, Kind.food, account: ''));
      for (int i = 0; i < 40; i++) {
        b.add(Entry(-i, '07:00', '独立早餐台', 200, Kind.food, account: ''));
      }
      b.add(
        const Entry(
          1,
          '07:00',
          '独立早餐台',
          1800,
          Kind.food,
          account: '',
          flow: Flow.planned,
        ),
      );
      await tap(t, const Key('dock-search'));
      await t.enterText(_by('global-query'), '独立早餐台');
      await t.pumpAndSettle();
      expect(find.textContaining('41 笔 · 支出 ¥191.11'), findsOneWidget);
      final list = find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .last;
      await t.scrollUntilVisible(find.text('周期账单'), 360, scrollable: list);
      expect(find.text('周期账单'), findsOneWidget);
      expect(find.text('¥18.00'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F44 separated dates and month aliases use date filters in classic search',
    (t) async {
      await _boot(t);
      final b = _book(t);
      b.add(const Entry(-33, '08:33', '西街面包测试', 996, Kind.food, account: ''));
      b.add(const Entry(0, '09:00', '东街面包测试', 197, Kind.food, account: ''));
      await tap(t, const Key('dock-search'));
      final field = _by('global-query');
      for (final q in ['2026/11/26', '2026.11.26', '上个月 西街面包测试']) {
        await t.enterText(field, q);
        await t.pumpAndSettle();
        expect(find.text('西街面包测试'), findsOneWidget, reason: q);
        expect(find.text('东街面包测试'), findsNothing, reason: q);
      }
    },
  );

  testWidgets(
    'F45 return on all settings preserves the search just like tapping its shortcut',
    (t) async {
      await _boot(t);
      await tap(t, const Key('dock-search'));
      await t.enterText(_by('global-query'), '全部设置');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      expect(_by('book-settings'), findsOneWidget);
      await back(t);
      expect(t.widget<TextField>(_by('global-query')).controller!.text, '全部设置');
      expect(_by('action-全部设置'), findsOneWidget);
      await back(t);
      expect(_by('deck'), findsOneWidget);
    },
  );

  testWidgets(
    'F49 price sheet grips dismiss through the route without saving',
    (t) async {
      await _boot(t);
      final b = _book(t);
      final price = b.rate('BTC'), base = b.base;
      const grip = Key('receipt-close');
      await _searchMenu(t, '汇率与币价');
      await tap(t, const Key('price-base'));
      expect(find.bySemanticsLabel('关闭'), findsOneWidget);
      await tap(t, grip);
      expect(b.base, base);
      await t.ensureVisible(_by('price-BTC'));
      await t.pumpAndSettle();
      await tap(t, const Key('price-BTC'));
      await tap(t, const Key('price-key-1'));
      await tap(t, grip);
      expect(b.rate('BTC'), price);
      await back(t);
      expect(_by('deck'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  final shortcuts = <String, Finder Function()>{
    '记支出': () => _by('cat-food'),
    '记收入': () => _by('cat-interest'),
    '转账': () => _by('from'),
    '随手记': () => _by('quick-manage'),
    '游戏充值': () => _by('catalog-filter-二次元'),
    '加账单': () => find.text('周期收入'),
    '欠款借出': () => find.text('以前借出的'),
    '添加账户': () => _by('bank-name'),
    '周期账单': () => _by('bill-auto'),
    '欠款': () => find.text('待还总额'),
    '别人欠我': () => find.text('记一笔应收'),
    '问助手': () => _by('assistant-query'),
    '每月预算': () => find.textContaining('每月预算'),
    '分类预算': () => find.text('分类预算'),
    '分类': () => _by('category-food'),
    '账单提醒': () => _by('reminder-master'),
    '外观': () => _by('layout'),
    '界面布置': () => find.text('打开时先看'),
    '长按直达': () => _by('direct-actions'),
    '全部设置': () => _by('book-settings'),
  };
  for (final pair in shortcuts.entries) {
    testWidgets(
      'F45 search shortcut ${pair.key} opens its destination and returns without posting',
      (t) async {
        await _boot(t);
        final b = _book(t),
            count = _book(t).records.length,
            plans = _book(t).plans.length;
        await openAction(t, pair.key);
        expect(pair.value(), findsWidgets);
        await back(t);
        if (_by('global-query').evaluate().isNotEmpty) await back(t);
        expect(_by('deck'), findsOneWidget);
        expect((b.records.length, b.plans.length), (count, plans));
        expect(t.takeException(), isNull);
      },
    );
  }

  test('F46 F48 F52 December reporting totals stay the same in questions and previews after changing the live quote', () {
    final b = LedgerBook.showcase()..base = 'USD';
    void verify() {
      final result = b.answer('这个月花了多少？');
      expect(result.rows.length, 160);
      expect(
        result.text,
        allOf(
          contains(r'支出 $1,960.94'),
          contains(r'收入 $3,553.15'),
          contains(r'结余 $1,592.22'),
        ),
      );
      final payload = promptPreview(b, '这个月花了多少？');
      expect(
        (payload['收支笔数'], payload['支出'], payload['收入'], payload['结余']),
        (160, r'$1,960.94', r'$3,553.15', r'$1,592.22'),
      );
      expect(b.answer('本月预算还剩多少').text, contains(r'已花 $1,960.94'));
    }

    verify();
    expect(promptPreview(b, '本月收支')['预算'], r'$1,793.29');
    b.rates['USD'] = const Quote(8000000, '2026-12-29', '手动', manual: true);
    b.touch();
    verify();
    expect(promptPreview(b, '本月收支')['预算'], r'$1,500.00');
  });

  test('F44 F46 F48 F52 displayed figures use posting-time quotes, live budgets and current prices for plans', () {
    final b = LedgerBook.blank()..budget = 50000;
    b.caps['food'] = 25000;
    b.rates['USD'] = const Quote(5000000, '2026-12-01', '初始');
    final paid = b.add(
      const Entry(
        0,
        '08:00',
        '红树早餐',
        5000,
        Kind.food,
        categoryId: 'food',
        account: '',
      ),
    );
    b.add(
      const Entry(
        0,
        '08:10',
        '返工补贴',
        2000,
        Kind.pay,
        flow: Flow.income,
        account: '',
      ),
    );
    b.add(
      const Entry(
        1,
        '08:10',
        '预计早餐',
        4000,
        Kind.food,
        categoryId: 'food',
        account: '',
        flow: Flow.planned,
      ),
    );
    b.rates['USD'] = const Quote(10000000, '2026-12-15', '改价');
    b.add(
      const Entry(
        0,
        '09:20',
        '轨道车票',
        8000,
        Kind.train,
        categoryId: 'train',
        account: '',
      ),
    );
    b.add(
      const Entry(
        0,
        '10:30',
        '货款收入',
        4500,
        Kind.pay,
        flow: Flow.income,
        account: '',
      ),
    );
    b.rates['USD'] = const Quote(20000000, '2026-12-29', '今日');
    b.base = 'USD';
    b.touch();
    for (final ledger in [b, Library.preview(Library.export(b))]) {
      expect(ledger.base, 'USD');
      final answer = ledger.answer('本月收支');
      expect(answer.rows.length, 4);
      expect(
        answer.text,
        allOf(
          contains(r'支出 $18.00'),
          contains(r'收入 $8.50'),
          contains(cash(-950, 'USD')),
        ),
      );
      expect(ledger.answer('本月餐饮支出').text, contains(r'$10.00'));
      expect(
        ledger.answer('本月餐饮预算').text,
        allOf(
          contains(r'预算 $12.50'),
          contains(r'已花 $10.00'),
          contains(r'剩余 $2.50'),
        ),
      );
      expect(ledger.answer('这个月哪笔花费最高').rows.single.id, paid.id);
      expect(ledger.answer('哪个分类花得最多').rows.first.id, paid.id);
      final index = FinderIndex(ledger);
      expect(index.filter('10.00').single.id, paid.id);
      expect(index.filter('2.50'), isEmpty);
      expect(index.filter('2.00').single.planned, isTrue);
      expect(index.filter('10.00', hide: true), isEmpty);
      final preview = promptPreview(ledger, '本月收支', categories: true);
      expect(
        (preview['支出'], preview['收入'], preview['结余'], preview['预算']),
        (r'$18.00', r'$8.50', cash(-950, 'USD'), r'$25.00'),
      );
      expect((preview['分类支出'] as Map).values, [r'$10.00', r'$8.00']);
      ledger.base = 'CNY';
      expect(
        ledger.answer('本月收支').text,
        allOf(contains('支出 ¥130.00'), contains('收入 ¥65.00')),
      );
    }
  });

  test('F46 F48 local answers and optional previews use exactly the requested civil days', () {
    final b = LedgerBook.blank();
    for (final day in [-3, -2, -1, 0]) {
      b.add(
        Entry(day, '17:22', '日记$day', (day + 4) * 100, Kind.food, account: ''),
      );
    }
    for (final q in [
      '12月27日到12月28日的开销',
      '2026 年 12 月 27 日至 28 日的支出',
      '2026/12/27 至 2026/12/28 花了多少钱',
      '2026.12.27—2026.12.28 支出',
    ]) {
      final answer = b.answer(q),
          preview = promptPreview(b, q, categories: true);
      expect(
        answer.rows.map((e) => e.day),
        unorderedEquals([-2, -1]),
        reason: q,
      );
      expect(answer.text, contains('5.00'), reason: q);
      expect(preview['支出'], '¥5.00');
      expect(preview['收支笔数'], 2);
      expect((preview['分类支出'] as Map).values.single, '¥5.00');
    }
    for (final q in [
      '2月30日支出',
      '2026-12-32 花了多少',
      '2026年13月收支',
      '12月28日至32日收入',
      '12月26日和12月29日的消费',
    ]) {
      final answer = b.answer(q);
      expect(answer.rows, isEmpty, reason: q);
      expect(answer.text, contains('日期'), reason: q);
      expect(promptPreview(b, q, categories: true), {'问题': q}, reason: q);
    }
  });

  test('F46 navigation suggestions distinguish weekly, category and monthly settings', () {
    final b = LedgerBook.blank();
    for (final pair in {
      '怎么调整周预算': '每周预算',
      '每周预算在哪里': '每周预算',
      '怎么设置分类预算': '分类预算',
      '每月预算在哪里': '每月预算',
      '怎么切换助手模型': '助手设置',
      '怎么设置账单提醒': '账单提醒',
      '如何关闭联网': '联网',
      '本月餐饮预算还剩多少': '分类预算',
    }.entries) {
      final result = b.answer(pair.key);
      expect(result.action, pair.value, reason: pair.key);
      expect(b.answer(pair.key, hidden: true).action, isEmpty);
    }
  });

  test('F46 a category called like one merchant includes all related postings, never unrelated cash', () {
    final b = LedgerBook.blank();
    b.add(
      const Entry(
        0,
        '09:04',
        '餐饮',
        610,
        Kind.food,
        account: '',
        categoryId: 'food',
      ),
    );
    b.add(
      const Entry(
        0,
        '12:05',
        '午市饭堂',
        1020,
        Kind.food,
        account: '',
        categoryId: 'food',
      ),
    );
    b.add(
      const Entry(
        0,
        '13:30',
        '地铁',
        300,
        Kind.train,
        account: '',
        categoryId: 'train',
      ),
    );
    final food = b.answer('本月餐饮花了多少');
    expect(food.rows.map((e) => e.raw), unorderedEquals([610, 1020]));
    expect(food.text, contains('16.30'));
    expect(b.answer('本月午市饭堂花了多少').rows.single.raw, 1020);
    expect(b.answer('本月餐饮花了多少', hidden: true).rows, isEmpty);
  });

  test('F46 no activity for a known merchant in the requested month is zero, never the entire month', () {
    final b = LedgerBook.blank();
    b.add(
      const Entry(
        -33,
        '07:00',
        '晨光小馆',
        1200,
        Kind.food,
        account: '',
        categoryId: 'food',
      ),
    );
    b.add(
      const Entry(
        0,
        '09:00',
        '地铁',
        350,
        Kind.train,
        account: '',
        categoryId: 'train',
      ),
    );
    final answer = b.answer('这个月晨光小馆花了多少');
    expect(answer.rows, isEmpty);
    expect(answer.text, contains('晨光小馆'));
    expect(answer.text, isNot(contains('3.50')));
    expect(b.answer('上个月晨光小馆花了多少').rows.single.raw, 1200);
  });

  testWidgets('assistant labels the selected budget cycle in saved responses', (
    t,
  ) async {
    await _boot(t);
    final b = _book(t)
      ..weekBudget = 90000
      ..budget = 300000;
    await openAction(t, '问助手');
    for (final period in ['本周', '本月']) {
      await t.enterText(_by('assistant-query'), '$period预算还剩多少');
      await tap(t, const Key('chat-send'));
      final messages = b.options['questions'] as List;
      expect(messages.last['reply'], startsWith('$period预算 '));
    }
  });
  testWidgets(
    'F48 keep only 100 pairs, cancel clearing, then confirm and verify the reopened ledger',
    (t) async {
      await _boot(t);
      final b = _book(t), count = _book(t).records.length;
      b.options['questions'] = [
        for (int i = 0; i < 100; i++)
          <String, dynamic>{
            'ask': '历史标记$i',
            'reply': '历史答复$i',
            'source': '本机',
            'day': '2026-12-29',
            'time': '08:30',
            'count': 0,
            'action': '',
          },
      ];
      await openAction(t, '问助手');
      await t.enterText(_by('assistant-query'), '今天有几笔流水');
      await tap(t, const Key('chat-send'));
      final local = (await reopenEntryBook(t, b)).options['questions'] as List;
      expect(local.length, 100);
      expect(local.first['ask'], '历史标记1');
      expect(local.last['ask'], '今天有几笔流水');
      expect(Library.export(b), isNot(contains('历史标记')));
      await tap(t, const Key('chat-settings'));
      final keep = _by('assistant-keep');
      await t.ensureVisible(keep);
      await t.pumpAndSettle();
      await tap(t, const Key('assistant-keep'));
      await back(t);
      expect((b.options['questions'] as List).length, 100);
      await tap(t, const Key('assistant-keep'));
      await t.tap(find.text('清空').last);
      await t.pumpAndSettle();
      await back(t);
      expect(find.text('今天有几笔流水'), findsNothing);
      final cold = await reopenEntryBook(t, b);
      expect(cold.options.containsKey('questions'), isFalse);
      expect(cold.records.length, count);
      expect(t.takeException(), isNull);
    },
  );

  test(
    'F47 delayed model list is discarded after the endpoint changes',
    () async {
      final started = Completer<void>(), pending = Completer<Json>();
      final prefs = <String, dynamic>{
        'provider': 'custom',
        'customRoot': 'https://one.invalid/v1',
      };
      final service = OnlineServices(
        prefs,
        token: (_) async => 'test-only',
        transport: (uri, headers, data) {
          expect(uri.host, 'one.invalid');
          expect(data, isNull);
          started.complete();
          return pending.future;
        },
      )..setAllowed(Online.chat, true);
      final list = service.models();
      await started.future;
      prefs['customRoot'] = 'https://two.invalid/v1';
      pending.complete({
        'data': [
          <String, dynamic>{'id': 'old-model'},
        ],
      });
      await expectLater(list, throwsA(isA<ServiceFailure>()));
    },
  );

  for (final transition in ['撤销并重新授权', '关闭实例', '切换模型', '切换服务商', '无关图标开关']) {
    test(
      'F47 F49 pending reply after $transition honours the original request scope',
      () async {
        final started = Completer<void>();
        final reply = Completer<Json>();
        var reads = 0, sent = 0;
        final prefs = <String, dynamic>{
          'provider': 'custom',
          'customRoot': 'https://sample.invalid/v1',
          'model.custom': 'sample-chat',
          'respondOnline': true,
        };
        final online = OnlineServices(
          prefs,
          token: (scope) async {
            expect(scope, 'chat:https://sample.invalid/v1');
            reads++;
            return 'test-only';
          },
          transport: (url, headers, data) {
            sent++;
            expect(url.host, 'sample.invalid');
            expect(data?['model'], 'sample-chat');
            started.complete();
            return reply.future;
          },
        )..setAllowed(Online.chat, true);
        final response = online.answerOnline({'问题': '本月支出呢'});
        await started.future;
        switch (transition) {
          case '撤销并重新授权':
            online.setAllowed(Online.chat, false);
            online.setAllowed(Online.chat, true);
            expect(prefs['respondOnline'], false);
          case '关闭实例':
            online.close();
          case '切换模型':
            prefs['model.custom'] = 'another-model';
          case '切换服务商':
            prefs['customRoot'] = 'https://replacement.invalid/v1';
          case '无关图标开关':
            online.setAllowed(Online.icons, false);
        }
        reply.complete({
          'choices': [
            <String, dynamic>{
              'message': <String, dynamic>{'content': '模拟回答'},
            },
          ],
        });
        if (transition == '无关图标开关') {
          expect(await response, '模拟回答');
        } else {
          await expectLater(response, throwsA(isA<ServiceFailure>()));
        }
        expect((sent, reads), (1, 1));
      },
    );
  }

  testWidgets(
    'F46 F48 repeated send records one local pair, opens all evidence and excludes chats from export',
    (t) async {
      await _boot(t);
      final b = _book(t);
      await openAction(t, '问助手');
      final slot = _by('chat-prompt-0');
      await t.tap(slot);
      await t.tap(slot);
      await t.pumpAndSettle();
      final item = (b.options['questions'] as List).single as Json;
      expect((item['source'], item['count']), ('本机', 160));
      expect((item['evidence'] as List).length, 160);
      expect(
        item['reply'],
        allOf(
          contains('13,089.26'),
          contains('23,717.30'),
          contains('10,628.04'),
        ),
      );
      expect(Library.export(b), isNot(contains('这个月花了多少')));
      await t.tap(find.textContaining('10,628.04'));
      await t.pumpAndSettle();
      expect(find.text('相关流水'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
