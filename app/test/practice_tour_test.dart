import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/main.dart' show ActionIcon, Overview, device;
import 'package:ledger/book.dart';
import 'package:ledger/storage.dart' show Library;
import 'package:ledger/services.dart' show Online;
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;
import 'setup_checklist_test.dart' show mount;
import 'studio_sample.dart' show dateCell, atlas;

Finder key(String name) => find.byKey(Key(name));
Finder get addAccount =>
    find.byWidgetPredicate((w) => w is ActionIcon && w.label == '添加账户');

void expectHint(WidgetTester t, String step) {
  final entry = step == 'voice';
  final anchor = entry ? key('tab-2') : addAccount;
  final target = t.getRect(key('try-$step'));
  final dynamic painter = t.widget<CustomPaint>(key('guide-focus')).painter;
  expect(key('guide-hint'), findsOneWidget);
  expect(find.text(entry ? '轻点记一笔，长按说话' : '点右上角「＋」添加账户'), findsOneWidget);
  expect((target.center - t.getCenter(anchor)).distance, lessThan(.1));
  expect(target.width, closeTo(target.height, .1));
  expect(painter.focus, target.inflate(4));
  expect(painter.radius, closeTo(target.width / 2 + 4, .1));
  expect(t.getRect(key('practice-bubble')).overlaps(target), isFalse);
  expect(key('guide-next').hitTestable(), findsOneWidget);
  for (final name in [
    'guide-edit-amount',
    'guide-edit-text',
    'hold-voice',
    'key-完成',
    'card-save',
  ]) {
    expect(key(name), findsNothing);
  }
}

Future<void> hit(WidgetTester t, String label) async {
  final button = key(label);
  await t.ensureVisible(button);
  await t.pumpAndSettle();
  await t.tap(button);
  await t.pumpAndSettle();
}

Future<void> open(WidgetTester t) async {
  await hit(t, 'tab-4');
  await t.tap(find.byIcon(Icons.settings_outlined));
  await t.pumpAndSettle();
  await hit(t, 'replay-tour');
  expect(key('try-ticket'), findsOneWidget);
}

void expectAligned(
  WidgetTester t,
  String lesson,
  Finder widget, {
  bool settled = true,
}) {
  final hotspot = t.getRect(key('try-$lesson'));
  final rect = t.getRect(widget);
  expect(
    (hotspot.topLeft - rect.topLeft).distance,
    lessThan(.1),
    reason: '$lesson origin',
  );
  expect(
    (hotspot.bottomRight - rect.bottomRight).distance,
    lessThan(.1),
    reason: '$lesson size',
  );
  if (!settled) return;
  final dynamic focus = t.widget<CustomPaint>(key('guide-focus')).painter;
  final Rect ring = focus.focus;
  expect(
    (ring.topLeft - rect.inflate(4).topLeft).distance,
    lessThan(.1),
    reason: '$lesson top',
  );
  expect(
    (ring.bottomRight - rect.inflate(4).bottomRight).distance,
    lessThan(.1),
    reason: '$lesson bottom',
  );
  final bubble = t.getRect(key('practice-bubble'));
  expect(bubble.overlaps(rect), isFalse, reason: lesson);
  expect(t.getRect(key('guide-next')).right, closeTo(bubble.right - 9, .25));
}

Future<void> startAt(WidgetTester t, String target) async {
  await boot(t, classic: true);
  await open(t);
  for (var i = 0; i < 6 && key('try-$target').evaluate().isEmpty; i++) {
    await hit(t, 'guide-next');
  }
  expect(key('try-$target'), findsOneWidget);
}

Future<void> startOfflineGuide(WidgetTester t) async {
  await hit(t, 'welcome-next');
  await hit(t, 'net-offline');
  for (var i = 0; i < 100 && key('try-ticket').evaluate().isEmpty; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 12)),
    );
    await t.pump(const Duration(milliseconds: 24));
  }
  await t.pumpAndSettle();
  expect(key('try-ticket'), findsOneWidget);
}

