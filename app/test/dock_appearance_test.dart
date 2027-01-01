import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/main.dart' show Overview;
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;

Finder control(String name) => find.byKey(Key(name));
const tabs = [0, 1, 3, 4];

// Only the generated grass is sampled. Exclude text, the active gold stroke,
// and flowers without keeping a device-dependent golden image.
Future<List<double>> grassLevels(WidgetTester t) async {
  final dock = find
      .ancestor(
        of: control('dock-search'),
        matching: find.byType(RepaintBoundary),
      )
      .first;
  final surface = t.renderObject<RenderRepaintBoundary>(dock);
  final centers = [
    for (final i in tabs) surface.globalToLocal(t.getCenter(control('tab-$i'))),
  ];
  return (await t.runAsync(() async {
    final frame = await surface.toImage(pixelRatio: 2);
    try {
      final raw = (await frame.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      final result = <double>[];
      for (final c in centers) {
        var sum = 0.0, count = 0;
        final cx = (c.dx * 2).round(), cy = (c.dy * 2).round();
        for (int y = cy - 44; y < cy + 44; y++) {
          for (int x = cx - 44; x < cx + 44; x++) {
            final off = (y * frame.width + x) * 4;
            final r = raw.getUint8(off),
                g = raw.getUint8(off + 1),
                b = raw.getUint8(off + 2);
            if (g <= r + 8 || g <= b + 18) continue;
            sum += r * .21 + g * .72 + b * .07;
            count++;
          }
        }
        expect(count, greaterThan(1500));
        result.add(sum / count);
      }
      return result;
    } finally {
      frame.dispose();
    }
  }))!;
}

// Snapshot the transparent foreground alone. Static texture, caption, lens
// and glyph movement cannot count as a blade, frost or wheat response.
Future<List<int>> _tips(WidgetTester t) async {
  final boundary = find
      .ancestor(
        of: control('dock-plants'),
        matching: find.byType(RepaintBoundary),
      )
      .first;
  final paint = t.renderObject<RenderRepaintBoundary>(boundary);
  return (await t.runAsync(() async {
    final image = await paint.toImage(pixelRatio: 2);
    try {
      final data = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      return data.buffer.asUint32List();
    } finally {
      image.dispose();
    }
  }))!;
}

void main() {
  testWidgets(
    'F55 F56 the three materials brush locally and settle with no running timer',
    (t) async {
      await boot(
        t,
        classic: true,
        referenceSurface: true,
        size: const Size(360, 720),
      );
      final dynamic o = t.state(find.byType(Overview));
      int distance(List<int> a, List<int> b) {
        expect(b.length, a.length);
        int changed = 0;
        for (int i = 0; i < a.length; i++) {
          if (a[i] != b[i]) changed++;
        }
        return changed;
      }

      for (final reduce in [false, true]) {
        for (final style in [2, 3, 4]) {
          o.change(() {
            o.reduced = reduce;
            o.prefs['dock'] = style;
          }, local: true);
          await t.pumpAndSettle();
          final idle = await _tips(t);
          final pt = t.getCenter(control('tab-0'));
          final drag = await t.startGesture(pt);
          await drag.moveBy(const Offset(31, 0));
          await t.pump();
          await drag.moveTo(t.getCenter(control('tab-1')));
          await t.pump(const Duration(milliseconds: 210));
          final near = await _tips(t);
          await drag.moveTo(t.getCenter(control('tab-3')));
          await t.pump(const Duration(milliseconds: 30));
          final far = await _tips(t);
          expect(
            distance(near, idle),
            reduce ? equals(0) : greaterThan(50),
            reason: 'surface $style',
          );
          expect(distance(far, near), reduce ? equals(0) : greaterThan(90));
          await drag.cancel();
          await t.pumpAndSettle();
          expect(distance(await _tips(t), idle), 0);
          expect(t.binding.hasScheduledFrame, isFalse);
          expect(t.takeException(), isNull);
        }
      }
    },
  );

  testWidgets(
    'meadow light moves to the selected tab and leaves the other grass unchanged',
    (t) async {
      await boot(
        t,
        classic: true,
        referenceSurface: true,
        size: const Size(360, 720),
      );
      final unlit = <int, double>{};
      for (final i in tabs) {
        if (i != 0) {
          await t.tap(control('tab-$i'));
          await t.pumpAndSettle();
        }
        final levels = await grassLevels(t);
        final selected = levels[tabs.indexOf(i)];
        for (final (j, level) in levels.indexed) {
          if (tabs[j] == i) continue;
          expect(selected - level, greaterThan(16));
          expect(level, closeTo(unlit.putIfAbsent(j, () => level), 1));
        }
        expect(selected, inInclusiveRange(104, 139));
      }
    },
  );

  testWidgets(
    'non-classic surfaces keep the previous search and indicator sizes',
    (t) async {
      await boot(t);
      final dynamic owner = t.state(find.byType(Overview));
      owner.change(() {
        owner.prefs['dock'] = 2;
      }, local: true);
      await t.pumpAndSettle();
      final search = control('dock-search');
      expect(t.getSize(search), const Size.square(65));
      expect(
        t
            .widget<Icon>(
              find.descendant(of: search, matching: find.byType(Icon)),
            )
            .size,
        30,
      );
      final lens = t.widget<DecoratedBox>(control('dock-lens'));
      expect(
        (lens.decoration as BoxDecoration).gradient,
        isA<LinearGradient>(),
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'drag moves the light, search retains its entire tap and long press target',
    (t) async {
      await boot(
        t,
        classic: true,
        referenceSurface: true,
        size: const Size(360, 720),
      );
      final target = control('dock-search');
      expect(t.getSize(target), const Size.square(64));
      final icon = t.widget<Icon>(
        find.descendant(of: target, matching: find.byType(Icon)),
      );
      expect(icon.size, 38);
      final start = t.getCenter(control('tab-0')),
          end = t.getCenter(control('tab-4'));
      final g = await t.startGesture(start);
      await g.moveBy(const Offset(36, 0));
      await t.pump();
      await g.moveTo(end);
      await t.pump(const Duration(milliseconds: 70));
      expect(t.getCenter(control('dock-lens')).dx, closeTo(end.dx, 1));
      await g.up();
      await t.pumpAndSettle();
      expect(find.text('净资产'), findsOneWidget);
      final left = t.getTopLeft(target) + const Offset(2, 32);
      await t.longPressAt(left);
      await t.pumpAndSettle();
      expect(control('direct-actions'), findsOneWidget);
      expect(find.text('长按搜索'), findsOneWidget);
      expect(control('direct-clear'), findsNothing);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.tapAt(left);
      await t.pumpAndSettle();
      expect(control('global-query'), findsOneWidget);
    },
  );

  testWidgets(
    'reduce motion snaps selection and changing surfaces restores the original lens',
    (t) async {
      await boot(
        t,
        classic: true,
        referenceSurface: true,
        night: true,
        size: const Size(320, 620),
        scale: 2,
      );
      final dynamic owner = t.state(find.byType(Overview));
      final lens = control('dock-lens');
      Gradient? light() =>
          (t.widget<DecoratedBox>(lens).decoration as BoxDecoration).gradient;
      owner.change(() {
        owner.reduced = true;
      }, local: true);
      await t.pumpAndSettle();
      await t.tap(control('tab-4'));
      await t.pump();
      expect(
        t.getCenter(lens).dx,
        closeTo(t.getCenter(control('tab-4')).dx, .1),
      );
      expect(light(), isA<RadialGradient>());
      for (final style in [1, 3, 4, 2]) {
        owner.change(() {
          owner.prefs['dock'] = style;
        }, local: true);
        await t.pumpAndSettle();
        expect(
          light(),
          style == 2 ? isA<RadialGradient>() : isA<LinearGradient>(),
        );
      }
      for (final w in [360, 365, 378, 386, 395, 404, 420, 320]) {
        t.view.physicalSize = Size(w.toDouble(), 682);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      }
    },
  );
}
