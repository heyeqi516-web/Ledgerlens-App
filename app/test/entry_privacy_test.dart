import 'hold_harness.dart';

import 'dart:async';

import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show Overview, device;
import 'package:ledger/services.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'classic_ui_test.dart' show back;
import 'overview_test.dart' show boot;
import 'posting_test.dart' show press, tap;

Finder _by(String id) => find.byKey(Key(id));
dynamic _owner(WidgetTester t) =>
    t.state(find.byType(Overview, skipOffstage: false));
LedgerBook _book(WidgetTester t) => _owner(t).book as LedgerBook;

Future<void> _begin(
  WidgetTester t, {
  bool classic = true,
  List<String>? pasteReads,
  SendJson? transport,
}) async {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final unexpected = <String>[];
  messenger.setMockMethodCallHandler(device, (call) async {
    if (call.method == 'serviceToken' && transport != null) {
      return call.arguments['operation'] == 'exists' ? true : 'fake-key';
    }
    if (call.method == 'secret') {
      if (call.arguments['operation'] == 'exists') return true;
      unexpected.add('secret ${call.arguments['operation']}');
    }
    return null;
  });
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.getData' && pasteReads != null) {
      pasteReads.add(call.method);
      return {'text': 'mock-clipboard-732.61'};
    }
    if (const {
      'Clipboard.getData',
      'Clipboard.setData',
    }.contains(call.method)) {
      unexpected.add(call.method);
    }
    return null;
  });
  addTearDown(() {
    messenger.setMockMethodCallHandler(device, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    expect(unexpected, isEmpty);
  });
  await boot(t, classic: classic, transport: transport);
}

Future<void> _privacy(WidgetTester t, bool on) async {
  final state = _owner(t);
  state.change(() {
    state.hidden = on;
  });
  // The caller inspects the first frame, including mounted sheets.
  await t.pump();
}

Future<void> _search(
  WidgetTester t,
  String input, {
  bool classic = true,
}) async {
  if (classic) {
    await tap(t, const Key('dock-search'));
  } else {
    await tap(t, Icons.search_rounded);
  }
  if (input.isNotEmpty) {
    await t.enterText(_by('global-query'), input);
    await t.pumpAndSettle();
  }
}

