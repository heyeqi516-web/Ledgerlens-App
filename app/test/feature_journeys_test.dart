import 'hold_harness.dart';

import 'dart:convert';
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show Ledger, Overview, device;
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;
import 'classic_ui_test.dart' show openAction;
import 'posting_test.dart' show tap;
import 'studio_harness.dart' show back;

void main() {
  setUp(() => setBookDay(sampleDay));
  LedgerBook book(WidgetTester t) =>
      (t.state(find.byType(Overview)) as dynamic).book;
  void deviceMock(Future<dynamic> Function(dynamic) handler) {
    final binder =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    binder.setMockMethodCallHandler(device, handler);
    addTearDown(() => binder.setMockMethodCallHandler(device, null));
  }

  Future<void> press(WidgetTester t, Finder finder) async {
    await t.ensureVisible(finder.last);
    await t.pumpAndSettle();
    await t.tap(finder.last);
    await t.pumpAndSettle();
  }

  testWidgets('quick dictation and the entry mic share an editable draft', (
    t,
  ) async {
    final replies = ['昨天早餐八块五', '昨天早餐九块九'];
    deviceMock(
      (call) async => call.method == 'dictate' ? replies.removeAt(0) : null,
    );
    await boot(t, classic: true, size: const Size(360, 740));
    final b = book(t);
    final count = b.records.length;
    await selectQuickHold(t);
    await t.longPress(find.byKey(const Key('tab-2')));
    await t.pumpAndSettle();
    await press(t, find.byKey(const Key('quick-voice')));
    expect(b.records, hasLength(count));
    await press(t, find.byKey(const Key('entry-voice')));
    expect(b.records, hasLength(count));
    await press(t, find.byKey(const Key('key-完成')));
    expect(b.records, hasLength(count + 1));
    expect(b.records.values.last.raw, 990);
    expect(b.records.values.last.day, -1);
  });

  testWidgets(
    'image selection previews a local draft without posting on cancel',
    (t) async {
      deviceMock(
        (call) async => call.method == 'pickReceipts'
            ? ['支付成功\n实付 15.90\n商家：瑞幸咖啡\n交易时间 2026-12-28 12:01:33']
            : null,
      );
      await boot(t, classic: true, size: const Size(360, 740));
      final b = book(t);
      final count = b.records.length;
      await selectQuickHold(t);
      await t.longPress(find.byKey(const Key('tab-2')));
      await t.pumpAndSettle();
      await press(t, find.byKey(const Key('scan-receipt')));
      await press(t, find.byKey(const Key('receipt-pick')));
      await press(t, find.byKey(const Key('receipt-edit-0')));
      expect(find.byKey(const Key('key-完成')), findsOneWidget);
      expect(b.records.length, count);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(b.records.length, count);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'KFC utterance fills the original editor and posts once with its clock',
    (t) async {
      deviceMock(
        (call) async =>
            call.method == 'dictate' ? '我昨天晚上呢十一点多买了个肯德基的外卖花了五十二块九吧' : null,
      );
      await boot(t, classic: true, size: const Size(360, 735));
      final b = book(t), n = b.records.length;
      for (final k in ['tab-2', 'entry-voice']) {
        await press(t, find.byKey(Key(k)));
      }
      expect(find.text('改文字'), findsOneWidget);
      expect(b.records, hasLength(n));
      await press(t, find.byKey(const Key('key-完成')));
      final e = b.records.values.last;
      expect(
        (e.title, e.day, e.time, e.raw, e.categoryId),
        ('肯德基', -1, '23:00', 5290, 'food'),
      );
      expect(b.records, hasLength(n + 1));
    },
  );
  for (final photo in [false, true]) {
    testWidgets(
      'uncertain ${photo ? "screenshot" : "voice"} retains a blank, correctable amount',
      (t) async {
        deviceMock(
          (call) async => switch (call.method) {
            'dictate' => '昨天午饭三十八块地铁六元',
            'pickReceipts' => ['支付成功\n商家：西门餐厅\n¥38.00\n¥6.00'],
            _ => null,
          },
        );
        await boot(t, classic: true, size: const Size(360, 680));
        final b = book(t), n = b.records.length;
        for (final k in ['tab-2', photo ? 'entry-screenshot' : 'entry-voice']) {
          await press(t, find.byKey(Key(k)));
        }
        if (photo) {
          await press(t, find.byKey(const Key('receipt-pick')));
          await press(t, find.byKey(const Key('receipt-edit-0')));
        }
        expect(find.byKey(const Key('intake-price-3800')), findsOneWidget);
        await press(t, find.byKey(const Key('key-完成')));
        expect(b.records, hasLength(n));
        await press(t, find.byKey(const Key('intake-price-600')));
        await press(t, find.byKey(const Key('key-完成')));
        if (photo) {
          expect(b.records, hasLength(n));
          await press(t, find.byKey(const Key('receipt-save')));
        }
        expect(b.records, hasLength(n + 1));
        expect(b.records.values.last.raw, 600);
        expect(b.records.values.last.day, photo ? 0 : -1);
        expect(b.records.values.last.title, photo ? '西门餐厅' : '地铁');
        if (!photo) expect(b.records.values.last.categoryId, 'train');
        expect(t.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'an offline suggestion is optional and cannot modify money or date',
    (t) async {
      deviceMock(
        (call) async => switch (call.method) {
          'dictate' => '前天在学校门口那家吃了碗荞麦凉面十八块五',
          'semanticSuggest' => '荞麦凉面',
          _ => null,
        },
      );
      await boot(t, classic: true, size: const Size(360, 735));
      final dynamic host = t.state(find.byType(Overview));
      host.prefs['speechCleanup'] = 'local-v1';
      final b = book(t), n = b.records.length;
      for (final k in ['tab-2', 'entry-voice', 'intake-suggest']) {
        await press(t, find.byKey(Key(k)));
      }
      expect(b.records, hasLength(n));
      await press(t, find.byKey(const Key('key-完成')));
      final e = b.records.values.last;
      expect((e.title, e.day, e.raw), ('荞麦凉面', -2, 1850));
    },
  );

  testWidgets('delayed text suggestion cannot replace a manual correction', (
    t,
  ) async {
    final later = Completer<String>();
    var sent = 0;
    deviceMock((call) async {
      if (call.method == 'dictate') return '学校附近那家荞麦凉面十八块';
      if (call.method == 'semanticSuggest') {
        sent++;
        return await later.future;
      }
      return null;
    });
    await boot(t, classic: true, size: const Size(360, 730));
    final dynamic host = t.state(find.byType(Overview));
    host.prefs['speechCleanup'] = 'local-v1';
    for (final k in ['tab-2', 'entry-voice']) {
      await t.tap(find.byKey(Key(k)));
      await t.pump();
      await t.pump(const Duration(milliseconds: 550));
    }
    await t.pump(const Duration(milliseconds: 550));
    expect(sent, 1);
    await t.tap(find.byKey(const Key('key-7')));
    later.complete('荞麦凉面');
    await t.pumpAndSettle();
    expect(find.byKey(const Key('intake-suggest')), findsNothing);
    await press(t, find.byKey(const Key('key-完成')));
    expect(book(t).records.values.last.raw, 700);
  });

  testWidgets(
    'missing amount can enable the optional model through a checked file',
    (t) async {
      final events = <String>[];
      deviceMock((call) async {
        events.add(call.method);
        return switch (call.method) {
          'dictate' => '昨天想记一下荞麦凉面',
          'semanticReady' => false,
          'pickSemantic' => true,
          'semanticSuggest' => '荞麦凉面',
          _ => null,
        };
      });
      await boot(t, classic: true, size: const Size(360, 735));
      final dynamic host = t.state(find.byType(Overview));
      for (final key in [
        'tab-2',
        'entry-voice',
        'entry-cleanup',
        'speech-local',
        'semantic-file',
      ]) {
        await press(t, find.byKey(Key(key)));
      }
      expect(events, contains('pickSemantic'));
      expect(events, isNot(contains('semanticInstall')));
      expect(host.prefs['speechCleanup'], 'local-v1');
      expect(find.byKey(const Key('key-完成')), findsOneWidget);
    },
  );
  testWidgets('purchase details record, open and reverse a refund', (t) async {
    await boot(t, classic: true, size: const Size(360, 735));
    final b = book(t);
    final row = b.postEntry(
      const Entry(
        0,
        '09:03',
        '示例退货商品',
        2600,
        Kind.market,
        account: '',
        categoryId: 'market',
      ),
    );
    await tap(t, const Key('dock-search'));
    await t.enterText(find.byKey(const Key('global-query')), '示例退货商品');
    await t.pumpAndSettle();
    await press(t, find.byKey(Key('hit-${row.id}')));
    await press(t, find.text('登记退款'));
    for (final text in ['退款金额', '退到哪里', '退款时间', '确认退款']) {
      expect(find.text(text), findsOneWidget);
    }
    expect(find.textContaining('到账'), findsNothing);
    await press(t, find.text('确认退款'));
    expect(b.refunded(row.id), 2600);
    expect(find.text('实付'), findsOneWidget);
    await press(t, find.textContaining(' · 退款'));
    await press(t, find.text('撤销退款'));
    await press(t, find.byKey(const Key('confirm-remove-entry')));
    expect(b.refunded(row.id), 0);
    expect(b.records[row.id], row);
    expect(t.takeException(), isNull);
  });

  testWidgets('refund labels and limits follow the app language', (t) async {
    await boot(t, classic: true, size: const Size(360, 735), night: true);
    final dynamic app = t.state(find.byType(Ledger));
    app.chooseLocale('en');
    await t.pumpAndSettle();
    final b = book(t);
    final row = b.postEntry(
      const Entry(
        0,
        '09:03',
        'Returnable item',
        2600,
        Kind.market,
        account: '',
        categoryId: 'market',
      ),
    );
    await tap(t, const Key('dock-search'));
    await t.enterText(find.byKey(const Key('global-query')), row.title);
    await t.pumpAndSettle();
    await press(t, find.byKey(Key('hit-${row.id}')));
    await press(t, find.text('Record refund'));
    for (final text in [
      'Refund amount',
      'Refund to',
      'Refund date & time',
      'Confirm refund',
    ]) {
      expect(find.text(text), findsOneWidget);
    }
    await press(t, find.text('Refund amount'));
    for (final key in ['2', '7', '保存']) {
      await press(t, find.byKey(Key('key-$key')));
    }
    await press(t, find.text('Confirm refund'));
    expect(find.text('Exceeds refundable amount'), findsOneWidget);
    expect(b.refunded(row.id), 0);
    await press(t, find.text('Refund amount'));
    for (final key in ['4', '保存']) {
      await press(t, find.byKey(Key('key-$key')));
    }
    await press(t, find.text('Confirm refund'));
    expect(find.text('Refund recorded'), findsOneWidget);
    expect(b.refunded(row.id), 400);
    expect(t.takeException(), isNull);
  });

  testWidgets('link an old credit from the purchase and restore it in place', (
    t,
  ) async {
    await boot(t, classic: true, size: const Size(360, 735));
    final b = book(t);
    final p = b.postEntry(
      const Entry(
        0,
        '09:01',
        '示例旧商品',
        2600,
        Kind.market,
        account: '',
        categoryId: 'market',
      ),
    );
    final credit = b.postEntry(
      const Entry(
        0,
        '10:36',
        '示例旧收入',
        600,
        Kind.market,
        account: '',
        flow: Flow.income,
      ),
    );
    final count = b.records.length;
    await tap(t, const Key('dock-search'));
    await t.enterText(find.byKey(const Key('global-query')), '示例旧商品');
    await t.pumpAndSettle();
    await press(t, find.byKey(Key('hit-${p.id}')));
    await press(t, find.text('登记退款'));
    await press(t, find.text('关联已有收入'));
    expect(find.text('选择收入'), findsOneWidget);
    expect(find.textContaining('到账'), findsNothing);
    await press(t, find.text('示例旧收入'));
    expect(b.records[credit.id], credit);
    expect(find.text('收支各减'), findsOneWidget);
    await press(t, find.text('确认关联'));
    expect(b.refunded(p.id), 600);
    expect(b.records.length, count);
    await press(t, find.textContaining(' · 退款'));
    await press(t, find.text('解除关联'));
    await press(t, find.byKey(const Key('confirm-remove-entry')));
    expect(b.refunded(p.id), 0);
    expect(b.records[credit.id]!.income, true);
    expect(b.records[credit.id]!.title, credit.title);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'large settings keep the budget selector and upcoming bills label readable',
    (t) async {
      await boot(
        t,
        classic: true,
        night: true,
        size: const Size(320, 650),
        scale: 1.8,
      );
      await openAction(t, '全部设置');
      await press(t, find.byKey(const Key('book-settings')));
      final selector = find.byKey(const Key('settings-budget-focus'));
      expect(
        t.getTopLeft(selector).dy,
        greaterThan(t.getBottomLeft(find.text('概览显示')).dy),
      );
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await press(t, find.byKey(const Key('appearance')));
      expect(t.getSize(find.text('跟随系统')).height, greaterThan(18));
      await press(t, find.byKey(const Key('layout')));
      await press(t, find.text('左边小卡'));
      await press(t, find.byKey(const Key('metric-due')));
      expect(find.text('近期账单'), findsOneWidget);
      expect(find.text('七天待付'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'lock mode follows confirmation, and hides broadcasts even in a visible book',
    (t) async {
      var setting = -1;
      bool allow = false;
      String? digest;
      deviceMock((call) async {
        switch (call.method) {
          case 'lockDelay':
            return setting;
          case 'configureLock':
            if (!allow) return null;
            return setting = call.arguments as int;
          case 'syncWidgets':
            digest = call.arguments as String;
            return null;
          default:
            return null;
        }
      });
      await boot(t, classic: true);
      await openAction(t, '全部设置');
      final row = find.byKey(const Key('app-lock'));
      Finder state(String value) =>
          find.descendant(of: row, matching: find.text(value));
      expect(state('未开启'), findsOneWidget);
      for (final ok in [false, true]) {
        allow = ok;
        await press(t, row);
        await press(t, find.text('离开即锁'));
        expect(setting, ok ? 0 : -1);
        expect(find.byKey(const Key('lock-delay-0')), findsOneWidget);
        await back(t);
        expect(state(ok ? '离开即锁' : '未开启'), findsOneWidget);
      }
      final value = jsonDecode(digest!) as Map;
      expect(value['masked'], true);
      expect(value.containsKey('months'), false);
      allow = false;
      await press(t, row);
      await press(t, find.text('关闭应用锁'));
      expect(setting, 0);
      await back(t);
      expect(state('离开即锁'), findsOneWidget);
      allow = true;
      await press(t, row);
      await press(t, find.byKey(const Key('lock-delay--1')));
      expect(setting, -1);
      await back(t);
      expect(state('未开启'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
