import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart' show LedgerBook, setBookDay, sampleDay;
import 'package:ledger/main.dart' show Overview, ReceiptRoll;
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;

Finder key(String name) => find.byKey(Key(name));

Future<void> edge(
  WidgetTester t,
  String method, [
  double p = 0,
  int side = 0,
]) async {
  const channel = SystemChannels.backGesture;
  final args = {
    'touchOffset': [side == 0 ? 8.0 : 379.0, 406.0],
    'progress': p,
    'swipeEdge': side,
  };
  await t.binding.defaultBinaryMessenger.handlePlatformMessage(
    channel.name,
    channel.codec.encodeMethodCall(MethodCall(method, args)),
    null,
  );
  await t.pump();
}

void main() {
  setUp(() => setBookDay(sampleDay));

  test('braking a ticket mid-turn cannot fling past its starting face', () {
    final roll = ReceiptRoll(LedgerBook.showcase());
    expect(roll.releaseTicket(0, 2.2, -1200), 0);
    expect(roll.releaseTicket(0, -.8, 1200), 0);
    expect(roll.releaseTicket(0, -.08, -1200), -1);
    expect(roll.releaseTicket(0, .08, 1200), 3);
  });

  testWidgets('landing on the current tab from elsewhere stays there', (
    t,
  ) async {
    await boot(t, classic: true);
    final dynamic owner = t.state(find.byType(Overview));
    await t.tap(key('tab-3'));
    await t.pumpAndSettle();
    final target = t.getCenter(key('tab-3'));
    final pointer = await t.startGesture(t.getCenter(key('tab-0')));
    await pointer.moveBy(const Offset(24, 0));
    await t.pump(const Duration(milliseconds: 32));
    await pointer.moveTo(target);
    await t.pump(const Duration(milliseconds: 172));
    await pointer.up();
    await t.pumpAndSettle();
    expect(owner.tab, 3);
    expect(t.getCenter(key('dock-lens')).dx, closeTo(target.dx, .1));
  });

  testWidgets('both predictive edges can cancel and commit without jumping', (
    t,
  ) async {
    await boot(t, classic: true);
    await t.tap(key('dock-search'));
    await t.pumpAndSettle();
    final input = key('global-query');
    final route = ModalRoute.of(t.element(input))!;
    final nav = Navigator.of(t.element(input));
    final normal = t.getCenter(input);
    for (final side in [0, 1]) {
      await edge(t, 'startBackGesture', 0, side);
      expect(nav.userGestureInProgress, isTrue);
      await edge(t, 'updateBackGestureProgress', .64, side);
      final during = route.animation!.value;
      expect(during, inExclusiveRange(0.4, .99));
      expect(
        (t.getCenter(input).dx - normal.dx) * (side == 0 ? 1 : -1),
        greaterThan(10),
      );
      if (side == 0) {
        await edge(t, 'cancelBackGesture');
        expect(route.animation!.value, closeTo(during, .01));
        await t.pumpAndSettle();
        expect(t.getCenter(input), normal);
      } else {
        await edge(t, 'commitBackGesture');
        expect(route.animation!.value, closeTo(during, .01));
        await t.pump(const Duration(milliseconds: 45));
        expect(route.animation!.value, lessThan(during));
        await t.pumpAndSettle();
        expect(input, findsNothing);
      }
      expect(nav.userGestureInProgress, isFalse);
    }
  });

  testWidgets('a page covered mid swipe is at rest when revealed', (t) async {
    await boot(t, classic: true);
    await t.tap(key('dock-search'));
    await t.pumpAndSettle();
    final query = key('global-query');
    final nav = Navigator.of(t.element(query));
    final route = ModalRoute.of(t.element(query))!;
    for (final end in ['cancelBackGesture', 'commitBackGesture']) {
      await edge(t, 'startBackGesture');
      expect(nav.userGestureInProgress, isTrue);
      await edge(t, 'updateBackGestureProgress', .7);
      final cover = MaterialPageRoute<void>(
        builder: (_) => const SizedBox.expand(),
      );
      nav.push<void>(cover);
      await t.pump();
      await edge(t, end);
      await t.pumpAndSettle();
      expect(cover.isCurrent, isTrue);
      nav.pop();
      await t.pumpAndSettle();
      expect(route.animation!.value, 1);
      expect(nav.userGestureInProgress, isFalse);
      expect(query, findsOneWidget);
    }
  });
}