String _visible(WidgetTester t) {
  final text = StringBuffer();
  for (final w in t.widgetList<RichText>(find.byType(RichText))) {
    text.writeln(w.text.toPlainText(includeSemanticsLabels: false));
  }
  for (final w in t.widgetList<EditableText>(find.byType(EditableText))) {
    if (!w.obscureText) text.writeln(w.controller.text);
  }
  void visit(SemanticsNode node) {
    if (node.flagsCollection.isHidden) return;
    text.writeln(
      [
        node.label,
        node.hint,
        node.value,
        node.increasedValue,
        node.decreasedValue,
        node.tooltip,
      ].join('\n'),
    );
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  visit(t.binding.renderViews.single.owner!.semanticsOwner!.rootSemanticsNode!);
  return text.toString();
}

void _private(WidgetTester t, List<String> values) {
  final seen = _visible(t).replaceAll(',', '');
  for (final v in values) {
    expect(
      seen.contains(v),
      isFalse,
      reason: 'Exposed $v in a visible span, text field or accessibility node',
    );
  }
}

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));

  testWidgets(
    'F05 F06 F07 quick amount, edit sheet and both keypads cover the same stored figure',
    (t) async {
      await _begin(t);
      final b = _book(t);
      final coffee = b.templates.firstWhere((v) => v.entry.raw == 1590);
      const cost = '15.90';
      await selectQuickHold(t);
      await t.longPress(find.byIcon(Icons.add_rounded).first);
      await t.pumpAndSettle();
      expect(_visible(t), contains(cost));
      await _privacy(t, true);
      _private(t, [cost]);
      expect(_visible(t), contains('咖啡'));
      await tap(t, const Key('quick-manage'));
      _private(t, [cost]);
      await tap(t, Key('quick-edit-${coffee.entry.id}'));
      _private(t, [cost]);
      await _privacy(t, false);
      await t.pumpAndSettle();
      final amount = _by('quick-amount');
      for (final popup in ['standard', 'calculator']) {
        if (popup == 'calculator') {
          await t.longPress(amount);
        } else {
          await t.tap(amount);
        }
        await t.pumpAndSettle();
        expect(_visible(t), contains(cost));
        await _privacy(t, true);
        _private(t, [cost]);
        if (popup == 'calculator') {
          await t.tap(_by('key-+').last);
          await t.pumpAndSettle();
          await t.tap(_by('key-3').last);
        } else {
          await t.tap(_by('amount-3'));
        }
        await t.pumpAndSettle();
        _private(t, [cost, '18.90']);
        await back(t);
        _private(t, [cost]);
        await _privacy(t, false);
        await t.pumpAndSettle();
        expect(_visible(t), contains(cost));
      }
      // Saving an untouched masked value must not reclassify a stored
      // amount as a newly typed one.
      await t.longPress(amount);
      await t.pumpAndSettle();
      await _privacy(t, true);
      await tap(t, const Key('key-保存'));
      _private(t, [cost]);
      expect(coffee.entry.raw, 1590);
      await back(t);
      await back(t);
      await _privacy(t, true);
      await t.pumpAndSettle();
      final count = b.records.length;
      await tap(t, const Key('drawer-grip'));
      await tap(t, Key('quick-${coffee.entry.id}'));
      expect(b.records.length, count + 1);
      _private(t, [cost, '13105.16']);
      await tap(t, '撤销');
      expect(b.records.length, count);
      _private(t, [cost, '13089.26']);
    },
  );

  testWidgets(
    'F05 F10 merchant list retains a numeric shop name and unsaved note but never an old amount',
    (t) async {
      await _begin(t);
      const shop = '青禾7号店';
      final entry = _book(t).add(
        const Entry(
          0,
          '17:15',
          shop,
          48356,
          Kind.food,
          note: '取件柜812',
          account: '',
        ),
      );
      await _search(t, shop);
      await tap(t, shop);
      await tap(t, '编辑');
      await t.longPress(
        find.textContaining('483.56', findRichText: true).hitTestable().last,
      );
      await t.pumpAndSettle();
      expect(find.text('金额'), findsWidgets);
      await _privacy(t, true);
      _private(t, ['483.56']);
      await tap(t, '保存');
      _private(t, ['483.56']);
      await tap(t, const Key('merchant'));
      _private(t, ['483.56']);
      expect(_visible(t), contains(shop));
      await back(t);
      _private(t, ['483.56']);
      await press(t, '⌫');
      _private(t, ['483.56', '483.50', '483.5']);
      await back(t);
      expect(_book(t).records[entry.id]?.note, '取件柜812');
    },
  );

  testWidgets(
    'F05 F48 privacy revoked during a local reply cannot revive it on a quick round trip',
    (t) async {
      await _begin(t);
      await _search(t, '');
      await tap(t, const Key('action-问助手'));
      const question = '先查 896.17 再问';
      await t.enterText(_by('assistant-query'), question);
      await t.pump();
      await t.tap(_by('chat-send'));
      await t.pump();
      expect(_visible(t), contains(question));
      await _privacy(t, true);
      _private(t, [question]);
      await _privacy(t, false);
      _private(t, [question]);
      await t.tap(_by('chat-prompt-0'));
      await t.pumpAndSettle();
      expect((_book(t).options['questions'] as List).single['ask'], '这个月花了多少？');
      _private(t, [question]);
    },
  );

  test('F48 F49 stale preview stops before key read, during lookup, or at delayed response', () async {
    for (final stage in ['before', 'key', 'response']) {
      final key = Completer<String?>(), reply = Completer<Json>();
      final launched = Completer<void>();
      var reads = 0, posts = 0, active = stage != 'before';
      final s = OnlineServices(
        {
          'provider': 'custom',
          'customRoot': 'https://sample.invalid/v1',
          'model.custom': 'sample-chat',
        },
        token: (_) {
          reads++;
          return key.future;
        },
        transport: (url, headers, data) {
          posts++;
          launched.complete();
          return reply.future;
        },
      )..setAllowed(Online.chat, true);
      final pending = s.answerOnline({'问题': '本月支出'}, permitted: () => active);
      final check = expectLater(pending, throwsA(isA<ServiceCancelled>()));
      if (stage == 'key') active = false;
      key.complete('fixture-only');
      if (stage == 'response') {
        await launched.future;
        active = false;
        reply.complete({
          'choices': [
            {
              'message': {'content': '迟到的回答'},
            },
          ],
        });
      }
      await check;
      expect(reads, stage == 'before' ? 0 : 1);
      expect(posts, stage == 'response' ? 1 : 0);
      s.close();
    }
  });

  testWidgets(
    'F47 credentials read the mock clipboard only after the explicit paste action',
    (t) async {
      final reads = <String>[];
      await _begin(t, pasteReads: reads);
      await _privacy(t, true);
      await _search(t, '助手设置');
      await tap(t, const Key('action-助手设置'));
      await tap(t, const Key('assistant-provider'));
      await tap(t, const Key('provider-custom'));
      await tap(t, const Key('assistant-key'));
      final token = _by('service-input-token');
      final paste = find.byTooltip('粘贴');
      await t.ensureVisible(paste);
      await t.pumpAndSettle();
      expect(reads, isEmpty);
      await t.tap(paste);
      await t.pumpAndSettle();
      expect(reads, ['Clipboard.getData']);
      expect(t.widget<TextField>(token).obscureText, isTrue);
      expect(
        t.widget<TextField>(token).controller!.text,
        'mock-clipboard-732.61',
      );
      _private(t, ['mock-clipboard-732.61']);
      await back(t);
      _private(t, ['mock-clipboard-732.61']);
      expect(reads, hasLength(1));
    },
  );

  for (final classic in [true, false]) {
    final style = classic ? 'classic' : 'plan G';
    testWidgets(
      '$style F05 F35 edited transfer masks the charge, foreign receipt and fee, including reversals',
      (t) async {
        await _begin(t, classic: classic);
        final b = _book(t);
        b.accounts.addAll([
          Account('out', '转出卡11', 100000),
          Account('in', '转入卡22', 10000, unit: 'USD'),
        ]);
        const name = '转账测试单';
        final e = b.postEntry(
          const Entry(
            0,
            '17:29',
            name,
            700,
            Kind.train,
            flow: Flow.transfer,
            account: 'out',
            to: 'in',
            targetUnit: 'USD',
            intoAmount: 111,
          ),
          fee: 37,
        );
        final before = (b.balance('out'), b.balance('in'));
        await _privacy(t, true);
        await t.pumpAndSettle();
        await _search(t, name, classic: classic);
        final secrets = ['7.00', '1.11', '0.37', '7.37'];
        _private(t, secrets);
        await tap(t, name);
        _private(t, secrets);
        await tap(t, '编辑');
        _private(t, secrets);
        Future<void> reverse() async {
          await t.tap(
            find.byTooltip('交换账户').evaluate().isEmpty
                ? find
                      .byIcon(
                        classic
                            ? Icons.arrow_forward_rounded
                            : Icons.swap_horiz_rounded,
                      )
                      .last
                : find.byTooltip('交换账户').last,
          );
          await t.pumpAndSettle();
        }

        await reverse();
        _private(t, secrets);
        await reverse();
        _private(t, secrets);
        // Typing exactly the old outgoing amount keeps a manual incoming
        // amount. Reversing the transfer must not reveal the saved receipt.
        await press(t, '7');
        expect(_visible(t), contains('7.00'));
        await reverse();
        _private(t, ['1.11']);
        await t.tap(find.textContaining('实际到账').last);
        await t.pumpAndSettle();
        _private(t, ['1.11']);
        await back(t);
        await back(t);
        final after = b.records[e.id]!;
        expect(
          (after.raw, after.received, b.feeOf(after)?.raw),
          (700, 111, 37),
        );
        expect((b.balance('out'), b.balance('in')), before);
      },
    );
    testWidgets(
      '$style F05 F46 hides the active conversation, including draft text, without deleting history',
      (t) async {
        await _begin(t, classic: classic);
        final b = _book(t);
        await _search(t, '', classic: classic);
        await tap(t, const Key('action-问助手'));
        await tap(t, '这个月花了多少？');
        final stored = b.options['questions'];
        expect(stored, hasLength(1));
        final query = _by('assistant-query');
        await t.enterText(query, '查询 356.18');
        await t.pumpAndSettle();
        final cost = classic ? '13089.26' : '5383.50';
        expect(_visible(t).replaceAll(',', ''), contains(cost));
        await _privacy(t, true);
        _private(t, [cost, '356.18', '这个月花了多少？']);
        expect(query, findsNothing);
        expect(find.textContaining('金额已隐藏'), findsWidgets);
        await _privacy(t, false);
        await t.pumpAndSettle();
        expect(_visible(t).replaceAll(',', ''), contains(cost));
        expect(_visible(t), contains('查询 356.18'));
        expect(b.options['questions'], same(stored));
      },
    );

    testWidgets(
      '$style F46 F49 privacy invalidates a pending preview even after showing balances again',
      (t) async {
        var sends = 0;
        await _begin(
          t,
          classic: classic,
          transport: (uri, h, b) async {
            sends++;
            return {
              'choices': [
                {
                  'message': {
                    'content': '{"period":"this_month","fields":["summary"]}',
                  },
                },
              ],
            };
          },
        );
        final state = _owner(t);
        state.online.setAllowed(Online.chat, true);
        state.prefs['respondOnline'] = true;
        state.prefs['model.deepseek'] = 'deepseek-flash';
        await _search(t, '', classic: classic);
        await tap(t, const Key('action-问助手'));
        await t.tap(find.text('这个月花了多少？').last);
        await t.pumpAndSettle();
        await tap(t, const Key('preview-summary'));
        expect(_by('preview-send'), findsOneWidget);
        final cost = classic ? '13089.26' : '5383.50';
        expect(_visible(t).replaceAll(',', ''), contains(cost));
        await _privacy(t, true);
        _private(t, [cost, '这个月花了多少？']);
        expect(_by('preview-send'), findsNothing);
        expect(_by('chat-preview-data'), findsNothing);
        await _privacy(t, false);
        await t.pump(const Duration(milliseconds: 230));
        expect(_by('preview-send'), findsNothing);
        await back(t);
        expect(_book(t).options['questions'], isNull);
        expect(sends, 1);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      '$style F05 F10 F44 hides totals and amount-filter hits, preserving ordinary numbers in names and notes',
      (t) async {
        await _begin(t, classic: classic);
        final b = _book(t);
        const name = '青禾7号店';
        const note = '取件柜812';
        final e = b.add(
          const Entry(
            0,
            '17:15',
            name,
            48356,
            Kind.food,
            note: note,
            account: '',
          ),
        );
        await _search(t, name, classic: classic);
        expect(_visible(t), contains('483.56'));
        await _privacy(t, true);
        _private(t, ['483.56']);
        expect(_visible(t), contains(name));
        final finder = FinderIndex(b);
        expect(finder.filter(note, hide: true), contains(e));
        expect(finder.filter(name, hide: true), contains(e));
        for (final q in ['483.56', '>400', '>=483.56', '$name 483.56']) {
          expect(finder.filter(q, hide: true), isEmpty);
          await t.enterText(_by('global-query'), q);
          await t.pumpAndSettle();
          expect(find.text(name), findsNothing);
          expect(find.textContaining('支出 ¥'), findsNothing);
        }
        await t.enterText(_by('global-query'), note);
        await t.pumpAndSettle();
        expect(find.text(name), findsOneWidget);
        await tap(t, name);
        expect(_visible(t), contains(note));
        _private(t, ['483.56']);
        await tap(t, '编辑');
        _private(t, ['483.56']);
        await press(t, '+2');
        _private(t, ['483.56', '485.56']);
        expect(_visible(t), contains('2.00'));
        await back(t);
        expect(b.records[e.id]?.raw, 48356);
        expect(b.records[e.id]?.note, note);
      },
    );
  }
}
