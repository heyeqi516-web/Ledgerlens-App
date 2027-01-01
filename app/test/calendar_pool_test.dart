import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/services.dart' show FontLoader, rootBundle;

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show device, Ledger;
import 'package:ledger/period.dart' show DaySpan;
import 'package:material_ui/material_ui.dart'
    show debugDisableShadows, Size, Brightness;
import 'package:ledger/storage.dart';

import 'bills_test.dart' as menu show hit;
import 'setup_checklist_test.dart' show mount;
import 'studio_calendar_test.dart' show pinch;
import 'studio_harness.dart';
import 'studio_sample.dart' show dateCell, dragDates;

class _Preferences extends Library {
  _Preferences() : super(Directory('.')) {
    preferences['haptics'] = false;
    sample = _book();
    personal = LedgerBook.blank();
  }
  final writes = <bool>[];
  @override
  Future<bool> save({bool prefsOnly = false}) async {
    if (prefsOnly && preferences['pool'] is bool) {
      writes.add(preferences['pool'] as bool);
    }
    return true;
  }
}

LedgerBook _book() {
  final b = LedgerBook.blank(demo: true)
    ..accounts.add(Account('card', '卡', 100000))
    ..budget = 10000
    ..weekBudget = 10000;
  final first = b.postEntry(
    const Entry(-3, '09:00', '早饭', 6000, Kind.food, account: 'card'),
  );
  b.postEntry(
    const Entry(
      -2,
      '09:00',
      '垫付',
      7000,
      Kind.food,
      account: 'card',
      excludeBudget: true,
    ),
  );
  b.refund(first, 2000, day: -1, time: '09:00', account: 'card');
  b.postEntry(const Entry(0, '09:00', '早饭', 1000, Kind.food, account: 'card'));
  return b;
}

dynamic _pool(WidgetTester t) => t.state(id('calendar-pool'));

Future<void> _show(
  WidgetTester t, {
  bool narrow = false,
  Json? prefs,
  LedgerBook? book,
}) async {
  await mount(t, book ?? _book(), prefs ?? {'pool': true}, narrow: narrow);
  await go(t, 1);
}

