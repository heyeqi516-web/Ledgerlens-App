import 'dart:convert';
import 'dart:io';

import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart'
    show BillReminderDates, Ledger, Overview, device;
import 'package:ledger/period.dart' show stamp;
import 'package:ledger/storage.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'book_test.dart' show basic;
import 'overview_test.dart' show boot;
import 'reminder_test.dart' show bill;

Finder _by(String name) => find.byKey(Key(name));

Future<void> _hit(WidgetTester t, String id) async {
  final target = _by(id);
  expect(target, findsOneWidget, reason: id);
  if (target.hitTestable().evaluate().isEmpty) {
    await t.ensureVisible(target);
    await t.pumpAndSettle();
  }
  expect(target.hitTestable(), findsOneWidget, reason: id);
  await t.tap(target);
  await t.pumpAndSettle();
}

Future<void> _go(WidgetTester t, String title) async {
  await _hit(t, 'dock-search');
  await t.enterText(_by('global-query'), title);
  await t.pumpAndSettle();
  await _hit(t, 'action-$title');
}

Future<void> _back(WidgetTester t) async {
  await t.binding.handlePopRoute();
  await t.pumpAndSettle();
}

Future<void> _hide(WidgetTester t) async {
  final eye = find.byIcon(Icons.visibility_outlined).first;
  await t.tap(eye.hitTestable());
  await t.pump();
  _check(t, '首个遮挡帧');
  await t.pumpAndSettle();
  expect(_by('home-insights'), findsNothing);
}

// Read rendered spans independently from spoken labels. Otherwise an
// ExcludeSemantics or a rewritten label could hide a visible amount from tests.
String _painted(WidgetTester t) => t
    .widgetList<RichText>(find.byType(RichText))
    .map((w) => w.text.toPlainText(includeSemanticsLabels: false))
    .join('\n');

