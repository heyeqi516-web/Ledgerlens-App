import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart' show sampleDay, setBookDay;
import 'package:ledger/main.dart' show Overview;
import 'package:ledger/ticket_detents.dart';
import 'package:material_ui/material_ui.dart';

import 'overview_test.dart' show boot;

void main() {
  setUp(() => setBookDay(sampleDay));

  for (final hz in [60, 90, 120, 144]) {
    test('$hz Hz, one notch per slot in each direction', () {
      final detents = TicketDetents()..begin(-6, byDay: false);
      var taps = 0;
      for (int frame = 0; frame <= hz * 2; frame++) {
        final t = frame / hz;
        if (detents.moved(-6 + 10 * (1 - (1 - t).abs()), (t * 1e6).round())) {
          taps++;
        }
      }
      expect(taps, 20);
    });
  }

  test('hold a boundary, deliberately reverse and start a new gesture', () {
    final notches = TicketDetents()..begin(-3, byDay: true);
    expect(notches.ruler, isTrue);
    expect(notches.moved(-2.51, 8000), isFalse);
    expect(notches.moved(-2.49, 16000), isTrue);
    expect(notches.moved(-2.52, 32000), isFalse);
    expect(notches.moved(-2.47, 80000), isFalse);
    expect(notches.moved(-2.57, 100000), isTrue);
    notches.stop();
    expect(notches.moved(-3.86, 180000), isFalse);
    notches.begin(0, byDay: false);
    expect(notches.ruler, isFalse);
    expect(notches.moved(.5, 101000), isTrue);
  });

  test('a delayed frame and fast coasting cannot queue a burst', () {
    final notches = TicketDetents()..begin(0, byDay: true);
    expect(notches.moved(4.93, 77000), isTrue);
    expect(notches.moved(5.99, 85000), isFalse);
    expect(notches.moved(5.98, 100000), isFalse);
    expect(notches.moved(8.51, 119000), isTrue);
    expect(notches.moved(8.53, 219000), isFalse);
  });

  const tick = 'HapticFeedbackType.selectionClick';
  Future<List<Object?>> listen(WidgetTester t) async {
    await boot(t, classic: true);
    final calls = <Object?>[];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') calls.add(call.arguments);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    return calls;
  }

  for (final surface in ['deck', 'ruler']) {
    testWidgets(
      '$surface reports a notch before release, and a cancelled spring is silent',
      (t) async {
        final calls = await listen(t);
        final dynamic state = t.state(find.byType(Overview));
        final target = find.byKey(Key(surface));
        final gesture = await t.startGesture(t.getCenter(target));
        await gesture.moveBy(const Offset(22, 0));
        await t.pump(const Duration(milliseconds: 13));
        expect(calls, isEmpty);
        await gesture.moveBy(Offset(surface == 'deck' ? 101 : 28, 0));
        await t.pump(const Duration(milliseconds: 13));
        expect(calls, [tick]);
        expect(state.detents.ruler, surface == 'ruler');
        await gesture.cancel();
        await t.pumpAndSettle();
        expect(calls, [tick]);
        expect(state.detents.active, isFalse);
        state.change(() => state.haptics = false, local: true);
        await t.pump();
        await t.fling(target, const Offset(161, 0), 1600);
        await t.pumpAndSettle();
        expect(calls, [tick]);
      },
    );
  }

  testWidgets('a short flick that crosses no boundary ticks while coasting', (
    t,
  ) async {
    final calls = await listen(t);
    final dynamic state = t.state(find.byType(Overview));
    state.begin(ruler: true);
    state.drag(14.0, 48.0, ruler: true);
    state.finish(1180.0, 48.0, ruler: true);
    expect(calls, isEmpty);
    await t.pump();
    await t.pump(const Duration(milliseconds: 28));
    expect(calls, [tick]);
    state.navigate(1, fromDock: true);
    await t.pumpAndSettle();
    expect(calls, [tick]);
    expect(state.detents.active, isFalse);
  });

  testWidgets(
    'a one-day ruler tap clicks only at the notch, also when reduced',
    (t) async {
      final calls = await listen(t);
      final dynamic state = t.state(find.byType(Overview));
      final ruler = find.byKey(const Key('ruler'));
      final centre = t.getCenter(ruler);
      const step = Offset(48, 0);
      await t.tapAt(centre - step);
      expect(calls, isEmpty);
      await t.pumpAndSettle();
      expect(state.day, -1);
      expect(calls, [tick]);

      state.change(() => state.reduced = true, local: true);
      await t.pumpAndSettle();
      await t.tapAt(centre + step);
      expect(state.position.isAnimating, isFalse);
      expect(state.day, 0);
      await t.pumpAndSettle();
      expect(calls, [tick, tick]);
      expect(state.detents.active, isFalse);
    },
  );

  testWidgets('a tray flip uses the short press feedback on both sides', (
    t,
  ) async {
    final calls = await listen(t);
    final card = find.byKey(const Key('budget-angle'));
    for (var i = 0; i < 2; i++) {
      await t.tap(card);
      await t.pumpAndSettle();
    }
    expect(calls, List.filled(2, 'HapticFeedbackType.lightImpact'));
  });
}
