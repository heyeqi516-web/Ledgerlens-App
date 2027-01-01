import 'dart:ui' as ui;

import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show Amount, Overview;
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;
import 'pass_test.dart' show png;
import 'studio_harness.dart' show bootStudio;
import 'posting_test.dart' show tap;

final _wallet = find.byKey(const PageStorageKey('classic-wallet'));
Finder _bank(int i) => find.byKey(Key('bank-$i'));
Finder _inside(Finder root, Finder item) =>
    find.descendant(of: root, matching: item);
Finder _peel(Account a) => find.byKey(Key('peel-${a.id}'));
Finder _preview(int i) =>
    _inside(_bank(i), find.byKey(const Key('film-preview')));
dynamic _owner(WidgetTester t) => t.state(find.byType(Overview));

Future<void> _open(WidgetTester t, {bool compact = false}) async {
  await boot(t, classic: true, night: compact);
  _owner(t).prefs['film'] = true;
  final ratio = compact ? 1.0 : 3.25;
  t.view.devicePixelRatio = ratio;
  t.view.physicalSize = compact ? const Size(320, 650) : const Size(1280, 2772);
  t.view.padding = FakeViewPadding(top: 34 * ratio, bottom: 19 * ratio);
  await t.pumpAndSettle();
  await tap(t, 3);
  await tap(t, 4);
}

Future<void> _show(WidgetTester t, int i) async {
  await t.tapAt(t.getTopLeft(_bank(i)) + const Offset(52, 24));
  await t.pumpAndSettle();
}

// Rasterize only the sheet, against a transparent backdrop. The test can
// measure its angle and overhang without retaining an image of a pass.
Future<({int high, int low, int over, int under})> _fold(
  WidgetTester t,
  int i,
) async {
  final film = _inside(_bank(i), find.byKey(const Key('protective-sheet')));
  final size = t.getSize(film);
  final painter = t.widget<CustomPaint>(film).painter!;
  final w = size.width.round(), h = size.height.round();
  final result = await t.runAsync(() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..translate(0, h.toDouble());
    painter.paint(canvas, size);
    final picture = recorder.endRecording();
    final frame = await picture.toImage(w, h * 3);
    picture.dispose();
    final pixels = (await frame.toByteData())!;
    frame.dispose();
    int edge(int y) {
      for (var x = w - 1; x >= 0; x--) {
        if (pixels.getUint8((w * y + x) * 4 + 3) > 96) return x;
      }
      return -1;
    }

    int count(int top) {
      int occupied = 0;
      for (int y = top; y < top + h; y++) {
        if (edge(y) >= 0) occupied++;
      }
      return occupied;
    }

    return (
      high: edge(h + h ~/ 4),
      low: edge(h + h * 3 ~/ 4),
      over: count(0),
      under: count(h * 2),
    );
  });
  return result!;
}

// Only rasterize the isolated ink pass at one pixel per logical point. No
// card images leave memory, and we can retry an old painter after dismissal.
Future<({int pixels, int left, int top, int bottom})> _ink(
  WidgetTester t,
  CustomPainter painter,
  Size size,
) async {
  final w = size.width.ceil(), h = size.height.ceil();
  final result = await t.runAsync(() async {
    final recorder = ui.PictureRecorder();
    painter.paint(Canvas(recorder), size);
    final picture = recorder.endRecording();
    final image = await picture.toImage(w, h);
    picture.dispose();
    final bytes = (await image.toByteData())!;
    image.dispose();
    int pixels = 0, left = w, top = w, bottom = w;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (bytes.getUint8(4 * (y * w + x) + 3) < 16) continue;
        pixels++;
        if (x < left) left = x;
        if (y < h ~/ 2 && x < top) top = x;
        if (y > h ~/ 2 && x < bottom) bottom = x;
      }
    }
    return (pixels: pixels, left: left, top: top, bottom: bottom);
  });
  return result!;
}