String _spoken(WidgetTester t) {
  final result = StringBuffer();
  void visit(SemanticsNode node) {
    if (node.flagsCollection.isHidden) return;
    for (final text in [
      node.label,
      node.value,
      node.hint,
      node.tooltip,
      node.increasedValue,
      node.decreasedValue,
    ]) {
      if (text.isNotEmpty) result.writeln(text);
    }
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  visit(t.binding.renderViews.single.owner!.semanticsOwner!.rootSemanticsNode!);
  return result.toString();
}

final _money = RegExp(
  r'[¥￥$€£₺₩₿]\s*[-+−]?\s*\d[\d,.]*|\d{1,3}(?:,\d{3})+(?:\.\d+)?'
  r'|(?<![.\d])\d+\.\d{2,8}(?![.\d])|\b\d+(?:\.\d+)?\s*%|\d+(?:\.\d+)?\s*(?:元|美元|人民币)',
);

void _check(WidgetTester t, String screen, {String? secret}) {
  for (final (layer, text) in [('text', _painted(t)), ('a11y', _spoken(t))]) {
    final leaks = _money.allMatches(text).map((m) => m[0]).toSet();
    expect(leaks, isEmpty, reason: '$screen / $layer');
    if (secret != null) {
      expect(text, isNot(contains(secret)), reason: '$screen / $layer');
    }
  }
}

class _MemoryLibrary extends Library {
  _MemoryLibrary() : super(Directory('.')) {
    sample = basic()..demo = true;
    personal = basic();
    demo = false;
  }
  @override
  Future<bool> save({bool prefsOnly = false}) async => true;
}

// Platform channel only. No OS permission request, token read or disk access.
class _Native {
  final List<Map<String, dynamic>> widgets = [];
  final List<Map<dynamic, dynamic>> reminders = [];
  final List<bool> privacy = [];
  final List<String> keys = [];
  _Native() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(device, (call) async {
      switch (call.method) {
        case 'privacy':
          privacy.add(call.arguments as bool);
        case 'syncWidgets':
          widgets.add(
            jsonDecode(call.arguments as String) as Map<String, dynamic>,
          );
        case 'reminders':
          final args = call.arguments as Map<dynamic, dynamic>;
          if (args['operation'] == 'sync') reminders.add(args);
          return {'granted': true};
        case 'serviceToken':
          final action = call.arguments['operation'] as String;
          keys.add(action);
          return action == 'exists' ? false : null;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(device, null));
  }
}

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));

  testWidgets(
    'privacy removes amounts from home, all stubs and the opened receipt',
    (t) async {
      await boot(
        t,
        classic: true,
        referenceSurface: true,
        size: const Size(360, 745),
      );
      expect(_painted(t), contains('13,089'));
      expect(_spoken(t), contains('13,089'));
      await _hide(t);
      _check(t, '概览');
      await _hit(t, 'deck');
      expect(_by('tear-0-08:21-地铁'), findsWidgets);
      _check(t, '当日流水');
      await t.drag(_by('tear-0-08:21-地铁').last, const Offset(90, 0));
      await t.pumpAndSettle();
      expect(find.text('再记一笔'), findsOneWidget);
      _check(t, '票据明细');
      await t.tap(_by('bill-edit').last);
      await t.pumpAndSettle();
      _check(t, '旧账编辑');
      await _back(t);
      await _back(t);
      await _back(t);
      await _hit(t, 'drawer-grip');
      _check(t, '月度汇总');
      await t.dragFrom(const Offset(180, 543), const Offset(0, -260));
      await t.pumpAndSettle();
      expect(_by('indicator-0'), findsOneWidget);
      _check(t, '汇总小卡');
    },
  );

  testWidgets(
    'privacy removes day and year values from calendar text and semantics',
    (t) async {
      await boot(
        t,
        classic: true,
        referenceSurface: true,
        size: const Size(360, 745),
      );
      await _hide(t);
      Future<void> open(String id) async {
        await t.tap(_by(id));
        await t.pump();
        await t.pump(const Duration(milliseconds: 850));
        await t.pump();
      }

      await open('tab-1');
      expect(_by('date-0'), findsOneWidget);
      _check(t, '日历');
      await open('date--1');
      expect(find.textContaining('12月28日'), findsWidgets);
      _check(t, '选中日期');
      await open('calendar-year');
      expect(_by('year-back'), findsOneWidget);
      _check(t, '年视图');
    },
  );

  testWidgets(
    'privacy covers report totals, flow, all groups and drill-down semantics',
    (t) async {
      await boot(
        t,
        classic: true,
        referenceSurface: true,
        size: const Size(394, 830),
      );
      await _hide(t);
      await _hit(t, 'tab-3');
      expect(_by('classic-summary'), findsOneWidget);
      _check(t, '报告');
      await _hit(t, 'classic-counter-flow');
      _check(t, '收入明细');
      await _back(t);
      await t.drag(_by('classic-summary'), const Offset(0, -440));
      await t.pumpAndSettle();
      await _hit(t, 'classic-all-groups');
      _check(t, '全部分类');
      await _hit(t, 'classic-rank-0');
      _check(t, '分类明细');
    },
  );

  testWidgets(
    'privacy wins over peeling a wallet card and reading its postings',
    (t) async {
      await boot(
        t,
        classic: true,
        referenceSurface: true,
        size: const Size(360, 745),
      );
      final dynamic wallet = t.state(find.byType(Overview));
      wallet.change(() => wallet.prefs['film'] = true);
      await t.pumpAndSettle();
      await _hide(t);
      await _hit(t, 'tab-4');
      _check(t, '钱包');
      await t.tapAt(t.getTopLeft(_by('bank-2')) + const Offset(56, 27));
      await t.pumpAndSettle();
      final card = _by('peel-支付宝');
      expect(card, findsNothing);
      expect(find.text('调余额'), findsOneWidget);
      _check(t, '账户详情');
      await t.timedDragFrom(
        const Offset(289, 211),
        const Offset(-205, 0),
        const Duration(milliseconds: 470),
      );
      await t.pumpAndSettle();
      _check(t, '撕膜尝试');
      expect(_by('forecast'), findsNothing);
      await t.dragFrom(const Offset(172, 590), const Offset(0, -371));
      await t.pumpAndSettle();
      _check(t, '账户流水');
    },
  );

  testWidgets(
    'private assistant hides both sides of history and all spoken evidence',
    (t) async {
      final native = _Native();
      await boot(
        t,
        classic: true,
        referenceSurface: true,
        size: const Size(360, 745),
      );
      const ask = '支付宝余额多少';
      const reply = '到下月底预计';
      await _go(t, '问助手');
      await t.enterText(_by('assistant-query'), ask);
      await _hit(t, 'chat-send');
      expect(_painted(t), contains(reply));
      expect(_spoken(t), contains(ask));
      await _back(t);
      await _go(t, '金额隐私');
      await _go(t, '问助手');
      expect(_by('assistant-query'), findsNothing);
      expect(find.textContaining('金额已隐藏'), findsOneWidget);
      _check(t, '历史问答', secret: ask);
      expect(_spoken(t), isNot(contains(reply)));
      expect(_painted(t), isNot(contains(reply)));
      await _back(t);
      await _go(t, '金额隐私');
      await _go(t, '问助手');
      expect(_painted(t), contains(reply));
      expect(native.keys, everyElement('exists'));
    },
  );

  testWidgets(
    'privacy scrubs widget data immediately and upon remount; reminders carry dates only',
    (t) async {
      final native = _Native();
      setBookDay(DateTime.now());
      final library = _MemoryLibrary();
      library.personal.add(bill(4, lead: 3));
      library.personal.add(
        Entry(0, '08:20', '仅本机', 67891, Kind.food, account: 'a', note: '敏感备注'),
      );
      library.preferences.addAll({
        'widget.show.personal': true,
        'bill.enabled': true,
        'bill.minute': 432,
      });
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(360, 740);
      addTearDown(t.view.reset);
      Future<void> mount() async {
        await t.pumpWidget(Ledger(library: library, key: UniqueKey()));
        await t.pumpAndSettle();
      }

      await mount();
      expect(jsonEncode(native.widgets.last), contains('678.91'));
      expect(native.privacy.last, isFalse);
      native.widgets.clear();
      await _hide(t);
      expect(native.widgets, isNotEmpty);
      expect(library.preferences['hidden'], isTrue);
      expect(native.privacy.last, isTrue);
      final count = native.widgets.length;
      await mount();
      expect(native.widgets.length, greaterThan(count));
      expect(native.privacy.last, isTrue);
      for (final payload in native.widgets) {
        expect(payload, {
          'masked': true,
          'date': stamp(today),
          'demo': false,
          'theme': 'system',
        });
      }
      expect(native.reminders, isNotEmpty);
      for (final config in native.reminders) {
        expect(
          config.keys,
          unorderedEquals([
            'operation',
            'enabled',
            'minute',
            'anchor',
            'days',
            'earlyRules',
            'creditKeys',
            'targets',
          ]),
        );
        expect(
          config['anchor'],
          BillReminderDates.ordinal(BillReminderDates.projectionStart(today)),
        );
        expect(config['enabled'], isTrue);
        expect(config['minute'], 432);
        expect(base64Decode(config['days']), [8]);
      }
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
    },
  );

  for (final title in [
    '周期账单',
    '欠款',
    '别人欠我',
    '全部流水',
    '账户管理',
    '分类预算',
    '桌面组件',
    '记账设置',
    '随手记',
  ]) {
    testWidgets(
      'private compact $title has no unmasked semantic or display amounts',
      (t) async {
        _Native();
        await boot(
          t,
          classic: true,
          referenceSurface: true,
          night: true,
          size: const Size(320, 568),
          scale: 2,
        );
        await _go(t, '金额隐私');
        _check(t, '紧凑概览');
        await _go(t, title);
        _check(t, title);
        await t.dragFrom(const Offset(153, 433), const Offset(0, -335));
        await t.pumpAndSettle();
        _check(t, '$title 下方');
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'private budget editor never prefills a saved value or wipes it on untouched Done',
    (t) async {
      await boot(
        t,
        classic: true,
        referenceSurface: true,
        night: true,
        size: const Size(320, 568),
        scale: 2,
      );
      final dynamic host = t.state(find.byType(Overview));
      final book = host.book as LedgerBook;
      host.change(() {
        book.weekBudget = 32876;
      });
      await _go(t, '金额隐私');
      await _go(t, '每周预算');
      expect(_by('amount-selection'), findsOneWidget);
      for (final text in [_painted(t), _spoken(t)]) {
        expect(text, isNot(contains('328.76')));
      }
      final save = find.text('完成').last;
      await Scrollable.ensureVisible(t.element(save), alignment: .5);
      await t.pumpAndSettle();
      await t.tap(save.hitTestable());
      await t.pumpAndSettle();
      expect(book.weekBudget, 32876);
    },
  );

  for (final (title, target, child) in [
    ('账单提醒', 'reminder-time', 'date-confirm'),
    ('账单提醒', 'reminder-default', 'reminder-lead-7'),
    ('助手设置', 'assistant-provider', 'provider-custom'),
    ('汇率与币价', 'price-USD', 'price-save'),
    ('汇率与币价', 'price-base', 'base-MYR'),
    ('外观', 'layout', ''),
    ('问助手', 'chat-settings', 'assistant-model'),
  ]) {
    testWidgets(
      'large type $title $target keeps controls reachable in a short viewport',
      (t) async {
        final native = _Native();
        await boot(
          t,
          classic: true,
          referenceSurface: true,
          size: const Size(320, 532),
          scale: 2,
          night: true,
        );
        await _go(t, title);
        await _hit(t, target);
        if (child.isEmpty) {
          await t.dragFrom(const Offset(151, 441), const Offset(0, -324));
          await t.pumpAndSettle();
        } else {
          await _hit(t, child);
        }
        expect(t.takeException(), isNull);
        expect(native.keys, everyElement('exists'));
      },
    );
  }

  testWidgets(
    'compact privacy is reachable after expanding the drawer and filters amount searches',
    (t) async {
      await boot(
        t,
        classic: true,
        referenceSurface: true,
        size: const Size(320, 568),
        scale: 2,
      );
      await _hit(t, 'drawer-grip');
      await _hide(t);
      await _hit(t, 'dock-search');
      await t.enterText(_by('global-query'), 'Copilot');
      await t.pumpAndSettle();
      expect(find.text('Copilot Pro'), findsWidgets);
      _check(t, '含外币的关键词结果');
      await t.enterText(_by('global-query'), '66.75');
      await t.pumpAndSettle();
      expect(find.textContaining('Copilot'), findsNothing);
      expect(_spoken(t), isNot(contains('Copilot')));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'large type allows the separate network options without opting into any provider',
    (t) async {
      final native = _Native();
      await boot(
        t,
        classic: true,
        referenceSurface: true,
        size: const Size(320, 532),
        scale: 2,
        night: true,
      );
      await _go(t, '联网');
      for (final key in ['net-fiat', 'net-coins', 'net-chat']) {
        final option = _by(key);
        await Scrollable.ensureVisible(t.element(option), alignment: .5);
        await t.pumpAndSettle();
        expect(option.hitTestable(), findsOneWidget);
      }
      await _back(t);
      expect(_by('service-off'), findsNothing);
      expect(native.keys, everyElement('exists'));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'masked account projections and annual plan details stay concealed',
    (t) async {
      await boot(
        t,
        classic: true,
        referenceSurface: true,
        size: const Size(360, 745),
      );
      await _hide(t);
      await _go(t, '周期账单');
      expect(find.text('月均固定支出 · 18 项'), findsOneWidget);
      expect(find.text('下月起 12 个月约 ••••'), findsOneWidget);
      expect(find.textContaining('22,870.49'), findsNothing);
      final plan = find.text('1Password 个人').last;
      await Scrollable.ensureVisible(t.element(plan), alignment: .5);
      await t.pumpAndSettle();
      await t.tap(plan.hitTestable());
      await t.pumpAndSettle();
      _check(t, '周期账单详情');
      await _back(t);
      await _back(t);
      if (_by('global-query').evaluate().isNotEmpty) await _back(t);
      await _hit(t, 'tab-4');
      final row = _by('wallet-accounts-status');
      expect(t.getSize(row).height, greaterThanOrEqualTo(48));
      expect(
        find.descendant(of: row, matching: find.textContaining('缺')),
        findsNothing,
      );
      await t.tap(find.textContaining('张卡余额不足').hitTestable());
      await t.pumpAndSettle();
      _check(t, '账单缺口');
      await t.tap(find.text('Plasma 卡').hitTestable().last);
      await t.pumpAndSettle();
      expect(find.text('余额推演'), findsWidgets);
      _check(t, '余额推演');
      expect(t.takeException(), isNull);
    },
  );

  for (final (size, keyboard) in [
    (const Size(320, 532), 256.0),
    (const Size(568, 320), 172.0),
    (const Size(360, 720), 302.0),
  ]) {
    testWidgets(
      'large type $size keeps the assistant send action above a raised keyboard',
      (t) async {
        final native = _Native();
        await boot(
          t,
          classic: true,
          referenceSurface: true,
          night: true,
          size: const Size(320, 532),
          scale: 2,
        );
        await _go(t, '问助手');
        t.view.physicalSize = size;
        await t.pumpAndSettle();
        final input = _by('assistant-query');
        await t.showKeyboard(input);
        t.view.viewInsets = FakeViewPadding(bottom: keyboard);
        const draft = '这个月支出有多少？\n看一下每类花费。';
        await t.enterText(input, draft);
        await t.pumpAndSettle();
        expect(t.widget<TextField>(input).controller!.text, draft);
        expect(t.testTextInput.isVisible, isTrue);
        final send = _by('chat-send').hitTestable();
        expect(send, findsOneWidget);
        expect(
          t.getBottomRight(send).dy,
          lessThanOrEqualTo(size.height - keyboard),
        );
        await _hit(t, 'chat-send');
        t.view.resetViewInsets();
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(_painted(t), contains(draft));
        expect(native.keys, everyElement('exists'));
      },
    );
  }

  testWidgets(
    'assistant setup never reads a draft token aloud on a short screen',
    (t) async {
      final native = _Native();
      await boot(
        t,
        classic: true,
        referenceSurface: true,
        night: true,
        size: const Size(320, 532),
        scale: 2,
      );
      await _go(t, '助手设置');
      await _hit(t, 'assistant-provider');
      await _hit(t, 'provider-custom');
      await _hit(t, 'assistant-key');
      final token = _by('service-input-token');
      await Scrollable.ensureVisible(t.element(token), alignment: .5);
      await t.pumpAndSettle();
      const fake = 'not-a-key-for-widget-test';
      await t.showKeyboard(token);
      t.view.viewInsets = const FakeViewPadding(bottom: 256);
      await t.enterText(token, fake);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(token).obscureText, isTrue);
      expect(token.hitTestable(), findsOneWidget);
      expect(t.getBottomRight(token).dy, lessThanOrEqualTo(532 - 256));
      expect(_spoken(t), isNot(contains(fake)));
      expect(_painted(t), isNot(contains(fake)));
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      await _back(t);
      expect(t.takeException(), isNull);
      expect(native.keys, everyElement('exists'));
    },
  );
}
