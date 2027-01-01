// Widget-layer checks only. This does not measure Android GPU frame times.
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart' show sampleDay, setBookDay;
import 'package:ledger/main.dart' show device;
import 'package:material_ui/material_ui.dart'
    show RepaintBoundary, BackdropFilter;

import '../test/studio_harness.dart';
import '../test/studio_sample.dart' show dateCell;
import '../test/overview_test.dart' show boot;

void main() {
  for (final mode in ['off', 'standard', 'saver', 'reduced']) {
    testWidgets('Calendar and dock share effects policy · $mode', (t) async {
      setBookDay(sampleDay);
      var queries = 0;
      final channel =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      channel.setMockMethodCallHandler(device, (call) async {
        if (call.method != 'powerSave') return null;
        queries++;
        return mode == 'saver';
      });
      addTearDown(() => channel.setMockMethodCallHandler(device, null));
      await boot(t, classic: true);
      final host = ownerOf(t);
      host.change(() {
        host.prefs['dock'] = 1;
        host.prefs['pool'] = mode != 'off';
        host.reduced = mode == 'reduced';
      });
      await t.pumpAndSettle();
      await go(t, 1);
      final disabled = mode == 'saver' || mode == 'reduced';
      final filter = find.ancestor(
        of: id('dock'),
        matching: find.byType(BackdropFilter),
      );
      expect(t.widget<BackdropFilter>(filter).enabled, !disabled);
      expect(queries, 1);
      if (mode == 'off') {
        expect(id('calendar-water'), findsNothing);
        return;
      }
      final dynamic pool = t.state(id('calendar-pool'));
      final boundary = find.byType(RepaintBoundary);
      final dates = t.renderObject<RenderRepaintBoundary>(
        find.descendant(of: id('g-lens'), matching: boundary).first,
      );
      final water = t.renderObject<RenderRepaintBoundary>(
        find.ancestor(of: id('calendar-water'), matching: boundary).first,
      );
      final before = dates.debugAsymmetricPaintCount;
      final calendar = t.widget(id('calendar-atlas'));
      final waves = water.debugAsymmetricPaintCount;
      final gesture = await t.startGesture(dateCell(t, -11));
      await t.pump();
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 8));
      }
      await gesture.cancel();
      // Refraction can shift the cached date tiles on screen, but must
      // not relayout or rebuild the month for every ripple.
      expect(t.widget(id('calendar-atlas')), same(calendar));
      if (disabled) expect(dates.debugAsymmetricPaintCount, before);
      final paints = water.debugAsymmetricPaintCount - waves;
      expect(paints, disabled ? equals(0) : greaterThan(0));
      expect(await t.pumpAndSettle(), lessThan(40));
      expect(pool.clock.isActive, isFalse);
      expect(t.binding.hasScheduledFrame, isFalse);
      if (mode == 'standard') {
        host.powerSave.value = true;
        await t.pumpAndSettle();
        expect(pool.surface.light, isNull);
        expect(t.widget<BackdropFilter>(filter).enabled, isFalse);
      }
      expect(queries, 1);
    });
  }
}