void main() {
  if (_font.isNotEmpty) _renderPool();
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));
  testWidgets(
    'only a saved boolean true survives startup; weather stays retired',
    (t) async {
      for (final value in [null, false, 'true', 1, true]) {
        final prefs = <String, dynamic>{'pool': ?value, 'weatherAuto': true};
        await _show(t, prefs: prefs);
        expect(prefs.containsKey('weatherAuto'), isFalse);
        expect(prefs['pool'], value);
        expect(
          id('calendar-water'),
          value == true ? findsOneWidget : findsNothing,
        );
        expect(id('drain'), findsNothing);
      }
    },
  );

  testWidgets(
    'Appearance writes only preferences, and both choices survive recreation',
    (t) async {
      final channel =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      channel.setMockMethodCallHandler(device, (call) async => null);
      addTearDown(() => channel.setMockMethodCallHandler(device, null));
      final store = _Preferences();
      Future<void> open() async =>
          mount(t, store.book, store.preferences, library: store);
      await open();
      for (final enabled in [true, false]) {
        await go(t, 0);
        await hit(t, 'dock-search');
        await menu.hit(t, find.text('全部设置'));
        await menu.hit(t, id('appearance'));
        await menu.hit(t, id('calendar-pool-toggle'));
        expect(store.writes.last, enabled);
        await open();
        await go(t, 1);
        expect(id('calendar-pool'), enabled ? findsOneWidget : findsNothing);
      }
    },
  );

  testWidgets(
    'the pool and its legend never expose budget waterlines or spend labels',
    (t) async {
      final b = _book();
      await _show(t, book: b);
      final host = ownerOf(t);
      final frame = t.getRect(id('calendar-water'));
      host.change(() {
        b.budget = 100;
        b.touch();
      });
      await t.pumpAndSettle();
      expect(t.getRect(id('calendar-water')), frame);
      expect(id('calendar-water-label'), findsNothing);
      await hit(t, 'calendar-legend');
      expect(find.textContaining('橙色表示超出部分'), findsNothing);
      await back(t);
      await t.tapAt(dateCell(t, -3));
      await t.pump();
      await t.pump(const Duration(milliseconds: 53));
      host.change(() => host.hidden = true);
      await t.pump();
      expect(find.semantics.byLabel(RegExp('月预算剩余|周预算剩余|，支出 ')), findsNothing);
      expect(t.getRect(id('calendar-water')), frame);
      expect(host.book.records.length, 4);
    },
  );

  testWidgets(
    'touch, damped waves, two-finger zoom, paging and range selection share the same dates',
    (t) async {
      await _show(t, narrow: true);
      final pool = _pool(t), owner = ownerOf(t);
      final origin = dateCell(t, -11);
      final water = t.getRect(id('calendar-water'));
      final g = await t.startGesture(origin);
      await t.pump();
      await t.pump(const Duration(milliseconds: 73));
      final Offset point = pool.surface.rings.single.point;
      expect(point.dx, closeTo((origin.dx - water.left) / water.width, .001));
      expect(point.dy, closeTo((origin.dy - water.top) / water.height, .001));
      expect(
        (pool.surface.height as List<double>).any((y) => y.abs() > .2),
        isTrue,
      );
      // Sample a point on the moving front and the same point at rest.
      // Hit regions stay fixed even while a date shifts optically.
      final sample = origin - water.topLeft + const Offset(24, 0);
      Offset shift() => pool.surface.refraction(sample, water.size);
      expect(shift().dx.abs(), inInclusiveRange(1.0, 3.7));
      await g.up();
      await t.pumpAndSettle();
      expect(owner.calendar.day, -11);
      expect(pool.clock.isActive, isFalse);
      expect(pool.surface.height, everyElement(0));
      expect(shift(), Offset.zero);
      final phase = pool.surface.drift;
      await t.pump(const Duration(milliseconds: 750));
      expect(pool.surface.drift, phase);
      expect(pool.clock.isActive, isFalse);
      await pinch(t, dateCell(t, -11), 28, 65);
      expect(owner.calendar.level, 2);
      await t.fling(id('g-lens'), const Offset(-181, 1), 1400);
      await t.pumpAndSettle();
      expect(owner.calendar.day, -10);
      await pinch(t, t.getCenter(id('g-lens')), 66, 26);
      expect(owner.calendar.level, 1);
      final drag = await dragDates(t, -3, -1);
      await drag.up();
      await t.pumpAndSettle();
      expect(owner.calendar.span, const DaySpan(-3, -1));
      await hit(t, 'calendar-cancel');
      await hit(t, 'calendar-level-0');
      expect(id('calendar-water-label'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'a sideways drag leaves momentum; covering the calendar stops it',
    (t) async {
      await _show(t);
      final pool = _pool(t);
      final lens = t.widget(id('calendar-atlas'));
      final g = await t.startGesture(t.getCenter(id('g-lens')));
      await t.pump();
      await g.moveBy(const Offset(-25, 0));
      await t.pump(const Duration(milliseconds: 24));
      await g.cancel();
      final List<double> first = List<double>.of(
        pool.surface.height as List<double>,
      );
      expect(first.first, lessThan(first.last));
      await t.pump(const Duration(milliseconds: 48));
      expect(pool.surface.height, isNot(equals(first)));
      expect(t.widget(id('calendar-atlas')), same(lens));
      await t.tap(id('calendar-legend'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 58));
      expect(pool.clock.isActive, isFalse);
      expect(pool.surface.rings, isEmpty);
      await t.pumpAndSettle();
      await back(t);
      expect(pool.clock.isActive, isFalse);
    },
  );

  testWidgets(
    'entering reduced motion mid-wave retires light and keeps the static layer',
    (t) async {
      await _show(t);
      final pool = _pool(t), host = ownerOf(t);
      final gesture = await t.startGesture(dateCell(t, -2));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      await gesture.cancel();
      expect(pool.clock.isActive, isTrue);
      host.change(() => host.reduced = true);
      await t.pumpAndSettle();
      expect(pool.clock.isActive, isFalse);
      expect(pool.surface.light, isNull);
      expect(pool.surface.rings, isEmpty);
      var repaints = 0;
      void changed() => repaints++;
      pool.surface.addListener(changed);
      host.change(() => host.haptics = !host.haptics);
      await t.pumpAndSettle();
      pool.surface.removeListener(changed);
      expect(repaints, 0);
      host.change(() => host.reduced = false);
      await t.pumpAndSettle();
      expect(pool.moving, isTrue);
      await t.tapAt(dateCell(t, -1));
      await t.pumpAndSettle();
      expect(host.calendar.day, -1);
      expect(pool.clock.isActive, isFalse);
    },
  );

  testWidgets(
    'reduced motion and battery saver show static water, without touch ticks',
    (t) async {
      final channel =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      channel.setMockMethodCallHandler(
        device,
        (call) async => call.method == 'powerSave' ? true : null,
      );
      addTearDown(() => channel.setMockMethodCallHandler(device, null));
      for (final reduced in [false, true]) {
        if (reduced) channel.setMockMethodCallHandler(device, null);
        await _show(t, prefs: {'pool': true, 'reduced': reduced});
        final pool = _pool(t);
        expect(pool.moving, isFalse);
        expect(pool.surface.light, isNull);
        await t.tapAt(dateCell(t, -3));
        await t.pump();
        expect(ownerOf(t).calendar.day, -3);
        expect(pool.surface.rings, isEmpty);
        expect(pool.clock.isActive, isFalse);
        await t.pumpAndSettle();
      }
    },
  );
}

const _font = String.fromEnvironment('LEDGER_REVIEW_FONT');
var _loaded = false;
Future<void> _loadFonts(WidgetTester tester) async {
  if (_loaded || _font.isEmpty) return;
  await tester.runAsync(() async {
    final data = File(_font).readAsBytesSync().buffer.asByteData();
    for (final name in ['Roboto', 'Ahem', 'sans-serif']) {
      await (FontLoader(name)..addFont(Future.value(data))).load();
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
    _loaded = true;
  });
}

Future<void> _inspect(WidgetTester tester, String path) async {
  expect(tester.takeException(), isNull, reason: path);
  if (_font.isEmpty) return;
  final layer = tester.binding.renderViews.single.debugLayer! as OffsetLayer;
  await tester.runAsync(() async {
    final image = await layer.toImage(
      Offset.zero & tester.view.physicalSize,
      pixelRatio: 3.25,
    );
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final target = File('build/pool-review/$path.png');
      await target.parent.create(recursive: true);
      await target.writeAsBytes(data!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

void _renderPool() {
  for (final dark in [false, true]) {
    final variant = dark ? 'night' : 'day';
    testWidgets('render pool $variant', (t) async {
      final shadows = debugDisableShadows;
      debugDisableShadows = false;
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1280 / 3.25, 2772 / 3.25);
      t.view.padding = const FakeViewPadding(top: 32, bottom: 18);
      t.platformDispatcher.platformBrightnessTestValue = dark
          ? Brightness.dark
          : Brightness.light;
      addTearDown(() {
        t.view.reset();
        t.platformDispatcher.clearAllTestValues();
        debugDisableShadows = shadows;
      });
      await _loadFonts(t);
      await t.pumpWidget(const Ledger(planG: false));
      await t.pumpAndSettle();
      final host = ownerOf(t);
      host.change(() => host.prefs['pool'] = true);
      await go(t, 1);
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await t.pumpAndSettle();
      final pool = _pool(t);
      await _inspect(t, '$variant-rest');
      final gesture = await t.startGesture(dateCell(t, -12));
      await t.pump();
      await t.pump(const Duration(milliseconds: 141));
      await _inspect(t, '$variant-wave');
      await t.pump(const Duration(milliseconds: 191));
      await _inspect(t, '$variant-travel');
      await gesture.cancel();
      await t.pumpAndSettle();
      host.change(() => host.reduced = true);
      await t.pumpAndSettle();
      await _inspect(t, '$variant-still');
      expect(pool.clock.isActive, isFalse);
    });
  }
}
