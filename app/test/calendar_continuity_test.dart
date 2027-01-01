import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart' show sampleDay, setBookDay;
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;
import 'studio_calendar_test.dart' show pinch;
import 'studio_harness.dart';
import 'studio_sample.dart' show atlas, dateCell;

Future<void> calendar(WidgetTester t) async {
  await boot(t, classic: true, night: true, size: const Size(390, 844));
  await go(t, 1);
}

Future<void> selectLevel(WidgetTester t, String label) async {
  await t.tap(
    find.descendant(of: id('calendar-levels'), matching: find.text(label)),
  );
  await t.pump();
}

double opacity(WidgetTester t) =>
    t.widget<SliverFadeTransition>(id('calendar-day-activity')).opacity.value;

// Read a small solid part of the selected cell away from the date glyph.
// This catches a missing handoff frame without depending on fonts or theme.
Future<int> selectedAlpha(WidgetTester t) async {
  final surface = t.renderObject<RenderRepaintBoundary>(
    find
        .descendant(of: id('g-lens'), matching: find.byType(RepaintBoundary))
        .first,
  );
  final point = surface.globalToLocal(dateCell(t, 0)) + const Offset(14, 0);
  return (await t.runAsync(() async {
    final frame = await surface.toImage();
    try {
      final raw = (await frame.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      return raw.getUint8(
        (point.dy.floor() * frame.width + point.dx.floor()) * 4 + 3,
      );
    } finally {
      frame.dispose();
    }
  }))!;
}

void main() {
  setUp(() => setBookDay(sampleDay));

  testWidgets(
    'same-day zoom retains the scroll view, date title and live vouchers',
    (t) async {
      await calendar(t);
      final owner = ownerOf(t);
      final first = owner.book.on(0).first;
      final paper = find.descendant(
        of: id('calendar-day-activity'),
        matching: find.byKey(ObjectKey(first)),
      );
      final view = find.byKey(const PageStorageKey('studio-calendar'));
      final scroll = t.widget(view);
      final heading = t.widget(id('calendar-jump'));
      final ticket = t.state(paper);
      for (final level in ['日', '月', '日', '月']) {
        await selectLevel(t, level);
        expect(t.widget(view), same(scroll));
        expect(t.widget(id('calendar-jump')), same(heading));
        expect(t.state(paper), same(ticket));
        await t.pumpAndSettle();
        expect(owner.calendar.level, level == '日' ? 2 : 1);
        expect(t.state(paper), same(ticket));
      }
      await t.tapAt(dateCell(t, -1));
      await t.pump();
      expect(paper, findsNothing);
      expect(ticket.mounted, isFalse);
    },
  );

  testWidgets(
    'month to day uses no offscreen layer and reuses labels when reversed',
    (t) async {
      await calendar(t);
      final lens = atlas(t);
      await selectLevel(t, '日');
      final canvasView = find
          .descendant(of: id('g-lens'), matching: find.byType(CustomPaint))
          .first;
      const phases = [
        1.08,
        1.18,
        1.23,
        1.34,
        1.48,
        1.52,
        1.78,
        1.88,
        1.94,
        2.0,
      ];
      for (final phase in phases) {
        lens.phase.value = phase;
        await t.pump();
        final canvas = TestRecordingCanvas();
        t
            .widget<CustomPaint>(canvasView)
            .painter!
            .paint(canvas, t.getSize(canvasView));
        final calls = canvas.invocations.map((c) => c.invocation.memberName);
        expect(calls, isNot(contains(#saveLayer)), reason: 'zoom $phase');
        // One date, one amount on each tile, plus a single row of weekdays.
        expect(
          calls.where((c) => c == #drawParagraph).length,
          inInclusiveRange(1, 31 * 2 + 7),
        );
      }
      final int count = lens.labels.cachedLabels;
      expect(count, greaterThan(31));
      for (final phase in phases.reversed) {
        lens.phase.value = phase;
        await t.pump();
      }
      expect(lens.labels.cachedLabels, count);
    },
  );

  testWidgets('the selected tile stays painted right up to month rest', (
    t,
  ) async {
    await calendar(t);
    await selectLevel(t, '日');
    await t.pumpAndSettle();
    await selectLevel(t, '月');
    final lens = atlas(t);
    for (final phase in [1.002, 1.0006, 1.0]) {
      lens.phase.value = phase;
      await t.pump();
      expect(await selectedAlpha(t), greaterThan(235), reason: 'zoom $phase');
    }
  });

  testWidgets(
    'the same day stays opaque when zooming, rapid retaps do not pulse the list',
    (t) async {
      await calendar(t);
      await selectLevel(t, '日');
      expect(opacity(t), 1);
      await t.pumpAndSettle();
      await selectLevel(t, '月');
      expect(opacity(t), 1);
      await t.pumpAndSettle();
      await t.tapAt(dateCell(t, -1));
      await t.pump();
      expect(opacity(t), inExclusiveRange(.5, 1));
      await t.pump(const Duration(milliseconds: 64));
      final before = opacity(t);
      await t.tapAt(dateCell(t, -3));
      await t.pump();
      expect(opacity(t), closeTo(before, .01));
      await t.pumpAndSettle();
      expect(opacity(t), 1);
      expect(ownerOf(t).calendar.day, -3);
    },
  );

  testWidgets('zoom reversal responds on the first high refresh frame', (
    t,
  ) async {
    await calendar(t);
    await selectLevel(t, '日');
    await t.pump(const Duration(milliseconds: 62));
    final lens = atlas(t);
    final double before = lens.phase.value;
    expect(before, inExclusiveRange(1.0, 2.0));
    await selectLevel(t, '月');
    expect(lens.phase.value, closeTo(before, .001));
    await t.pump(const Duration(milliseconds: 8));
    expect(lens.phase.value, lessThan(before));
    await t.pumpAndSettle();
    expect(lens.phase.value, 1);
  });

  testWidgets('catching a pinch in flight retains its painted height', (
    t,
  ) async {
    await calendar(t);
    await pinch(t, dateCell(t, -11), 28, 39, settle: false);
    await t.pump(const Duration(milliseconds: 37));
    final box = t.getRect(id('g-lens'));
    final a = await t.startGesture(box.center - const Offset(32, 0));
    final b = await t.startGesture(box.center + const Offset(32, 0));
    await t.pump();
    final next = t.getRect(id('g-lens'));
    await b.cancel();
    await a.up();
    await t.pumpAndSettle();
    expect(next.height, closeTo(box.height, .5));
    expect(atlas(t).phase.value, 2);
    expect(ownerOf(t).calendar.day, -11);
  });
}