Future<void> closeLibrary(WidgetTester t, Library lib) async {
  await t.pumpWidget(const SizedBox());
  var flushed = false;
  lib.flush().then((_) => flushed = true);
  for (var i = 0; i < 100 && !flushed; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 12)),
    );
    await t.pump(const Duration(milliseconds: 22));
  }
  expect(flushed, isTrue);
}

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));

  testWidgets('report practice works on New Year and restores the live month', (
    t,
  ) async {
    final jan = DateTime(2027);
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(device, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(device, null));
    final root = (await t.runAsync(
      () => Directory.systemTemp.createTemp('tour-new-year-'),
    ))!;
    addTearDown(() => root.delete(recursive: true));
    final lib = Library.onDevice(root, clock: () => jan);
    await t.runAsync(() => lib.open());
    await mount(t, lib.book, lib.preferences, library: lib);
    final original = encodeBook(lib.book);
    await startOfflineGuide(t);
    for (var i = 0; i < 4; i++) {
      await hit(t, 'guide-next');
    }
    expect(key('report-trace'), findsOneWidget);
    expect(find.text('2026年12月支出'), findsOneWidget);
    expectAligned(t, 'graph', key('report-trace'));
    await t.drag(key('try-graph'), const Offset(-105, 0));
    await t.pumpAndSettle();
    expect(key('guide-checked'), findsOneWidget);
    await hit(t, 'guide-close');
    expect(key('report-trace'), findsNothing);
    expect(key('classic-total'), findsOneWidget);
    expect(today, jan);
    expect(encodeBook(lib.book), original);
    await open(t);
    for (var i = 0; i < 4; i++) {
      await hit(t, 'guide-next');
    }
    expectAligned(t, 'graph', key('report-trace'));
    await hit(t, 'guide-next');
    await hit(t, 'guide-prev');
    expectAligned(t, 'graph', key('report-trace'));
    await hit(t, 'guide-close');
    expect(today, jan);
    expect(encodeBook(lib.book), original);
    await closeLibrary(t, lib);
    expect(t.takeException(), isNull);
  });

  testWidgets('no visible trace teaches the report without a fake drag', (
    t,
  ) async {
    await startAt(t, 'calendar');
    final dynamic demo = t.state(find.byType(Overview));
    demo.hidden = true;
    await hit(t, 'guide-next');
    expect(key('report-trace'), findsNothing);
    expectAligned(t, 'graph', key('classic-total'));
    expect(key('guide-hint'), findsOneWidget);
    expect(find.textContaining('沿曲线'), findsNothing);
    await hit(t, 'guide-next');
    expectHint(t, 'wallet');
    await hit(t, 'guide-close');
    expect(t.takeException(), isNull);
  });

  testWidgets('calendar segments, day cells and pinches track the real zoom', (
    t,
  ) async {
    await startAt(t, 'calendar');
    final dynamic demo = t.state(find.byType(Overview));
    final dynamic calendar = demo.calendar;
    Offset level(int i) {
      final r = t.getRect(key('calendar-levels'));
      expect(t.getRect(key('try-calendar-levels')), r);
      return r.centerLeft + Offset((i + .5) * r.width / 3, 0);
    }

    Future<void> pick(int i) async {
      await t.tapAt(level(i));
      await t.pump();
      await t.pump(const Duration(milliseconds: 60));
      expect(calendar.level, i);
      expectAligned(t, 'calendar', key('calendar-atlas'), settled: false);
      await t.pumpAndSettle();
      expectAligned(t, 'calendar', key('calendar-atlas'));
      expect(t.takeException(), isNull);
    }

    // A tap in the weekday header is neither a date nor a zoom command.
    await t.tapAt(t.getTopLeft(key('calendar-atlas')) + const Offset(25, 12));
    await t.pumpAndSettle();
    expect(calendar.level, 1);
    expect(calendar.day, 0);
    expect(key('guide-untried'), findsOneWidget);
    await t.tapAt(dateCell(t, -8));
    await t.pumpAndSettle();
    expect(calendar.day, -8);
    expect(calendar.level, 1);
    expect(key('guide-checked'), findsOneWidget);
    await t.tapAt(dateCell(t, -8));
    await t.pumpAndSettle();
    expect(calendar.level, 2);
    expectAligned(t, 'calendar', key('calendar-atlas'));
    await pick(2);
    final detail = t.getRect(key('calendar-atlas'));
    await t.tapAt(detail.bottomRight - const Offset(22, 21));
    await t.pumpAndSettle();
    expect(calendar.day, isNot(-8));
    expect(calendar.level, 2);
    await pick(1);
    await pick(0);
    final Rect august = atlas(t).grid.miniMonth(8);
    await t.tapAt(t.getTopLeft(key('calendar-atlas')) + august.center);
    await t.pumpAndSettle();
    expect(calendar.level, 1);
    expect(calendar.date.month, 8);
    expectAligned(t, 'calendar', key('calendar-atlas'));

    // Reverse mid-zoom. Then zoom with two fingers into a day.
    await t.tapAt(level(0));
    await t.pump();
    await t.pump(const Duration(milliseconds: 65));
    await pick(2);
    await pick(1);
    final center = t.getCenter(key('try-calendar'));
    final a = await t.startGesture(center - const Offset(24, 0));
    final b = await t.startGesture(center + const Offset(24, 0));
    await a.moveTo(center - const Offset(72, 0));
    await b.moveTo(center + const Offset(72, 0));
    await t.pump();
    await a.up();
    await b.up();
    await t.pump();
    await t.pump(const Duration(milliseconds: 77));
    expectAligned(t, 'calendar', key('calendar-atlas'), settled: false);
    await t.pumpAndSettle();
    expect(calendar.level, 2);
    expectAligned(t, 'calendar', key('calendar-atlas'));
    final d = calendar.day;
    await t.fling(key('try-calendar'), const Offset(-121, 0), 800);
    await t.pumpAndSettle();
    expect(calendar.day, d + 1);
    await pick(1);
    await hit(t, 'guide-close');
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'add hints do not launch a form, record audio or create practice data',
    (t) async {
      await startAt(t, 'voice');
      final dynamic demo = t.state(find.byType(Overview));
      final original = encodeBook(demo.book);
      final messenger = t.binding.defaultBinaryMessenger;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(device, (call) async {
        calls.add(call.method);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(device, null));
      for (final step in ['voice', 'wallet']) {
        expectHint(t, step);
        final at = t.getCenter(key('try-$step'));
        await t.tapAt(at);
        await t.pumpAndSettle();
        await t.longPressAt(at);
        await t.pump(const Duration(seconds: 2));
        await t.pumpAndSettle();
        expectHint(t, step);
        expect(encodeBook(demo.book), original);
        if (step == 'voice') {
          for (var i = 0; i < 3; i++) {
            await hit(t, 'guide-next');
          }
        }
      }
      expect(calls, everyElement('powerSave'));
      await hit(t, 'guide-close');
      expect(key('replay-tour'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'local practice ignores configured cloud, previous chats and reply actions',
    (t) async {
      await startAt(t, 'assistant');
      final dynamic demo = t.state(find.byType(Overview));
      demo.online.setAllowed(Online.chat, true);
      demo.prefs['respondOnline'] = true;
      demo.book.options['questions'] = [
        <String, dynamic>{
          'online': false,
          'conversation': 'prior',
          'ask': '已有提问',
          'reply': '已有回答',
        },
      ];
      final original = encodeBook(demo.book);
      final calls = <String>[];
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(device, (call) async {
        calls.add(call.method);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(device, null));
      await hit(t, 'try-assistant');
      for (final id in [
        'chat-mode',
        'chat-history',
        'chat-settings',
        'chat-effort',
      ]) {
        expect(key(id), findsNothing);
      }
      expect(find.text('已有回答'), findsNothing);
      await hit(t, 'chat-send');
      expect(key('assistant-query'), findsOneWidget);
      final LedgerBook b = demo.book;
      const question = '今天花了多少';
      await t.enterText(key('assistant-query'), question);
      await t.testTextInput.receiveAction(TextInputAction.send);
      await t.pumpAndSettle();
      final reply = find.textContaining(
        b.answer(question).text.split('，').last,
      );
      expect(reply, findsOneWidget);
      await t.tap(reply);
      await t.pumpAndSettle();
      expect(key('assistant-query'), findsOneWidget);
      await hit(t, 'chat-prompt-0');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(key('try-assistant'), findsOneWidget);
      await hit(t, 'try-assistant');
      expect(find.text(question), findsNothing);
      await t.enterText(key('assistant-query'), '提醒时间怎么改？');
      await hit(t, 'chat-send');
      expect(find.textContaining('点这里打开'), findsNothing);
      await t.tap(find.byIcon(Icons.arrow_back_rounded).first);
      await t.pumpAndSettle();
      expect(key('try-assistant'), findsOneWidget);
      expect(encodeBook(demo.book), original);
      expect(calls, isEmpty);
      expect(demo.prefs['respondOnline'], isTrue);
      await hit(t, 'guide-next');
      expect(key('replay-tour'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'tour hotspots follow tab slides and settle after a mid-flight reversal',
    (t) async {
      await boot(t, classic: true);
      await open(t);
      await hit(t, 'guide-next');
      await hit(t, 'guide-next');
      final helper = find.byWidgetPredicate(
        (w) => w is ActionIcon && w.label == '问助手',
      );
      Future<void> partial(
        String lesson,
        Finder target, {
        bool back = false,
      }) async {
        await t.tap(key(back ? 'guide-prev' : 'guide-next'));
        await t.pump();
        await t.pump();
        await t.pump(const Duration(milliseconds: 60));
        expectAligned(t, lesson, target, settled: false);
      }

      await partial('calendar', key('calendar-atlas'));
      await partial('graph', key('report-trace'));
      await partial('calendar', key('calendar-atlas'), back: true);
      await t.pumpAndSettle();
      expectAligned(t, 'calendar', key('calendar-atlas'));
      await hit(t, 'try-calendar');
      expectAligned(t, 'calendar', key('calendar-atlas'));
      await hit(t, 'guide-next');
      expectAligned(t, 'graph', key('report-trace'));
      await partial('wallet', addAccount);
      await t.pumpAndSettle();
      expectAligned(t, 'wallet', addAccount);
      expectHint(t, 'wallet');
      await partial('assistant', helper);
      await t.pumpAndSettle();
      expectAligned(t, 'assistant', helper);
      await hit(t, 'guide-next');
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'fresh install teaches on the same route without recording, posting or extra Overview',
    (t) async {
      final messenger = t.binding.defaultBinaryMessenger;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(device, (call) async {
        calls.add(call.method);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(device, null));
      final root = (await t.runAsync(
        () => Directory.systemTemp.createTemp('tour-test-'),
      ))!;
      addTearDown(() => root.delete(recursive: true));
      final lib = Library(root, clock: () => sampleDay);
      await t.runAsync(() => lib.open());
      await mount(t, lib.book, lib.preferences, library: lib);
      final all = find.byType(Overview, skipOffstage: false);
      final dynamic host = t.state(all);
      final original = encodeBook(host.book);
      final route = ModalRoute.of(t.element(all));
      await startOfflineGuide(t);
      expect(all, findsOneWidget);
      expect(ModalRoute.of(t.element(key('practice-bubble'))), same(route));
      calls.clear();
      await t.fling(key('try-ticket'), const Offset(148, 0), 1350);
      await t.pumpAndSettle();
      expect(host.day, -1);
      await hit(t, 'guide-next');
      await hit(t, 'guide-next');
      expectHint(t, 'voice');
      final add = t.getCenter(key('try-voice'));
      await t.longPressAt(add);
      await t.pumpAndSettle();
      expectHint(t, 'voice');
      await hit(t, 'guide-next');
      expect(host.tab, 1);
      await hit(t, 'guide-next');
      expect(host.tab, 3);
      await hit(t, 'guide-next');
      expectHint(t, 'wallet');
      final card = t.getCenter(key('try-wallet'));
      await hit(t, 'guide-next');
      await hit(t, 'try-assistant');
      await t.enterText(key('assistant-query'), '今天花了多少');
      await hit(t, 'chat-send');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(key('try-assistant'), findsOneWidget);
      expect(ModalRoute.of(t.element(key('practice-bubble'))), same(route));
      expect(encodeBook(lib.book), original);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(t.state(all), same(host));
      expect(key('practice-bubble'), findsNothing);
      expect(encodeBook(lib.book), original);
      expect(calls, everyElement('powerSave'));
      // Replay the same coordinates without the coach. These must be the
      // actual entry and account actions, not a decorative duplicate.
      await t.tapAt(add);
      await t.pumpAndSettle();
      expect(key('key-完成'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await hit(t, 'tab-4');
      await t.tapAt(card);
      await t.pumpAndSettle();
      expect(key('card-save'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(encodeBook(lib.book), original);
      await closeLibrary(t, lib);
    },
  );

  testWidgets(
    'reduced motion highlights the real add button without a practice task',
    (t) async {
      await boot(t, classic: true);
      final dynamic owner = t.state(find.byType(Overview));
      owner.change(() => owner.reduced = true, local: true);
      await t.pumpAndSettle();
      await open(t);
      await hit(t, 'guide-next');
      await hit(t, 'guide-next');
      expectHint(t, 'voice');
      await hit(t, 'guide-next');
      expect(key('try-calendar'), findsOneWidget);
      await hit(t, 'guide-close');
      expect(key('replay-tour'), findsOneWidget);
    },
  );

  testWidgets('practice forwards the active gestures and isolates all edits', (
    t,
  ) async {
    final calls = <String>[];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(device, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(device, null));
    await boot(t, classic: true);
    final dynamic host = t.state(find.byType(Overview));
    final original = encodeBook(host.book);
    await open(t);
    calls.clear();
    final dynamic demo = t.state(find.byType(Overview));
    expect(identical(host.book, demo.book), isFalse);
    final LedgerBook b = demo.book;
    final initial = b.records.length;
    final wallet = b.balance('微信');
    await t.fling(key('try-ticket'), const Offset(152, 0), 1300);
    await t.pumpAndSettle();
    expect(demo.day, -1);
    await hit(t, 'guide-next');
    await t.fling(key('try-ruler'), const Offset(166, 0), 650);
    await t.pumpAndSettle();
    expect(demo.day, lessThan(-2));
    await hit(t, 'guide-next');
    expect(demo.day, 0);
    expectHint(t, 'voice');
    await hit(t, 'guide-next');
    expect(b.records.length, initial);
    expect(b.balance('微信'), wallet);
    expect(demo.tab, 1);
    final center = t.getCenter(key('try-calendar'));
    final a = await t.startGesture(center - const Offset(72, 0));
    final z = await t.startGesture(center + const Offset(72, 0));
    await a.moveTo(center - const Offset(24, 0));
    await z.moveTo(center + const Offset(24, 0));
    await t.pump();
    await a.up();
    await z.up();
    await t.pumpAndSettle();
    expect(demo.calendar.level, 0);
    await hit(t, 'guide-next');
    expect(demo.tab, 3);
    int cursor() {
      final dynamic painter = t
          .widget<CustomPaint>(
            find
                .descendant(
                  of: key('report-trace'),
                  matching: find.byType(CustomPaint),
                )
                .first,
          )
          .painter;
      return painter.at;
    }

    final start = cursor();
    await t.drag(key('try-graph'), const Offset(-97, 0));
    await t.pumpAndSettle();
    expect(cursor(), lessThan(start));
    final scrubbed = cursor();
    await t.tapAt(
      t.getRect(key('report-trace')).centerRight - const Offset(24, 0),
    );
    await t.pumpAndSettle();
    expect(cursor(), greaterThan(scrubbed));
    await t.longPressAt(
      t.getRect(key('report-trace')).centerLeft + const Offset(20, 0),
    );
    await t.pumpAndSettle();
    expect(cursor(), 0);
    await hit(t, 'guide-next');
    expect(demo.tab, 4);
    expectHint(t, 'wallet');
    expect(demo.account, isNull);
    await hit(t, 'guide-next');
    expect(demo.tab, 0);
    await hit(t, 'try-assistant');
    expect(find.text('本机助手 · 练习'), findsOneWidget);
    await t.enterText(key('assistant-query'), '今天花了多少');
    await hit(t, 'chat-send');
    expect(
      find.textContaining(b.answer('今天花了多少').text.split('，').last),
      findsOneWidget,
    );
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(key('try-assistant'), findsOneWidget);
    // The calendar checks the system battery saver. An exercise
    // must not touch a microphone, API credentials or the real library.
    expect(calls, everyElement('powerSave'));
    await hit(t, 'guide-next');
    expect(key('replay-tour'), findsOneWidget);
    expect(encodeBook(host.book), original);
    expect(host.tab, 4);
    await hit(t, 'replay-tour');
    final dynamic replay = t.state(find.byType(Overview));
    expect(replay.book.records.length, initial);
    await hit(t, 'guide-close');
    expect(key('replay-tour'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'each step swallows unrelated touches and can be revisited in reverse',
    (t) async {
      await startAt(t, 'ticket');
      final dynamic demo = t.state(find.byType(Overview));
      final original = encodeBook(demo.book);
      const lessons = [
        'ticket',
        'ruler',
        'voice',
        'calendar',
        'graph',
        'wallet',
        'assistant',
      ];
      for (final step in lessons) {
        final tab = demo.tab;
        expect(key('try-$step'), findsOneWidget);
        // The dock is not one of the permitted surfaces in this exercise.
        await t.tapAt(t.getCenter(key('tab-4')));
        await t.pumpAndSettle();
        expect(demo.tab, tab);
        expect(
          key(
            step == 'voice' || step == 'wallet'
                ? 'guide-hint'
                : 'guide-untried',
          ),
          findsOneWidget,
        );
        if (step != 'assistant') await hit(t, 'guide-next');
      }
      for (final step in lessons.reversed.skip(1)) {
        await hit(t, 'guide-prev');
        expect(key('try-$step'), findsOneWidget);
      }
      expect(key('guide-prev'), findsNothing);
      expect(encodeBook(demo.book), original);
      await hit(t, 'guide-close');
      expect(key('replay-tour'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'focus moves smoothly from receipt to ruler and on to the add button',
    (t) async {
      await boot(t, classic: true);
      await open(t);
      Rect focus() {
        final dynamic paint = t.widget<CustomPaint>(key('guide-focus')).painter;
        return paint.focus as Rect;
      }

      final start = focus();
      final bubble = t.getRect(key('practice-bubble'));
      await t.tap(key('guide-next'));
      await t.pump();
      await t.pump();
      await t.pump(const Duration(milliseconds: 150));
      final middle = focus();
      final middleBubble = t.getRect(key('practice-bubble'));
      await t.pumpAndSettle();
      final last = focus();
      expect(middle.center.dy, greaterThan(start.center.dy));
      expect(middle.center.dy, lessThan(last.center.dy));
      expect(middleBubble, isNot(bubble));
      expect(middleBubble, isNot(t.getRect(key('practice-bubble'))));
      await hit(t, 'guide-next');
      expectHint(t, 'voice');
      await t.tap(key('guide-next'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 80));
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(key('practice-bubble'), findsNothing);
      expect(key('replay-tour'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'narrow dark large text practice can skip or back out on any tab',
    (t) async {
      setBookDay(DateTime(2027, 5, 17));
      addTearDown(() => setBookDay(sampleDay));
      await boot(
        t,
        classic: true,
        night: true,
        size: const Size(320, 628),
        scale: 1.6,
      );
      await open(t);
      for (final step in [
        'ruler',
        'voice',
        'calendar',
        'graph',
        'wallet',
        'assistant',
      ]) {
        await hit(t, 'guide-next');
        expect(key('try-$step'), findsOneWidget);
        if (step == 'voice' || step == 'wallet') expectHint(t, step);
        if (step == 'calendar') {
          await hit(t, 'try-calendar-level-0');
          final r = t.getRect(key('practice-bubble'));
          expect(r.overlaps(t.getRect(key('calendar-levels'))), isFalse);
          expect(r.overlaps(t.getRect(key('calendar-atlas'))), isFalse);
          final Rect last = atlas(t).grid.miniMonth(12);
          await t.tapAt(t.getTopLeft(key('calendar-atlas')) + last.center);
          await t.pumpAndSettle();
          expect(atlas(t).widget.level, 1);
          expect(atlas(t).first.month, 12);
        }
        expect(t.takeException(), isNull);
      }
      await hit(t, 'guide-prev');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(key('replay-tour'), findsOneWidget);
      expect(key('practice-bubble'), findsNothing);
    },
  );
}
