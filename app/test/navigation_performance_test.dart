import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/calendar_ripples.dart';
import 'package:ledger/main.dart' show Overview, type;
import 'package:material_ui/material_ui.dart';

import 'overview_test.dart' show boot;

Finder _key(String id) => find.byKey(Key(id));
const _tick = Duration(microseconds: 8333);

// Compare the soft month against live typesetting at the same device scale.
// The only expected difference is interpolation on the very faint contours.
Future<void> _checkNumeral(WidgetTester t, double ratio) async {
  final marker = _key('calendar-watermark');
  final ink = t.widget<RawImage>(marker);
  final context = t.element(marker);
  final size = t.getSize(marker);
  final bleed =
      t.getRect(marker).right - t.getRect(find.byType(Overview)).right - 5;
  final text = TextPainter(
    text: TextSpan(
      text: '12',
      style: DefaultTextStyle.of(context).style.merge(
        type(
          218,
          spacing: -13,
          color: Colors.white.withValues(alpha: .108),
          weight: FontWeight.w900,
          height: 1.205,
        ),
      ),
    ),
    textDirection: Directionality.of(context),
    locale: Localizations.maybeLocaleOf(context),
  )..layout();
  Future<ByteData> capture(bool original) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(ratio);
    if (original) {
      text.paint(canvas, Offset(size.width - text.width - bleed, 0));
    } else {
      canvas.drawImage(
        ink.image!,
        Offset.zero,
        Paint()..filterQuality = ink.filterQuality,
      );
    }
    final picture = recorder.endRecording();
    final image = await picture.toImage(
      (size.width * ratio).ceil(),
      (size.height * ratio).ceil(),
    );
    try {
      return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    } finally {
      image.dispose();
      picture.dispose();
    }
  }

  try {
    final before = await capture(true), after = await capture(false);
    var original = 0, error = 0;
    for (var i = 3; i < before.lengthInBytes; i += 4) {
      original += before.getUint8(i);
      error += (before.getUint8(i) - after.getUint8(i)).abs();
    }
    expect(original, greaterThan(0));
    expect(error / original, lessThan(.035));
  } finally {
    text.dispose();
  }
}

