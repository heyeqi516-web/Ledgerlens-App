import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show Overview;
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;
import 'posting_test.dart' show tap;

void main() {
  setUp(() => setBookDay(sampleDay));
  testWidgets('report comparison sheet masks amounts on the first frame', (
    t,
  ) async {
    await boot(t, classic: true);
    final dynamic owner = t.state(find.byType(Overview));
    await tap(t, const Key('tab-3'));
    await tap(t, const Key('report-largest-change'));
    final prices = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.textContaining('¥'),
    );
    expect(prices, findsWidgets);
    owner.change(() => owner.hidden = true);
    await t.pump();
    expect(prices, findsNothing);
    owner.change(() => owner.hidden = false);
    await t.pump();
    expect(prices, findsWidgets);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
  });

  testWidgets('quick payment title obeys privacy changes while still open', (
    t,
  ) async {
    await boot(t, classic: true);
    final dynamic owner = t.state(find.byType(Overview));
    final LedgerBook book = owner.book;
    final coffee = book.templates.firstWhere((item) => item.entry.raw == 1590);
    owner.mutate(() {
      coffee.entry = coffee.entry.copy(account: '');
      coffee.askAccount = true;
    });
    await t.pumpAndSettle();
    await tap(t, const Key('drawer-grip'));
    await tap(t, Key('quick-${coffee.entry.id}'));
    final heading = find.text('${coffee.entry.title} · ¥15.90');
    expect(heading, findsOneWidget);
    owner.change(() => owner.hidden = true);
    await t.pump();
    expect(heading, findsNothing);
    owner.change(() => owner.hidden = false);
    await t.pump();
    expect(heading, findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
  });
}
