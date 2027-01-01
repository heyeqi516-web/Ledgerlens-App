// Pass --dart-define=LEDGER_REVIEW_FONT=/path/to/font.ttf to also export
// assistant views at 1280 × 2772. Uses only the synthetic showcase ledger.
import 'dart:convert';
import 'dart:io';

import 'package:ledger/main.dart' show device, Overview;
import 'package:ledger/services.dart';

import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/services.dart'
    show FontLoader, rootBundle, MethodCall, JSONMethodCodec;
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import '../test/overview_test.dart' show boot;
import '../test/studio_harness.dart' show id;

const _font = String.fromEnvironment('LEDGER_REVIEW_FONT');

const _page = Size(1280 / 3.25, 2772 / 3.25);

Future<void> _fonts(WidgetTester t) async {
  if (_font.isNotEmpty) {
    final off = debugDisableShadows;
    debugDisableShadows = false;
    addTearDown(() => debugDisableShadows = off);
    await t.runAsync(() async {
      final bytes = File(_font).readAsBytesSync().buffer.asByteData();
      for (final name in ['Roboto', 'Ahem', 'sans-serif']) {
        await (FontLoader(name)..addFont(Future.value(bytes))).load();
      }
      final fonts =
          jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
      for (final family in fonts) {
        final loader = FontLoader(family['family'] as String);
        for (final face in family['fonts'] as List) {
          loader.addFont(rootBundle.load(face['asset'] as String));
        }
        await loader.load();
      }
    });
  }
}

