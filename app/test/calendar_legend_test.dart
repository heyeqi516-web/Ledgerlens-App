import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart' show sampleDay, setBookDay;
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;
import 'studio_harness.dart' show go, ownerOf, id, back, hit;
import 'studio_sample.dart' show atlas;

const _font = String.fromEnvironment('LEDGER_REVIEW_FONT');
Future<void> _load(WidgetTester t) async {
  if (_font.isEmpty) return;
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

Future<void> _frame(WidgetTester t, String name) async {
  expect(t.takeException(), isNull);
  if (_font.isEmpty) return;
  final layer = t.binding.renderViews.single.debugLayer! as OffsetLayer;
  await t.runAsync(() async {
    final image = await layer.toImage(
      Offset.zero & t.view.physicalSize,
      pixelRatio: 3.25,
    );
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final target = File('build/cal-key/$name.png');
      await target.parent.create(recursive: true);
      await target.writeAsBytes(data!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));
  for (final narrow in [false, true]) {
    final mode = narrow ? 'compact-dark' : 'phone-light';
    testWidgets('calendar key and exact level taps at $mode', (t) async {
      await _load(t);
      await boot(
        t,
        classic: true,
        night: narrow,
        scale: narrow ? 1.8 : 1,
        size: narrow
            ? const Size(320, 640)
            : const Size(1280 / 3.25, 2772 / 3.25),
      );
      await go(t, 1);
      final owner = ownerOf(t);
      final original = owner.calendar.day;
      final info = id('calendar-legend');
      expect(t.getSize(info).shortestSide, greaterThanOrEqualTo(48));
      expect(
        t.getRect(info).overlaps(t.getRect(id('calendar-range'))),
        isFalse,
      );
      await _frame(t, '$mode-month');
      await hit(t, 'calendar-legend');
      await _frame(t, '$mode-month-key');
      expect(find.textContaining('CNY'), findsOneWidget);
      expect(find.text('同日另有收入'), findsOneWidget);
      expect(find.text('待办账单'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('空圈，待办账单')), findsOneWidget);
      expect(find.textContaining('还款日'), findsOneWidget);
      await back(t);
      for (final level in [2, 1, 0, 2, 0, 1]) {
        final button = t.getRect(id('calendar-level-$level'));
        expect(button.width, greaterThanOrEqualTo(44));
        expect(button.height, greaterThanOrEqualTo(48));
        await t.tapAt(
          Offset(
            level == 2 ? button.left + 1 : button.right - 1,
            button.center.dy,
          ),
        );
        await t.pumpAndSettle();
        expect(owner.calendar.level, level);
        expect(atlas(t).phase.value, level);
        expect(owner.calendar.day, original);
      }
      for (final level in [0, 2]) {
        await hit(t, 'calendar-level-$level');
        await _frame(t, '$mode-$level');
        await hit(t, 'calendar-legend');
        expect(find.text(level == 0 ? '每月净支出' : '点周历切换日期'), findsOneWidget);
        await back(t);
        expect(owner.calendar.level, level);
        await back(t);
        expect(owner.calendar.level, 1);
        expect(atlas(t).phase.value, 1);
        expect(owner.calendar.day, original);
      }
      owner.change(() => owner.hidden = true);
      await t.pumpAndSettle();
      await hit(t, 'calendar-legend');
      expect(find.text('金额已隐藏'), findsWidgets);
      expect(find.text('选中日期'), findsOneWidget);
      expect(find.textContaining('CNY'), findsNothing);
      expect(find.text('+8'), findsNothing);
      await back(t);
      await hit(t, 'calendar-range');
      expect(info, findsNothing);
      await back(t);
      expect(info, findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
