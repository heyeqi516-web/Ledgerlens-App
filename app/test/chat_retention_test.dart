import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show Ledger, device;
import 'package:ledger/storage.dart';
import 'package:material_ui/material_ui.dart';

import 'studio_harness.dart' show id, back;

class _Memory extends Library {
  _Memory() : super(Directory('.')) {
    preferences['haptics'] = false;
    sample = LedgerBook.showcase();
    personal = LedgerBook.blank();
    book.options['questions'] = <Json>[
      for (final online in [false, true])
        {
          'ask': online ? '在线旧提问' : '本机旧提问',
          'reply': online ? '在线旧答复' : '本机旧答复',
          'source': online ? '在线' : '本机',
          'day': '2026-12-29',
          'time': '13:30',
          'count': 0,
          'action': '',
          'conversation': online ? 'prior-online' : 'prior-local',
          'online': online,
        },
    ];
  }

  Completer<bool>? pending;
  @override
  Future<bool> save({bool prefsOnly = false}) async {
    if (!prefsOnly && pending != null) {
      final wait = pending!;
      pending = null;
      return wait.future;
    }
    return true;
  }

  List<String> get saved => [
    for (final row in (book.options['questions'] as List? ?? const []))
      row['ask'] as String,
  ];
}

Future<void> _hit(WidgetTester t, String key) async {
  final f = id(key);
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<_Memory> _open(WidgetTester t, {bool onlineAvailable = false}) async {
  final lib = _Memory();
  if (onlineAvailable) {
    lib.preferences.addAll({
      'allow.chat': true,
      'model.deepseek': 'deepseek-flash',
    });
  }
  final channel =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  channel.setMockMethodCallHandler(device, (call) async {
    if (call.method == 'serviceToken' &&
        call.arguments['operation'] == 'exists') {
      return onlineAvailable;
    }
    return null;
  });
  addTearDown(() => channel.setMockMethodCallHandler(device, null));
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(390, 844);
  addTearDown(t.view.reset);
  await t.pumpWidget(Ledger(library: lib));
  await t.pumpAndSettle();
  await _hit(t, 'dock-search');
  await t.enterText(id('global-query'), '问助手');
  await t.pumpAndSettle();
  await _hit(t, 'action-问助手');
  expect(find.text('本机旧提问'), findsOneWidget);
  return lib;
}

String _draft(WidgetTester t) =>
    t.widget<TextField>(id('assistant-query')).controller!.text;
Future<void> _ask(WidgetTester t, String q) async {
  await t.enterText(id('assistant-query'), q);
  await _hit(t, 'chat-send');
}

Future<void> _erase(WidgetTester t) async {
  await _hit(t, 'assistant-keep');
  await t.tap(find.text('清空').last);
  await t.pumpAndSettle();
}

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));
  testWidgets(
    'off and back on in settings cannot restore any erased turns or drop the unsent draft',
    (t) async {
      final lib = await _open(t);
      const draft = '没发出的草稿';
      await t.enterText(id('assistant-query'), draft);
      await _hit(t, 'chat-settings');
      await _erase(t);
      expect(lib.saved, isEmpty);
      await _hit(t, 'assistant-keep');
      await back(t);
      expect(find.text('本机旧提问'), findsNothing);
      expect(_draft(t), draft);
      await _ask(t, '今天花了多少？');
      expect(lib.saved, ['今天花了多少？']);
    },
  );
  testWidgets(
    'erased online history stays erased after returning from local, while the separate online draft survives',
    (t) async {
      final lib = await _open(t, onlineAvailable: true);
      Future<void> switchTo(String mode) async {
        await t.tap(
          find.descendant(of: id('chat-mode'), matching: find.text(mode)),
        );
        await t.pumpAndSettle();
      }

      const draft = '尚未发送的在线问题';
      await switchTo('在线');
      expect(find.text('在线旧提问'), findsOneWidget);
      await t.enterText(id('assistant-query'), draft);
      await switchTo('本机');
      expect(_draft(t), isEmpty);
      await _hit(t, 'chat-settings');
      await _erase(t);
      await _hit(t, 'assistant-keep');
      await back(t);
      expect(_draft(t), isEmpty);
      await switchTo('在线');
      expect(_draft(t), draft);
      expect(find.text('在线旧提问'), findsNothing);
      expect(id('chat-history'), findsNothing);
      expect(lib.saved, isEmpty);
    },
  );
  testWidgets(
    're-enabling retention during a temporary chat starts a clean archive',
    (t) async {
      final lib = await _open(t);
      await _hit(t, 'chat-settings');
      await _erase(t);
      await back(t);
      await _ask(t, '本周支出折线图');
      expect(id('chat-plot-line'), findsOneWidget);
      expect(lib.saved, isEmpty);
      await _hit(t, 'chat-settings');
      await _hit(t, 'assistant-keep');
      await back(t);
      expect(id('chat-plot-line'), findsNothing);
      await _ask(t, '本月花了多少？');
      expect(lib.saved, ['本月花了多少？']);
    },
  );
  testWidgets('cancel and failed save preserve history and the current draft', (
    t,
  ) async {
    final lib = await _open(t);
    final old = lib.saved;
    const draft = '先查这个月';
    await t.enterText(id('assistant-query'), draft);
    await _hit(t, 'chat-settings');
    await _hit(t, 'assistant-keep');
    await back(t);
    expect(lib.saved, old);
    final result = lib.pending = Completer<bool>();
    await _erase(t);
    expect(lib.pending, isNull);
    await back(t);
    expect(find.text('本机旧提问'), findsOneWidget);
    result.complete(false);
    await t.pumpAndSettle();
    expect(lib.preferences['rememberChat'], isNot(false));
    expect(lib.saved, old);
    expect(_draft(t), draft);
    expect(find.text('本机旧提问'), findsOneWidget);
    await _ask(t, '今天支出多少？');
    expect(lib.saved, [...old, '今天支出多少？']);
  });
}