void main() {
  setUp(() => setBookDay(sampleDay));

  testWidgets('a dock gesture presses once and does not tick again on commit', (
    t,
  ) async {
    await boot(t, classic: true, referenceSurface: true);
    final dynamic owner = t.state(find.byType(Overview));
    final haptics = <Object?>[];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') haptics.add(call.arguments);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    const press = 'HapticFeedbackType.lightImpact';
    const step = 'HapticFeedbackType.selectionClick';
    await t.tap(_key('tab-1'));
    await t.pumpAndSettle();
    expect(haptics, [press]);
    haptics.clear();
    final drag = await t.startGesture(t.getCenter(_key('tab-1')));
    await drag.moveBy(const Offset(21, 0));
    await t.pump(_tick);
    expect(haptics, [press]);
    await drag.moveTo(t.getCenter(_key('tab-3')));
    await t.pump(_tick);
    expect(haptics, [press, step]);
    await drag.up();
    await t.pumpAndSettle();
    expect(owner.tab, 3);
    expect(haptics, [press, step]);
    haptics.clear();
    owner.change(() => owner.haptics = false, local: true);
    await t.pump();
    await t.tap(_key('tab-0'));
    await t.pumpAndSettle();
    expect(haptics, isEmpty);
  });

  testWidgets('calendar waits for the tab fade without blocking day input', (
    t,
  ) async {
    await boot(
      t,
      classic: true,
      referenceSurface: true,
      size: const Size(360, 745),
    );
    final dynamic owner = t.state(find.byType(Overview));
    await t.tap(_key('tab-1'));
    await t.pump();
    await t.pump(_tick);
    final grid = find.byType(CalendarRippleGrid);
    final first = t.widget<CalendarRippleGrid>(grid);
    for (int i = 0; i < 11; i++) {
      await t.pump(_tick);
      expect(t.widget(grid), same(first));
    }
    await t.tap(_key('date--1'));
    await t.pump();
    expect(owner.calendar.day, -1);
    await t.pump(const Duration(milliseconds: 95));
    await t.pump(const Duration(milliseconds: 35));
    await t.pump(const Duration(milliseconds: 65));
    await t.tap(_key('tab-0'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    await t.tap(_key('tab-1'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 90));
    expect(grid, findsOneWidget);
    await t.pump(const Duration(milliseconds: 180));
    await t.pump(const Duration(milliseconds: 65));
    expect(t.takeException(), isNull);
  });

  testWidgets('dock motion leaves the tab controls and outer surface intact', (
    t,
  ) async {
    await boot(
      t,
      classic: true,
      referenceSurface: true,
      size: const Size(360, 720),
    );
    final controls = [
      for (final i in [0, 1, 3, 4]) t.widget(_key('tab-$i')),
    ];
    final shell = t.renderObject<RenderRepaintBoundary>(
      find
          .ancestor(
            of: _key('dock-search'),
            matching: find.byType(RepaintBoundary),
          )
          .first,
    )..debugResetMetrics();
    final start = t.getCenter(_key('tab-0'));
    final drag = await t.startGesture(start);
    await drag.moveBy(const Offset(30, 0));
    await t.pump();
    for (var i = 1; i <= 12; i++) {
      final delta = Offset(i * 6.0 + 30, 0);
      await drag.moveTo(start + delta);
      await t.pump(_tick);
      expect(
        t.getCenter(_key('dock-lens')).dx,
        closeTo(start.dx + delta.dx, .01),
      );
    }
    final paints =
        shell.debugSymmetricPaintCount + shell.debugAsymmetricPaintCount;
    expect(paints, 0, reason: 'Search and shadow should stay cached.');
    for (final (index, tab) in [0, 1, 3, 4].indexed) {
      expect(t.widget(_key('tab-$tab')), same(controls[index]));
    }
    await drag.up();
    await t.pumpAndSettle();
    final dynamic owner = t.state(find.byType(Overview));
    final target = t.getCenter(_key('tab-${owner.tab}'));
    expect(t.getCenter(_key('dock-lens')).dx, closeTo(target.dx, .01));
  });

  testWidgets('split glass groups only its own two non-overlapping blurs', (
    t,
  ) async {
    await boot(t, classic: true, referenceSurface: true);
    final dynamic owner = t.state(find.byType(Overview));
    owner.change(() => owner.prefs['dock'] = 1, local: true);
    await t.pumpAndSettle();
    BackdropFilter filter(String key) => t.widget<BackdropFilter>(
      find.ancestor(of: _key(key), matching: find.byType(BackdropFilter)).first,
    );
    final main = filter('dock'), search = filter('dock-search');
    expect(main.backdropGroupKey, isNotNull);
    expect(search.backdropGroupKey, same(main.backdropGroupKey));
    expect(search.filter, equals(main.filter));
    expect(
      t.getRect(_key('dock')).overlaps(t.getRect(_key('dock-search'))),
      isFalse,
    );
    await t.drag(_key('tab-0'), const Offset(164, 0));
    await t.pumpAndSettle();
    expect(owner.tab, isNot(0));
    expect(filter('dock').backdropGroupKey, same(main.backdropGroupKey));
  });

  testWidgets('low memory releases receipt textures even during a turn', (
    t,
  ) async {
    await boot(t, classic: true, referenceSurface: true);
    final deck = _key('deck');
    final finger = await t.startGesture(t.getCenter(deck));
    await finger.moveBy(const Offset(-90, 0));
    await t.pump(_tick);
    final previous = ui.Image.onDispose;
    final freed = <(int, int)>{};
    try {
      ui.Image.onDispose = (image) {
        freed.add((image.width, image.height));
        previous?.call(image);
      };
      t.binding.handleMemoryPressure();
    } finally {
      ui.Image.onDispose = previous;
    }
    await finger.moveBy(const Offset(-60, 0));
    await t.pump(_tick);
    await finger.up();
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(freed, contains((520, 720)), reason: 'back of the receipt deck');
    expect(freed, contains((754, 1014)), reason: 'front of the receipt');
    await t.drag(deck, const Offset(187, 0));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets('calendar numerals remain sharp after a resize', (t) async {
    await boot(t, classic: true, referenceSurface: true);
    await t.pump();
    await t.tap(_key('tab-1'));
    await t.pumpAndSettle();
    for (final scale in [3.25, 2.0]) {
      t.view.devicePixelRatio = scale;
      t.view.physicalSize = scale == 3.25
          ? const Size(1280, 2772)
          : const Size(720, 1440);
      await t.pumpAndSettle();
      await t.runAsync(() => _checkNumeral(t, scale));
      expect(t.takeException(), isNull);
      t.binding.handleMemoryPressure();
      await t.pumpAndSettle();
    }
  });

  testWidgets(
    'month swipes only resize when rows change and keep fractional height',
    (t) async {
      await boot(
        t,
        classic: true,
        referenceSurface: true,
        size: const Size(360, 745),
      );
      await t.tap(_key('tab-1'));
      await t.pumpAndSettle();
      final pager = _key('calendar-swipe');
      final pages = t.widget<PageView>(pager).controller!;
      final start = pages.page!;
      final step = t
          .widget<CalendarRippleGrid>(find.byType(CalendarRippleGrid))
          .step;
      final height = t.getSize(pager).height;
      final viewport = find
          .ancestor(of: pager, matching: find.byType(SizedBox))
          .first;
      final box = t.widget(viewport);
      expect(height, closeTo(step * 5 + 6, .01));
      final drag = await t.startGesture(t.getCenter(pager));
      // Dec 2026 and Jan 2027 both use five rows starting on Monday.
      await drag.moveBy(const Offset(-39, 0));
      await t.pump();
      for (var i = 0; i < 10; i++) {
        await drag.moveBy(const Offset(-7, 0));
        await t.pump(_tick);
        expect(t.widget(viewport), same(box));
      }
      expect(pages.page!, greaterThan(start + .15));
      await drag.cancel();
      await t.pumpAndSettle();
      expect(pages.page, start);
      // November needs six. The old height interpolation must be continuous.
      final reverse = await t.startGesture(t.getCenter(pager));
      await reverse.moveBy(const Offset(39, 0));
      await t.pump();
      for (var i = 0; i < 10; i++) {
        await reverse.moveBy(const Offset(7, 0));
        await t.pump(_tick);
        expect(
          t.getSize(pager).height,
          closeTo(height + (start - pages.page!) * step, .01),
        );
      }
      expect(pages.page!, lessThan(start - .15));
      await reverse.cancel();
      await t.pumpAndSettle();
      expect(t.getSize(pager).height, closeTo(height, .01));
      final dynamic owner = t.state(find.byType(Overview));
      owner.mutate(() => owner.book.weekStart = DateTime.wednesday);
      await t.pumpAndSettle();
      expect(t.getSize(pager).height, closeTo(step * 6 + 6, .01));
      expect(pages.page, start);
      expect(t.takeException(), isNull);
    },
  );
}