Future<List<String>> start(
  WidgetTester t, {
  bool stored = true,
  bool dark = false,
  bool compact = false,
  SendJson? transport,
}) async {
  final operations = <String>[];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(device, (call) async {
    if (call.method == 'serviceToken') {
      final action = call.arguments['operation'] as String;
      operations.add(action);
      if (transport != null && action == 'read' && stored) {
        return 'demo-token-for-filter';
      }
      return action == 'exists' ? stored : null;
    }
    return null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(device, null));

  await _fonts(t);
  await boot(
    t,
    classic: true,
    size: compact ? const Size(320, 688) : _page,
    night: dark,
    scale: compact ? 1.5 : 1,
    transport: transport,
  );
  host(t).online.setAllowed(Online.chat, true);
  host(t).prefs['model.deepseek'] = 'deepseek-flash';
  host(t).prefs['respondOnline'] = transport != null;
  await go(t, '问助手');
  return operations;
}

dynamic host(WidgetTester t) =>
    t.state(find.byType(Overview, skipOffstage: false));
LedgerBook book(WidgetTester t) => host(t).book as LedgerBook;
Future<void> shot(WidgetTester t, String name) async {
  expect(t.takeException(), isNull);
  if (_font.isEmpty) return;
  final root = t.binding.renderViews.single.debugLayer! as OffsetLayer;
  final rect = Offset.zero & t.view.physicalSize;
  await t.runAsync(() async {
    for (final ratio in [1.0, 3.25]) {
      final img = await root.toImage(rect, pixelRatio: ratio);
      try {
        final file = File(
          'build/assistant-review/${ratio == 1 ? "preview/" : ""}$name.png',
        );
        await file.parent.create(recursive: true);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        await file.writeAsBytes(png!.buffer.asUint8List());
      } finally {
        img.dispose();
      }
    }
  });
}

Future<void> hit(WidgetTester t, String key) async {
  final f = id(key).last;
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> go(WidgetTester t, String title) async {
  await hit(t, 'dock-search');
  await t.enterText(id('global-query'), title);
  await t.pumpAndSettle();
  await hit(t, 'action-$title');
}

Future<void> back(WidgetTester t) async {
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(
        'flutter/navigation',
        const JSONMethodCodec().encodeMethodCall(const MethodCall('popRoute')),
        (_) {},
      );
  await t.pumpAndSettle();
}

SendJson planner(List<Json> calls, {String? first, List<String>? plans}) =>
    (uri, headers, body) async {
      final user = jsonDecode(
        (body!['messages'] as List).last['content'] as String,
      ) as Json;
      calls.add(user);
      final content = user.length == 1
          ? plans?.removeAt(0) ??
                first ??
                jsonEncode({
                  'period': {'start': '2026-12-01', 'end': '2026-12-25'},
                  'fields': ['summary', 'categories', 'details', 'memory'],
                })
          : '精选范围已汇总';
      return {
        'choices': [
          {
            'message': {'content': content},
          },
        ],
      };
    };

Future<void> ask(WidgetTester t, String q) async {
  await t.enterText(id('assistant-query'), q);
  await hit(t, 'chat-send');
  expect(t.takeException(), isNull);
}

Future<void> permit(WidgetTester t, {bool saveShots = false}) async {
  await hit(t, 'chat-settings');
  if (saveShots) await shot(t, 'settings');
  await hit(t, 'assistant-permission');
  if (saveShots) await shot(t, 'permission');
  await t.tap(find.text('修改需批准').last);
  await t.pumpAndSettle();
  await back(t);
  expect(host(t).online.canPropose, isTrue);
}

const addPlan =
    '{"tool":"prepare","op":"add","title":"研讨会茶点","amount":"16.50","flow":"expense","category":"餐饮"}';
const editPlan =
    '{"tool":"prepare","op":"edit","match":"研讨会茶点","period":"today","amount":"19.20","excludeBudget":true}';
void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));
  for (final mode in ['light', 'dark', 'compact']) {
    testWidgets('local charts and privacy $mode', (t) async {
      final ops = await start(
        t,
        dark: mode != 'light',
        compact: mode == 'compact',
      );
      await shot(t, '$mode-intro');
      for (final c in {
        '饼图': 'pie',
        '折线图': 'line',
        '柱状图': 'bar',
        '直方图': 'histogram',
      }.entries) {
        await ask(t, '本月支出${c.key}');
        final plot = id('chat-plot-${c.value}');
        expect(plot, findsOneWidget);
        await t.ensureVisible(plot);
        await t.pumpAndSettle();
        await shot(t, '$mode-${c.value}');
        if (c.value == 'histogram') {
          final curve = find
              .descendant(of: plot, matching: find.byType(GestureDetector))
              .first;
          final rect = t.getRect(curve);
          expect(find.text('110 笔'), findsOneWidget);
          await t.tapAt(rect.centerRight - const Offset(9, 0));
          await t.pumpAndSettle();
          await shot(t, '$mode-histogram-last');
          expect(find.text('7 笔'), findsOneWidget);
          expect(find.text('≥ ¥300'), findsOneWidget);
        }
      }
      host(t).change(() {
        host(t).hidden = true;
      });
      await t.pumpAndSettle();
      await shot(t, '$mode-hidden');
      for (final c in ['pie', 'line', 'bar', 'histogram']) {
        expect(id('chat-plot-$c'), findsNothing);
      }
      expect(ops, everyElement('exists'));
    });
  }
  for (final edit in [true, false]) {
    testWidgets('proposal and undo ${edit ? "edit" : "add"}', (t) async {
      final calls = <Json>[];
      await start(
        t,
        transport: planner(calls, plans: [addPlan, if (edit) editPlan]),
      );
      await permit(t, saveShots: edit);
      final b = book(t);
      final n = b.records.length;
      await ask(t, '记一笔研讨会茶点16.50元，餐饮');
      await shot(t, 'add-review');
      await hit(t, 'chat-review');
      expect(b.records.length, n);
      await shot(t, 'add-editor');
      await hit(t, 'key-完成');
      expect(b.records.length, n + 1);
      final saved = b.records.values.singleWhere((e) => e.title == '研讨会茶点');
      expect(saved.raw, 1650);
      if (edit) {
        await ask(t, '把今天研讨会茶点改成19.20元，不计入预算');
        await shot(t, 'edit-review');
        await hit(t, 'chat-review');
        expect(b.records[saved.id]?.raw, 1650);
        await shot(t, 'edit-editor');
        await hit(t, 'key-完成');
        expect(b.records[saved.id]?.raw, 1920);
        expect(b.records[saved.id]?.excludeBudget, isTrue);
      }
      final kind = edit ? 'edit' : 'add';
      await shot(t, '$kind-saved');
      expect(find.text('撤销').hitTestable(), findsOneWidget);
      await t.tap(find.text('撤销').hitTestable());
      await t.pumpAndSettle();
      await shot(t, '$kind-undone');
      expect(find.textContaining(edit ? '已撤销修改' : '已撤销新增'), findsOneWidget);
      final archive = (b.options['questions'] as List).cast<Json>();
      final receipt = archive.singleWhere(
        (item) => item['reply'] == (edit ? '已撤销修改' : '已撤销新增'),
      );
      expect(receipt.containsKey('evidence'), isFalse);
      expect(receipt['count'], 0);
      if (edit) {
        expect(b.records[saved.id]?.raw, 1650);
        expect(b.records[saved.id]?.excludeBudget, isFalse);
      } else {
        expect(b.records.containsKey(saved.id), isFalse);
      }
      expect(calls.every((q) => q.keys.single == '问题'), isTrue);
    });
  }
  testWidgets('permissions and providers', (t) async {
    final calls = <Json>[];
    await start(t, dark: true, transport: planner(calls));
    await permit(t);
    await ask(t, '帮我分析一下本月各类开销的详细明细');
    await shot(t, 'grant');
    expect(id('preview-send'), findsOneWidget);
    expect(calls.single.keys.single, '问题');
    await back(t);
    expect(calls.length, 1);
    await hit(t, 'chat-settings');
    await hit(t, 'assistant-provider');
    await shot(t, 'providers');
    await hit(t, 'provider-qwen');
    expect(host(t).online.providerId, 'qwen');
    expect(host(t).online.canPropose, isFalse);
    expect(host(t).prefs['respondOnline'], isFalse);
    await shot(t, 'different-provider');
  });
  testWidgets('same price duplicate candidates and lock', (t) async {
    final calls = <Json>[];
    await start(t, transport: planner(calls, plans: [editPlan]));
    await permit(t);
    final b = book(t);
    for (final at in ['08:15', '15:29']) {
      b.add(
        Entry(
          0,
          at,
          '研讨会茶点',
          2340,
          Kind.food,
          account: b.usable
              .where((a) => a.unit == 'CNY')
              .elementAt(at == '08:15' ? 0 : 1)
              .id,
        ),
      );
    }
    await ask(t, '把今天研讨会茶点改成19.20元，不计入预算');
    await hit(t, 'chat-review');
    await shot(t, 'duplicates');
    expect(find.text('选择一笔'), findsOneWidget);
    host(t).change(() {
      host(t).hidden = true;
    });
    await t.pumpAndSettle();
    await shot(t, 'duplicates-hidden');
    expect(find.textContaining('23.40'), findsNothing);
  });
  testWidgets('add and continue cannot leave reusable proposal', (t) async {
    final calls = <Json>[];
    await start(t, transport: planner(calls, plans: [addPlan]));
    await permit(t);
    final b = book(t);
    final n = b.records.length;
    await ask(t, '记一笔研讨会茶点16.50元，餐饮');
    await hit(t, 'chat-review');
    expect(id('key-再记'), findsNothing);
    await hit(t, 'key-完成');
    expect(b.records.length, n + 1);
    expect(id('chat-review'), findsNothing);
    expect(find.textContaining('已记一笔 · 研讨会茶点'), findsOneWidget);
  });
  testWidgets('large text, income and unsupported question', (t) async {
    final ops = await start(t, dark: true, compact: true);
    await ask(t, '本月收入饼图');
    await shot(t, 'compact-income');
    const prompt = '帮忙解释一下机会成本';
    await ask(t, prompt);
    await shot(t, 'local-unavailable');
    await hit(t, 'chat-try-online');
    await shot(t, 'manual-send-only');
    expect(t.widget<TextField>(id('assistant-query')).controller!.text, prompt);
    expect(ops, everyElement('exists'));
  });
  testWidgets('locking while expanded data access is open cancels approval', (
    t,
  ) async {
    final calls = <Json>[];
    await start(t, dark: true, compact: true, transport: planner(calls));
    await ask(t, '帮我分析下本月详细开销');
    await hit(t, 'preview-details');
    await shot(t, 'grant-expanded');
    expect(id('preview-send'), findsOneWidget);
    host(t).change(() {
      host(t).hidden = true;
    });
    await t.pumpAndSettle();
    await shot(t, 'grant-locked');
    expect(id('preview-send'), findsNothing);
    expect(calls.length, 1);
    expect(find.text('本次请求已取消'), findsOneWidget);
  });
}