void main() {
  for (final studio in [false, true]) {
    testWidgets(
      'pass follows the hand and a deliberate slow swipe changes cards (G=$studio)',
      (t) async {
        if (studio) {
          await bootStudio(t);
          await tap(t, 4);
        } else {
          await _open(t);
        }
        final o = _owner(t);
        final cards = (o.book as LedgerBook).usable;
        await _show(t, 2);
        final header = _inside(_bank(2), find.byKey(const Key('pass-header')));
        final before = t.getCenter(header);
        final drag = await t.startGesture(before);
        await drag.moveBy(const Offset(-74, 0));
        await t.pump();
        final first = t.getCenter(header);
        expect(first.dx, lessThan(before.dx - 20));
        expect(first.dx, greaterThan(before.dx - 74));
        expect(o.account, cards[2].id);
        await drag.moveBy(const Offset(-50, 2));
        await t.pump();
        expect(t.getCenter(header).dx, lessThan(first.dx));
        expect(_preview(2), findsNothing);
        expect(o.account, cards[2].id);
        await drag.cancel();
        await t.pumpAndSettle();
        expect(t.getCenter(header), before);
        expect(o.account, cards[2].id);
        expect(o.unveiled, isNot(contains(cards[2].id)));
        await t.timedDragFrom(
          before,
          const Offset(-113, 0),
          const Duration(milliseconds: 700),
        );
        await t.pumpAndSettle();
        expect(o.account, cards[3].id);
        expect(t.takeException(), isNull);
      },
    );
  }
  setUp(() => setBookDay(sampleDay));

  testWidgets(
    'the face, bottom and previous film hit box all collapse the card',
    (t) async {
      await _open(t);
      final dynamic owner = _owner(t);
      final cards = (owner.book as LedgerBook).usable;
      for (final p in const [
        Offset(.5, .45),
        Offset(.7, .54),
        Offset(.8, .87),
        Offset(.18, .62),
      ]) {
        await _show(t, 2);
        final rect = t.getRect(_bank(2));
        expect(owner.account, cards[2].id);
        await t.tapAt(
          rect.topLeft + Offset(rect.width * p.dx, rect.height * p.dy),
        );
        await t.pumpAndSettle();
        expect(owner.account, isNull, reason: 'tap at $p');
        expect(owner.unveiled, isEmpty);
      }
      await _show(t, 2);
      await t.timedDrag(
        _peel(cards[2]),
        const Offset(-245, 8),
        const Duration(milliseconds: 415),
      );
      await t.pumpAndSettle();
      expect(owner.unveiled, contains(cards[2].id));
      await t.tap(_inside(_bank(2), find.byType(Amount)));
      await t.pumpAndSettle();
      expect(owner.account, isNull);
    },
  );

  testWidgets(
    'a slow swipe can be pulled back without selecting or lifting a film',
    (t) async {
      await _open(t);
      await _show(t, 2);
      final dynamic o = _owner(t);
      final cards = (o.book as LedgerBook).usable;
      final rect = t.getRect(_bank(2));
      final start = rect.center + Offset(rect.width * .18, 0);
      final g = await t.startGesture(start);
      await g.moveBy(const Offset(-124, 4));
      await t.pump(const Duration(milliseconds: 240));
      expect(_preview(2), findsNothing);
      await g.moveTo(start + const Offset(-6, 2));
      await g.up();
      await t.pumpAndSettle();
      expect(o.account, cards[2].id);
      expect(o.unveiled, isEmpty);
      await t.timedDragFrom(
        start,
        const Offset(92, -1),
        const Duration(milliseconds: 770),
      );
      await t.pumpAndSettle();
      expect(o.account, cards[1].id);
      expect(o.unveiled, isEmpty);
    },
  );

  testWidgets(
    'the narrow film tab peels vertically either way and can reverse before release',
    (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _open(t);
      await _show(t, 2);
      final dynamic o = _owner(t);
      final card = (o.book as LedgerBook).usable[2];
      for (final direction in [-1.0, 1.0]) {
        final tab = _peel(card);
        expect(t.getSize(tab).width, lessThanOrEqualTo(56));
        final start = t.getCenter(tab);
        final g = await t.startGesture(start);
        await g.moveBy(Offset(-3, direction * 109));
        await t.pump();
        expect(_preview(2), findsOneWidget);
        await g.moveTo(start + Offset(-2, direction * 8));
        await g.up();
        await t.pumpAndSettle();
        expect(o.unveiled, isEmpty);
        await t.timedDrag(
          tab,
          Offset(-4, direction * 129),
          const Duration(milliseconds: 500),
        );
        await t.pumpAndSettle();
        expect(o.account, card.id);
        expect(o.unveiled, contains(card.id));
        await tap(t, '贴回膜');
      }
    },
  );

  testWidgets(
    'the right face peels vertically, turns sideways, and keeps the centre scrollable',
    (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _open(t, compact: true);
      await _show(t, 2);
      final dynamic o = _owner(t);
      final card = (o.book as LedgerBook).usable[2];
      Offset start() {
        final rect = t.getRect(_bank(2));
        return rect.center + Offset(rect.width * .18, 0);
      }

      expect(find.textContaining('揭膜'), findsNothing);
      expect(start().dx, lessThan(t.getRect(_peel(card)).left));
      for (final dy in [-111.0, 111.0]) {
        await t.timedDragFrom(
          start(),
          Offset(-4, dy),
          const Duration(milliseconds: 440),
        );
        await t.pumpAndSettle();
        expect(o.account, card.id);
        expect(o.unveiled, contains(card.id));
        await tap(t, '贴回膜');
      }

      final horizontal = await t.startGesture(start());
      await horizontal.moveBy(const Offset(-96, 5));
      await t.pump(const Duration(milliseconds: 160));
      expect(_preview(2), findsNothing);
      await horizontal.up();
      await t.pumpAndSettle();
      expect(o.unveiled, isEmpty);
      expect(o.account, (o.book as LedgerBook).usable[3].id);
      final before = t.getCenter(_bank(3));
      await t.timedDragFrom(
        before,
        const Offset(1, -121),
        const Duration(milliseconds: 540),
      );
      await t.pumpAndSettle();
      expect(t.getCenter(_bank(3)).dy, lessThan(before.dy - 50));
      expect(o.unveiled, isEmpty);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'the small summary card uses the same vertical pull without a printed hint',
    (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await boot(t, classic: true, referenceSurface: true);
      _owner(t).change(() => _owner(t).prefs['film'] = true);
      await t.pumpAndSettle();
      await tap(t, const Key('drawer-grip'));
      final dynamic o = _owner(t);
      final a = (o.book as LedgerBook).fundingGaps().keys.first;
      final tab = _peel(a);
      await Scrollable.ensureVisible(t.element(tab), alignment: .5);
      await t.pumpAndSettle();
      expect(find.textContaining('撕膜查看'), findsNothing);
      expect(tab.hitTestable(), findsOneWidget);
      await t.timedDrag(
        tab,
        const Offset(-2, 75),
        const Duration(milliseconds: 440),
      );
      await t.pumpAndSettle();
      expect(o.unveiled, contains(a.id));
      expect(o.tab, 0);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'credit without a due day reports the next movement, never a funding verdict',
    (t) async {
      await boot(t, classic: true);
      final dynamic o = _owner(t);
      final b = o.book as LedgerBook;
      final card = b.usable[1], bank = b.usable.first;
      expect(card.type, AccountType.credit);
      card.dueDay = 0;
      b.touch();
      await tap(t, 4);
      await _show(t, 1);
      for (final (day, flow, from, to, expected) in [
        (4, Flow.expense, card.id, '', '下笔待扣'),
        (3, Flow.income, card.id, '', '下笔待收'),
        (2, Flow.transfer, bank.id, card.id, '下笔转入'),
        (1, Flow.transfer, card.id, bank.id, '下笔转出'),
      ]) {
        o.mutate(() {
          b.add(
            Entry(
              day,
              '00:01',
              '下期',
              1000,
              Kind.food,
              account: from,
              to: to,
              flow: Flow.planned,
              plannedFlow: flow,
            ),
          );
        });
        await t.pumpAndSettle();
        expect(_inside(_bank(1), find.text('账单够扣到下月底')), findsNothing);
        expect(_inside(_bank(1), find.text(expected)), findsOneWidget);
        expect(t.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'a lifted pass is full size when it travels and seats before the next pass covers it',
    (t) async {
      await _open(t);
      final dynamic o = _owner(t);
      final book = o.book as LedgerBook;
      final order = book.usable;
      final balances = book.computeChanges();
      final r = t.getRect(_bank(0));
      final size = t.getSize(_bank(0));
      final hand = await t.startGesture(r.topLeft + const Offset(64, 26));
      await t.pump(const Duration(milliseconds: 540));
      await t.pump(const Duration(milliseconds: 210));
      final held = find.byKey(const Key('wallet-lifted-pass'));
      Rect visible() {
        final clip = t.widget<ClipRect>(
          _inside(held, find.byType(ClipRect)).first,
        );
        expect(t.getSize(held), size);
        return clip.clipper!.getClip(size);
      }

      expect(visible().height, size.height);
      await hand.moveBy(Offset(0, r.width * .27));
      await t.pump(const Duration(milliseconds: 90));
      expect(visible().height, size.height);
      await hand.moveBy(Offset(0, r.width * .18));
      await t.pump(const Duration(milliseconds: 160));
      expect(visible().height, size.height);
      final last = t.getTopLeft(held);
      await hand.up();
      await t.pump();
      expect((t.getTopLeft(held) - last).distance, lessThan(.01));
      await t.pump(const Duration(milliseconds: 125));
      expect(visible().height, size.height);
      expect(book.usable, order);
      await t.pump(const Duration(milliseconds: 110));
      expect(visible().height, inExclusiveRange(r.width * .215, r.height));
      await t.pumpAndSettle();
      expect(held, findsNothing);
      expect(book.usable[2].id, order.first.id);
      expect(book.computeChanges(), balances);
    },
  );

  testWidgets(
    'folded passes paint only the visible packet and one tap advances exactly one card',
    (t) async {
      await _open(t);
      final dynamic o = _owner(t);
      final cards = (o.book as LedgerBook).usable;
      await _show(t, 2);
      for (final i in [3, 4, 5, 6, 0]) {
        expect(_inside(_bank(i), find.text(cards[i].name)), findsOneWidget);
        final covered = (i + 4) % cards.length;
        expect(
          _inside(_bank(covered), find.text(cards[covered].name)),
          findsNothing,
        );
        expect(
          find.descendant(
            of: _bank(covered),
            matching: find.text(cards[covered].name, skipOffstage: false),
            skipOffstage: false,
          ),
          findsOneWidget,
        );
        if (i == 4) {
          // Topmost exposed sliver, not the next card's own rectangle.
          final packetBack = _bank((i + 3) % cards.length);
          final at = t.getRect(packetBack).topCenter + const Offset(0, 6);
          expect(t.getRect(_bank(i)).contains(at), isFalse);
          await t.tapAt(at);
        } else {
          await t.tap(_bank(i));
        }
        await t.pumpAndSettle();
        expect(o.account, cards[i].id);
        expect(o.unveiled, isEmpty);
      }
    },
  );

  for (final compact in [false, true]) {
    testWidgets(
      'wallet builds the visible stack before the journal and retains its scroll position, compact=$compact',
      (t) async {
        await _open(t, compact: compact);
        final LedgerBook b = _owner(t).book;
        final loans = _inside(
          _wallet,
          find.byWidgetPredicate((widget) {
            final key = widget.key;
            return key is ValueKey<String> && key.value.startsWith('loan-row-');
          }),
        );
        for (final (i, card) in b.usable.indexed) {
          expect(_inside(_bank(i), find.text(card.name)), findsOneWidget);
          final shape = _inside(_bank(i), find.byType(ClipRRect)).first;
          expect(t.widget<ClipRRect>(shape).clipBehavior, Clip.none);
        }
        expect(loans, findsNothing);
        expect(_inside(_wallet, find.text('周期账单')), findsNothing);
        expect(
          _inside(
            _wallet,
            find.byKey(const Key('wallet-manage')),
          ).hitTestable(),
          findsOneWidget,
        );
        final scroll = t.state<ScrollableState>(
          _inside(_wallet, find.byType(Scrollable)).first,
        );
        scroll.position.jumpTo(510);
        await t.pumpAndSettle();
        expect(loans, findsWidgets);
        final first = loans.first.evaluate().single;
        await tap(t, 3);
        await tap(t, 4);
        expect(first.mounted, isTrue);
        expect(scroll.position.pixels, closeTo(510, .1));
        await tap(t, 4);
        expect(scroll.position.pixels, 0);
        expect(first.mounted, isFalse);
        expect(loans, findsNothing);

        final wallet = t.element(_wallet);
        await tap(t, 3);
        t.binding.handleMemoryPressure();
        await t.pumpAndSettle();
        expect(wallet.mounted, isFalse);
        await tap(t, 4);
        expect(_bank(0), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'the lifted card reuses its image across motion and drops it after an in-place edit or a new book',
    (t) async {
      await _open(t);
      final dynamic owner = _owner(t);
      final LedgerBook book = owner.book;
      final card = book.usable.first;
      final other = book.usable[1];
      final images = _inside(_bank(0), find.byType(Image));
      final coveredImages = _inside(_bank(1), find.byType(Image));
      owner.change(() {
        card.emblem = png;
        other.emblem = png;
        book.touch();
      });
      await t.pumpAndSettle();
      final before = t.widget<Image>(images);
      expect(_inside(_bank(0), find.byType(ClipOval)), findsOneWidget);
      expect(_inside(_bank(0), find.byType(ClipPath)), findsOneWidget);
      final covered = t.widget<Image>(coveredImages);
      await t.tapAt(t.getTopLeft(_bank(0)) + const Offset(63, 23));
      await t.pump();
      final header = _inside(_bank(0), find.text(card.name));
      final caption = t.widget<Text>(header);
      for (int i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 36));
        expect(t.widget<Image>(images).image, same(before.image));
        expect(t.widget<Image>(coveredImages).image, same(covered.image));
        expect(t.widget<Text>(header), same(caption));
      }
      await t.pumpAndSettle();
      expect(owner.account, card.id);
      final oldImage = t.element(images);
      owner.change(() {
        card.emblem = '';
        card.style = (card.style + 1) % 10;
        card.name = '换了卡面';
        book.touch();
      });
      await t.pumpAndSettle();
      expect(images, findsNothing);
      expect(oldImage.mounted, isFalse);
      expect(_inside(_bank(0), find.text('换了卡面')), findsOneWidget);

      final oldFace = t.element(_bank(0));
      t.widget<Overview>(find.byType(Overview)).restart();
      await t.pumpAndSettle();
      await tap(t, 4);
      final LedgerBook replacement = _owner(t).book;
      expect(replacement, isNot(same(book)));
      expect(replacement.usable.first.id, card.id);
      expect(oldFace.mounted, isFalse);
      expect(find.text('换了卡面'), findsNothing);
      expect(
        _inside(_bank(0), find.text(replacement.usable.first.name)),
        findsOneWidget,
      );
      expect(images, findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('an uncoated pass keeps its type across lift and fade', (
    t,
  ) async {
    await boot(t, classic: true);
    final dynamic owner = _owner(t);
    owner.prefs['film'] = false;
    await tap(t, 4);
    final first = (owner.book as LedgerBook).usable.first;
    final title = _inside(_bank(0), find.text(first.name));
    final label = t.widget<Text>(title);
    final nextAmount = _inside(_bank(1), find.byType(Amount));
    final printed = t.element(nextAmount);
    await t.tapAt(t.getTopLeft(_bank(0)) + const Offset(52, 24));
    await t.pump();
    expect(owner.account, first.id);
    var seen = 0;
    for (var i = 0; i < 26; i++) {
      expect(t.widget<Text>(title), same(label));
      if (nextAmount.evaluate().isEmpty) break;
      expect(t.element(nextAmount), same(printed));
      seen++;
      await t.pump(const Duration(milliseconds: 8));
    }
    expect(seen, greaterThan(5));
    await t.pumpAndSettle();
    expect(nextAmount, findsNothing);
    await _show(t, 0);
    expect(owner.account, isNull);
    expect(t.widget<Text>(title), same(label));
    expect(nextAmount, findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('a lifted pass swipes both ways with or without a film', (
    t,
  ) async {
    await _open(t);
    final dynamic owner = _owner(t);
    final cards = (owner.book as LedgerBook).usable;
    Offset title(int i) => t.getTopLeft(_bank(i)) + const Offset(107, 28);
    await t.tapAt(title(2));
    await t.pump();
    await t.pump(const Duration(milliseconds: 242));
    expect(owner.account, cards[2].id);
    final rects = [for (int i = 0; i < cards.length; i++) t.getRect(_bank(i))];
    await t.tapAt(title(2));
    await t.pump();
    expect(owner.account, isNull);
    for (final (i, rect) in rects.indexed) {
      final next = t.getRect(_bank(i));
      expect((rect.topLeft - next.topLeft).distance, lessThan(.01));
      expect(next.width, closeTo(rect.width, .01));
      expect(next.height, closeTo(rect.height, .01));
    }
    await t.pumpAndSettle();
    await _show(t, 2);
    await t.flingFrom(title(2), const Offset(-89, 0), 1180);
    await t.pumpAndSettle();
    expect(owner.account, cards[3].id);
    await t.flingFrom(title(3), const Offset(114, 0), 1150);
    await t.pumpAndSettle();
    expect(owner.account, cards[2].id);
    expect(owner.unveiled, isEmpty);
    await t.flingFrom(title(2), const Offset(-89, 0), 1180);
    await t.pumpAndSettle();
    expect(owner.account, cards[3].id);
    await t.timedDrag(
      _peel(cards[3]),
      const Offset(-235, 0),
      const Duration(milliseconds: 410),
    );
    await t.pumpAndSettle();
    expect(owner.unveiled, contains(cards[3].id));
    await t.flingFrom(title(3), const Offset(114, 0), 1150);
    await t.pumpAndSettle();
    expect(owner.account, cards[2].id);
    expect(_peel(cards[2]), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'the crease follows both axes, reverses in place, returns at half width and releases only beyond it',
    (t) async {
      await _open(t);
      final dynamic owner = _owner(t);
      final card = (owner.book as LedgerBook).usable[5];
      await _show(t, 5);
      final face = t.getRect(_bank(5));
      final ratio = face.width / 328;
      final start = face.topLeft + const Offset(313, 96) * ratio;
      final amount = _inside(_bank(5), find.byType(Amount));
      final drag = await t.startGesture(start);
      await drag.moveTo(start + const Offset(-64, -32) * ratio);
      await t.pump();
      await drag.moveTo(start + const Offset(-166, -83) * ratio);
      await t.pump(const Duration(milliseconds: 420));
      final up = await _fold(t, 5);
      expect(up.high - up.low, closeTo(52 * ratio, 5));
      expect(up.over, greaterThan(25));
      expect(up.under, lessThan(3));
      expect(amount, findsNothing);
      await drag.moveTo(start + const Offset(-166, 83) * ratio);
      await t.pump(const Duration(milliseconds: 300));
      final down = await _fold(t, 5);
      expect(down.low - down.high, closeTo(52 * ratio, 5));
      expect(down.under, greaterThan(25));
      expect(down.over, lessThan(3));
      expect(amount, findsNothing);
      await drag.up();
      await t.pumpAndSettle();
      expect(owner.unveiled, isEmpty);
      expect(amount, findsNothing);
      final reverse = await t.startGesture(start);
      for (final offset in const [
        Offset(-125, -87),
        Offset(-39, 72),
        Offset(-280, 19),
      ]) {
        await reverse.moveTo(start + offset * ratio);
        await t.pump(const Duration(milliseconds: 400));
        expect(amount, findsNothing);
      }
      final pinch = await _fold(t, 5);
      await reverse.up();
      await t.pump();
      await t.pump(const Duration(milliseconds: 232));
      final loose = await _fold(t, 5);
      expect(loose.high, greaterThan(pinch.high + 12 * ratio));
      expect(loose.over + loose.under, greaterThan(10));
      expect(owner.unveiled, contains(card.id));
      await t.pumpAndSettle();
      final gone = await _fold(t, 5);
      expect(gone.high, -1);
      expect(gone.low, -1);
      expect(owner.unveiled, contains(card.id));
      expect(amount, findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'only a live drag paints the exposed side of the balance, never a spoken or cached amount',
    (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await boot(t, classic: true, size: const Size(360, 745));
      _owner(t).prefs['film'] = true;
      await tap(t, 4);
      await _show(t, 2);
      final dynamic owner = _owner(t);
      final book = owner.book as LedgerBook;
      final a = book.usable[2];
      final amount = rawUnits(
        book.balance(a.id).abs(),
        places(a.unit),
        group: true,
      );
      final face = t.getRect(_bank(2));
      expect(face.width, 328);
      final start = face.topLeft + const Offset(313, 96);
      final preview = _preview(2);
      void private() {
        expect(owner.unveiled, isEmpty);
        expect(_inside(_bank(2), find.byType(Amount)), findsNothing);
        expect(
          _inside(_bank(2), find.textContaining(amount, findRichText: true)),
          findsNothing,
        );
        expect(
          _inside(
            _bank(2),
            find.bySemanticsLabel(RegExp(RegExp.escape(amount))),
          ),
          findsNothing,
        );
      }

      private();
      expect(preview, findsNothing);
      final drag = await t.startGesture(start);
      await drag.moveBy(const Offset(-60, 0));
      await t.pump();
      expect(preview, findsOneWidget);
      final size = t.getSize(preview);
      final painter = t.widget<CustomPaint>(preview).painter!;
      expect((await _ink(t, painter, size)).pixels, 0);
      Future<({int pixels, int left, int top, int bottom})> pull(
        double dx,
        double dy,
      ) async {
        await drag.moveTo(start + Offset(-dx, dy));
        await t.pump(const Duration(milliseconds: 220));
        private();
        return _ink(t, t.widget<CustomPaint>(preview).painter!, size);
      }

      final partial = await pull(218, 0);
      expect(partial.pixels, greaterThan(0));
      // 218 dp leftward travel, 4.8% slack and a 19 dp inset.
      expect(partial.left, greaterThanOrEqualTo(106));
      final up = await pull(218, -104);
      final down = await pull(218, 104);
      expect(up.bottom, lessThan(up.top));
      expect(down.bottom, greaterThan(down.top));
      expect(up.pixels, greaterThan(partial.pixels));
      expect(down.pixels, lessThan(partial.pixels));
      final full = await pull(309, 0);
      expect(full.pixels, greaterThan(partial.pixels * 1.6));
      expect(full.left, lessThan(20));
      expect((await pull(59, 0)).pixels, 0);
      await drag.up();
      await t.pump();
      expect(preview, findsNothing);
      private();
      await t.pumpAndSettle();
      expect((await _ink(t, painter, size)).pixels, 0);
      private();
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'blocking the screen, hiding, extra contact and leaving the tab invalidate ink before release',
    (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _open(t, compact: true);
      await _show(t, 2);
      final dynamic owner = _owner(t);
      final a = (owner.book as LedgerBook).usable[2];
      final preview = _preview(2);
      for (final action in ['cancel', 'background', 'hide', 'second', 'tab']) {
        final origin = t.getTopLeft(_bank(2)) + const Offset(272, 85);
        final drag = await t.startGesture(origin);
        await drag.moveBy(const Offset(-239, 0));
        await t.pump();
        final size = t.getSize(preview);
        final painter = t.widget<CustomPaint>(preview).painter!;
        expect(
          (await _ink(t, painter, size)).pixels,
          greaterThan(0),
          reason: action,
        );
        switch (action) {
          case 'cancel':
            await drag.cancel();
          case 'background':
            t.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.inactive,
            );
          case 'hide':
            owner.change(() => owner.hidden = true, local: true);
          case 'second':
            final other = await t.startGesture(const Offset(10, 80));
            await other.cancel();
          case 'tab':
            owner.navigate(3);
        }
        try {
          expect((await _ink(t, painter, size)).pixels, 0, reason: action);
          await t.pump();
          expect(preview, findsNothing, reason: action);
        } finally {
          if (action == 'background') {
            t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
          }
        }
        if (action == 'hide') {
          owner.change(() => owner.hidden = false, local: true);
        }
        if (action == 'tab') owner.navigate(4);
        await t.pumpAndSettle();
        if (action != 'cancel') await drag.up();
        await t.pumpAndSettle();
        expect(_peel(a), findsOneWidget, reason: action);
        expect(owner.unveiled, isEmpty, reason: action);
        expect(_inside(_bank(2), find.byType(Amount)), findsNothing);
        expect((await _ink(t, painter, size)).pixels, 0, reason: action);
      }
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'tapping or holding the pull tab never bypasses a covered balance in account actions',
    (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _open(t);
      await _show(t, 2);
      final dynamic owner = _owner(t);
      final book = owner.book as LedgerBook;
      final card = book.usable[2];
      final value = cash(book.balance(card.id), card.unit);
      await t.tap(_peel(card));
      await t.pumpAndSettle();
      expect(_preview(2), findsNothing);
      expect(owner.unveiled, isEmpty);
      expect(owner.account, isNull);
      await _show(t, 2);
      await t.longPress(_peel(card));
      await t.pumpAndSettle();
      expect(owner.unveiled, isEmpty);
      expect(find.text('校正余额'), findsNothing);
      expect(owner.account, isNull);
      await _show(t, 2);
      final manage = _inside(_wallet, find.byKey(const Key('wallet-manage')));
      expect(manage.hitTestable(), findsOneWidget);
      await t.tap(manage);
      await t.pumpAndSettle();
      expect(find.text('校正余额'), findsOneWidget);
      expect(_preview(2), findsNothing);
      expect(find.textContaining(value, findRichText: true), findsNothing);
      expect(find.bySemanticsLabel(RegExp(RegExp.escape(value))), findsNothing);
      expect(owner.unveiled, isEmpty);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'a 328 dp pass returns at 190 dp, opens at 200 dp, or releases with a short fast throw',
    (t) async {
      await boot(t, classic: true, size: const Size(360, 745));
      _owner(t).prefs['film'] = true;
      await tap(t, 4);
      await _show(t, 5);
      final dynamic owner = _owner(t);
      final card = (owner.book as LedgerBook).usable[5];
      expect(t.getSize(_bank(5)).width, 328);
      for (final (distance, duration, opens) in const [
        (166.0, 625, false),
        (180.0, 625, false),
        (190.0, 625, false),
        (200.0, 625, true),
        (212.0, 625, true),
        (130.0, 115, true),
      ]) {
        await t.timedDragFrom(
          t.getTopLeft(_bank(5)) + const Offset(313, 96),
          Offset(-distance, 0),
          Duration(milliseconds: duration),
          frequency: 120,
        );
        await t.pumpAndSettle();
        expect(
          owner.unveiled.contains(card.id),
          opens,
          reason: '$distance dp in $duration ms',
        );
        expect(_peel(card), opens ? findsNothing : findsOneWidget);
        if (opens) await tap(t, '贴回膜');
      }
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'vertical strokes still scroll and backgrounding interrupts a small-screen peel before release',
    (t) async {
      await _open(t, compact: true);
      await _show(t, 2);
      final dynamic owner = _owner(t);
      final card = (owner.book as LedgerBook).usable[2];
      final before = t.getTopLeft(_bank(2));
      await t.timedDrag(
        _bank(2),
        const Offset(0, -90),
        const Duration(milliseconds: 650),
      );
      await t.pumpAndSettle();
      expect(t.getTopLeft(_bank(2)).dy, lessThan(before.dy - 45));
      expect(owner.unveiled, isEmpty);
      final drag = await t.startGesture(t.getCenter(_peel(card)));
      await drag.moveBy(const Offset(-178, 56));
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      try {
        await t.pump();
      } finally {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      }
      await drag.up();
      await t.pumpAndSettle();
      expect(owner.unveiled, isEmpty);
      expect(_inside(_bank(2), find.byType(Amount)), findsNothing);
      expect(_peel(card), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'card presses, six travel stops, one opening click, quiet return and silent mode',
    (t) async {
      await _open(t);
      final dynamic owner = _owner(t);
      final card = (owner.book as LedgerBook).usable[2];
      final messenger = t.binding.defaultBinaryMessenger;
      final clicks = <Object?>[];
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') clicks.add(call.arguments);
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      const press = 'HapticFeedbackType.lightImpact';
      const tick = 'HapticFeedbackType.selectionClick';
      const done = 'HapticFeedbackType.mediumImpact';
      await _show(t, 2);
      expect(clicks, [press]);
      clicks.clear();
      final cancel = await t.startGesture(t.getCenter(_peel(card)));
      await cancel.moveBy(const Offset(-42, 0));
      await t.pump();
      await cancel.cancel();
      await t.pumpAndSettle();
      expect(clicks, isEmpty);
      expect(owner.unveiled, isEmpty);
      final origin = t.getCenter(_peel(card));
      final width = t.getSize(_bank(2)).width;
      final abort = await t.startGesture(origin);
      await abort.moveTo(origin - Offset(.2 * width, 0));
      await t.pump();
      await abort.moveTo(origin - Offset(.32 * width, 0));
      await t.pump();
      await abort.cancel();
      await t.pumpAndSettle();
      expect(clicks, [tick, tick]);
      expect(owner.unveiled, isEmpty);
      clicks.clear();
      final pull = await t.startGesture(origin);
      for (final stop in [.1, .2, .32, .44, .24, .42, .56, .68, .80, .85]) {
        await pull.moveTo(origin - Offset(stop * width, 0));
        await t.pump(const Duration(milliseconds: 50));
      }
      final steps = List.filled(6, tick);
      expect(owner.unveiled, isEmpty);
      expect(clicks, steps);
      await pull.up();
      await t.pumpAndSettle();
      expect(clicks, [...steps, done]);
      expect(owner.unveiled, contains(card.id));
      await tap(t, '贴回膜');
      clicks.clear();
      await _show(t, 3);
      expect(clicks, [press]);
      owner.goBack();
      await t.pumpAndSettle();
      expect(owner.tab, 4);
      expect(owner.account, isNull);
      owner.goBack();
      await t.pumpAndSettle();
      expect(owner.tab, 0);
      expect(clicks, [press]);
      owner.change(() => owner.haptics = false, local: true);
      await t.pumpAndSettle();
      clicks.clear();
      await tap(t, 4);
      expect(owner.account, isNull);
      await _show(t, 3);
      expect(owner.account, (owner.book as LedgerBook).usable[3].id);
      await _show(t, 3);
      expect(owner.account, isNull);
      await _show(t, 2);
      await t.timedDrag(
        _peel(card),
        const Offset(-227, 0),
        const Duration(milliseconds: 370),
      );
      await t.pumpAndSettle();
      expect(clicks, isEmpty);
      expect(owner.unveiled, contains(card.id));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'the exposed bottom pass still peels directly on the resting wallet',
    (t) async {
      await _open(t);
      final dynamic owner = _owner(t);
      final cards = (owner.book as LedgerBook).usable;
      final last = cards.last;
      final amount = _inside(_bank(cards.length - 1), find.byType(Amount));
      await Scrollable.ensureVisible(t.element(_peel(last)), alignment: .4);
      await t.pumpAndSettle();
      expect(amount, findsNothing);
      await t.timedDrag(
        _peel(last),
        const Offset(-246, 0),
        const Duration(milliseconds: 440),
      );
      await t.pumpAndSettle();
      expect(owner.account, isNull);
      expect(owner.unveiled, contains(last.id));
      expect(amount, findsOneWidget);
      t.binding.handleMemoryPressure();
      await t.pumpAndSettle();
      expect(amount, findsOneWidget);
      owner.change(() => owner.unveiled.clear(), local: true);
      await t.pumpAndSettle();
      expect(amount, findsNothing);
      expect(_peel(last), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'a peeled card never carries an unveiled balance into a hidden or backgrounded wallet',
    (t) async {
      await _open(t);
      final dynamic owner = _owner(t);
      final LedgerBook book = owner.book;
      final card = book.usable[2];
      final balance = _inside(_bank(2), find.byType(Amount));
      await _show(t, 2);
      expect(owner.account, card.id);
      Future<void> peel() async {
        await t.timedDrag(
          _peel(card),
          const Offset(-228, 0),
          const Duration(milliseconds: 390),
        );
        await t.pumpAndSettle();
        expect(t.widget<Amount>(balance).fen, book.balance(card.id).abs());
      }

      await peel();
      final old = t.element(balance);
      await tap(t, 3);
      owner.change(() => owner.hidden = true);
      await t.pumpAndSettle();
      expect(old.mounted, isFalse);
      await tap(t, 4);
      expect(balance, findsNothing);
      expect(_peel(card), findsNothing);
      expect(owner.unveiled, isEmpty);
      owner.change(() => owner.hidden = false);
      await t.pumpAndSettle();
      expect(_peel(card), findsOneWidget);
      await peel();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      try {
        await t.pump();
        expect(balance, findsNothing);
        expect(owner.unveiled, isEmpty);
      } finally {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      }
      await t.pumpAndSettle();
      expect(_peel(card), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
