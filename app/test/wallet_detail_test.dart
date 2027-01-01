// Optional visual checks use the synthetic book and local preview font only.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show Amount, Overview;
import 'package:material_ui/material_ui.dart' hide Flow;

import 'classic_ui_test.dart' show back, openAction;
import 'overview_test.dart' show boot;
import 'pass_test.dart' show bookOf, showAndTap, setField;
import 'posting_test.dart' show tap;

const _font = String.fromEnvironment('LEDGER_REVIEW_FONT');
const _page = Size(1280 / 3.25, 2772 / 3.25);
Finder key(String id) => find.byKey(Key(id));
Future<void> _start(
  WidgetTester t, {
  bool narrow = false,
  bool night = false,
}) async {
  if (_font.isNotEmpty) {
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

  await boot(
    t,
    classic: true,
    size: narrow ? const Size(320, 650) : _page,
    night: narrow || night,
    scale: narrow ? 1.7 : 1,
  );
}

Future<void> _frame(WidgetTester t, String label) async {
  expect(t.takeException(), isNull, reason: label);
  if (_font.isEmpty) return;
  final layer = t.binding.renderViews.single.debugLayer! as OffsetLayer;
  await t.runAsync(() async {
    final image = await layer.toImage(
      Offset.zero & t.view.physicalSize,
      pixelRatio: 3.25,
    );
    try {
      final file = File('build/wallet-detail/$label.png');
      await file.parent.create(recursive: true);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await file.writeAsBytes(data!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

Future<void> hit(WidgetTester t, String name) => showAndTap(t, Key(name));
Future<void> _choose(WidgetTester t, String id, String choice) async {
  expect(key(choice), findsNothing);
  final toggle = '$id-toggle';
  await hit(t, toggle);
  expect(t.getSize(key(toggle)).shortestSide, greaterThanOrEqualTo(48));
  await hit(t, choice);
  await hit(t, toggle);
  expect(key(choice), findsOneWidget);
  expect(t.getCenter(key(choice)).dy, closeTo(t.getCenter(key(toggle)).dy, .5));
}

Finder header(int i) =>
    find.descendant(of: key('bank-$i'), matching: key('pass-header'));

Future<void> measure(
  WidgetTester t,
  String phase,
  int active, {
  bool fan = false,
}) async {
  final card = key('bank-$active');
  await t.pump();
  var last = t.getRect(card);
  var motion = 0.0;
  for (int i = 1; i <= 29; i++) {
    await t.pump(const Duration(milliseconds: 16));
    final r = t.getRect(card);
    if (fan) {
      expect(
        r.size.aspectRatio,
        closeTo(85.6 / 53.98, .001),
        reason: '$phase $i',
      );
    }
    final delta = (r.topLeft - last.topLeft).distance;
    expect(delta, lessThan(phase == 'turn' ? 68 : 45), reason: '$phase $i');
    motion += delta;
    last = r;
    if (i % 3 == 0) await _frame(t, '$phase-$i');
  }
  expect(motion, greaterThan(95));
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'repeated packet taps wrap to the first card and respect a privacy interruption',
    (t) async {
      await _start(t);
      await tap(t, 4);
      final dynamic host = t.state(find.byType(Overview));
      final cards = bookOf(t).usable;
      await t.tapAt(t.getTopLeft(key('bank-2')) + const Offset(60, 25));
      await t.pumpAndSettle();
      final target = t.getCenter(key('bank-3'));
      Future<void> step() async {
        await t.tapAt(target);
        await t.pump();
        await t.pump(const Duration(milliseconds: 95));
      }

      for (int i = 0; i < cards.length; i++) {
        await step();
      }
      await t.pumpAndSettle();
      expect(host.account, cards[2].id);
      await step();
      await step();
      await t.tap(find.byIcon(Icons.visibility_outlined).first);
      await t.pumpAndSettle();
      expect(host.hidden, isTrue);
      expect(host.account, cards[3].id);
      expect(host.unveiled, isEmpty);
    },
  );
  testWidgets('an interrupted turn retraces its original geometry', (t) async {
    await _start(t);
    await tap(t, 4);
    final dynamic host = t.state(find.byType(Overview));
    final cards = bookOf(t).usable;
    await t.tapAt(t.getTopLeft(key('bank-2')) + const Offset(60, 25));
    await t.pumpAndSettle();
    final first = key('bank-2'), next = key('bank-3');
    final before = t.getRect(first);
    await t.tap(next);
    await t.pump();
    await t.pump(const Duration(milliseconds: 190));
    final gesture = await t.startGesture(t.getCenter(header(3)));
    await gesture.moveBy(const Offset(49, 0));
    await t.pump(const Duration(milliseconds: 16));
    await gesture.moveBy(const Offset(55, 0));
    await t.pump(const Duration(milliseconds: 16));
    final outgoing = t.getRect(first);
    await gesture.up();
    await t.pump();
    expect(
      (t.getRect(first).topLeft - outgoing.topLeft).distance,
      lessThan(.1),
    );
    await t.pumpAndSettle();
    expect(host.account, cards[2].id);
    expect(t.getRect(first), before);
  });
  for (final delay in [80, 220]) {
    testWidgets('repeat taps $delay ms apart keep the next packet reachable', (
      t,
    ) async {
      await _start(t);
      await tap(t, 4);
      final dynamic host = t.state(find.byType(Overview));
      final cards = bookOf(t).usable;
      await t.tapAt(t.getTopLeft(key('bank-2')) + const Offset(60, 25));
      await t.pumpAndSettle();
      final target = t.getCenter(key('bank-3'));
      await t.tapAt(target);
      await t.pump();
      await t.pump(Duration(milliseconds: delay));
      Rect next() => t.getRect(key('bank-4'));
      final before = next();
      await t.tapAt(target);
      await t.pump();
      expect(next(), before);
      var prev = next();
      double peak = 0;
      for (int i = 0; i < 54; i++) {
        await t.pump(const Duration(milliseconds: 16));
        final now = next();
        peak = (now.top - prev.top).abs().clamp(peak, double.infinity);
        prev = now;
      }
      await t.pumpAndSettle();
      expect(host.account, cards[4].id);
      expect(peak, lessThan(28));
      expect(t.takeException(), isNull);
    });
  }
  testWidgets(
    'all four visible packet strips cycle back without a geometry jump or revealing a balance',
    (t) async {
      await _start(t);
      await tap(t, 4);
      final dynamic host = t.state(find.byType(Overview));
      final cards = bookOf(t).usable;
      final order = cards.map((a) => a.id).toList();
      await t.tapAt(t.getTopLeft(key('bank-2')) + const Offset(60, 25));
      await t.pumpAndSettle();
      final face = t.getRect(key('bank-2'));
      final pass = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('bank-'),
      );
      final amount = find.descendant(of: pass, matching: find.byType(Amount));
      List<Rect> geometry() => [
        for (int i = 0; i < cards.length; i++) t.getRect(key('bank-$i')),
      ];
      for (final film in [false, true]) {
        await t.tap(
          find
              .byIcon(
                film
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
              )
              .first,
        );
        await t.pumpAndSettle();
        if (film) {
          host.change(() => host.prefs['film'] = true);
          await t.pumpAndSettle();
        }
        expect(host.hidden, !film);
        for (int j = 0; j < cards.length; j++) {
          final i = (3 + j) % cards.length;
          final strip = j % 4;
          final start = geometry();
          final anchor = start[(i + strip) % cards.length];
          final hit = strip == 0
              ? anchor.center
              : anchor.topCenter + const Offset(0, 5);
          await t.tapAt(hit);
          await t.pump();
          expect(geometry(), start);
          var previous = start;
          for (int k = 1; k <= 25; k++) {
            await t.pump(const Duration(milliseconds: 16));
            final current = geometry();
            for (int a = 0; a < cards.length; a++) {
              expect(
                (current[a].top - previous[a].top).abs(),
                lessThan(33),
                reason: 'entry $i · card $a · frame $k',
              );
              expect(
                (current[a].height - previous[a].height).abs(),
                lessThan(25),
              );
            }
            expect(amount, findsNothing);
            previous = current;
          }
          await t.pumpAndSettle();
          expect(host.account, cards[i].id);
          expect(geometry()[i], face);
          expect(host.unveiled, isEmpty);
        }
        expect(host.account, cards[2].id);
        expect(bookOf(t).usable.map((a) => a.id), order);
      }
      await t.tapAt(face.topLeft + const Offset(46, 23));
      await t.pumpAndSettle();
      expect(host.account, isNull);
    },
  );
  for (final dark in [false, true]) {
    testWidgets(
      'the next header rises directly out of a visible packet (night=$dark)',
      (t) async {
        await _start(t, night: dark);
        await tap(t, 4);
        final dynamic host = t.state(find.byType(Overview));
        final cards = bookOf(t).usable;
        final style = dark ? 'dark' : 'light';
        await t.tapAt(t.getTopLeft(key('bank-2')) + const Offset(60, 25));
        await t.pumpAndSettle();
        expect(host.hidden, isFalse);
        expect(host.prefs['film'], isNull);
        expect(key('peel-${cards[2].id}'), findsNothing);
        expect(
          find.descendant(
            of: key('bank-2'),
            matching: find.byIcon(Icons.visibility_outlined),
          ),
          findsNothing,
        );
        final active = t.getRect(key('bank-2'));
        final next = key('bank-3');
        final original = t.getRect(next);
        var last = original;
        await _frame(t, 'relay-$style-0');
        await t.tap(next);
        await t.pump();
        for (int i = 1; i <= 25; i++) {
          await t.pump(const Duration(milliseconds: 16));
          final now = t.getRect(next);
          expect((now.top - last.top).abs(), lessThan(26));
          expect(now.top, lessThanOrEqualTo(last.top + .05));
          expect(
            t.getRect(key('bank-4')).bottom,
            greaterThanOrEqualTo(original.bottom - 15),
          );
          final previous = t.getRect(key('bank-2'));
          expect(
            now.top < active.top + 49 || previous.top < active.top + 49,
            isTrue,
          );
          if (i >= 15) {
            expect(now.size.aspectRatio, closeTo(85.6 / 53.98, .001));
          }
          if (i == 5 || i == 11 || i == 15 || i == 17 || i == 21 || i == 25) {
            await _frame(t, 'relay-$style-$i');
          }
          last = now;
        }
        await t.pumpAndSettle();
        expect(last, active);
        expect(host.account, cards[3].id);
        expect(bookOf(t).usable, cards);
        await t.tap(find.byIcon(Icons.visibility_outlined).first);
        await t.pumpAndSettle();
        expect(host.hidden, isTrue);
        expect(
          find.descendant(
            of: next,
            matching: find.byIcon(Icons.visibility_off_outlined),
          ),
          findsNothing,
        );
        await t.tap(find.byIcon(Icons.visibility_off_outlined).first);
        await t.pumpAndSettle();
        expect(host.hidden, isFalse);
        host.change(() => host.prefs['film'] = true);
        await t.pumpAndSettle();
        expect(key('peel-${cards[3].id}'), findsOneWidget);
        host.change(() => host.unveiled.add(cards[3].id), local: true);
        await t.pumpAndSettle();
        await _frame(t, 'relay-$style-reseal');
        await tap(t, '贴回膜');
        expect(host.unveiled, isEmpty);
        expect(key('peel-${cards[3].id}'), findsOneWidget);
      },
    );
  }
  testWidgets('sample every frame through lift, sideways exchange and return', (
    t,
  ) async {
    await _start(t);
    await tap(t, 4);
    final dynamic o = t.state(find.byType(Overview));
    final cards = bookOf(t).usable;
    await t.tapAt(t.getTopLeft(key('bank-2')) + const Offset(60, 25));
    await measure(t, 'open', 2, fan: true);
    final start = t.getCenter(header(2));
    final g = await t.startGesture(start);
    await g.moveBy(const Offset(-44, 0));
    await t.pump(const Duration(milliseconds: 16));
    expect(start.dx - t.getCenter(header(2)).dx, closeTo(44, 2));
    await g.moveBy(const Offset(-56, 0));
    await t.pump(const Duration(milliseconds: 16));
    expect(start.dx - t.getCenter(header(2)).dx, inExclusiveRange(75, 100));
    await _frame(t, 'touch');
    await g.up();
    await measure(t, 'turn', 3);
    expect(o.account, cards[3].id);
    expect(o.unveiled, isEmpty);
    await t.tapAt(t.getTopLeft(key('bank-3')) + const Offset(60, 25));
    await measure(t, 'close', 3, fan: true);
    expect(o.account, isNull);
    expect(bookOf(t).usable, cards);
  });
  testWidgets(
    'neighbours yield continuously before a haptic detent and recover on reversal',
    (t) async {
      await _start(t);
      await tap(t, 4);
      final cards = bookOf(t).usable;
      final origin = t.getTopLeft(key('bank-0'));
      final dy = t.getTopLeft(key('bank-1')).dy - origin.dy;
      final before = t.getCenter(header(1));
      final lower = t.getCenter(header(2));
      final g = await t.startGesture(origin + const Offset(54, 27));
      await t.pump(const Duration(milliseconds: 540));
      await t.pump(const Duration(milliseconds: 210));
      final lifted = t.getCenter(header(0));
      await g.moveBy(Offset(0, .35 * dy));
      await t.pump(const Duration(milliseconds: 16));
      expect(t.getCenter(header(0)).dy - lifted.dy, closeTo(.35 * dy, 1));
      expect(
        before.dy - t.getCenter(header(1)).dy,
        inExclusiveRange(.2 * dy, .45 * dy),
      );
      expect(t.getCenter(header(2)), lower);
      await g.moveBy(Offset(0, dy));
      await t.pump(const Duration(milliseconds: 16));
      expect(
        lower.dy - t.getCenter(header(2)).dy,
        inExclusiveRange(.2 * dy, .45 * dy),
      );
      await _frame(t, 'neighbours');
      await g.moveBy(Offset(0, -dy));
      await t.pump(const Duration(milliseconds: 16));
      expect(t.getCenter(header(2)), lower);
      await g.moveBy(Offset(0, .91 * dy));
      await t.pump(const Duration(milliseconds: 16));
      final release = t.getCenter(header(0));
      await g.up();
      await t.pump();
      expect((t.getCenter(header(0)) - release).distance, lessThan(.01));
      for (int i = 1; i <= 18; i++) {
        await t.pump(const Duration(milliseconds: 16));
        if (i % 3 == 0) await _frame(t, 'drop-$i');
      }
      await t.pumpAndSettle();
      expect(bookOf(t).usable[1].id, cards[0].id);
    },
  );
  testWidgets(
    'deep type, issuer and design retain selection on a narrow dark editor',
    (t) async {
      await _start(t, narrow: true);
      final b = bookOf(t);
      await openAction(t, '添加账户');
      await setField(t, 'bank-name', '一张自定义卡');
      expect(key('account-kind-bank'), findsOneWidget);
      await hit(t, 'card-type-toggle');
      expect(key('account-kind-debit'), findsNothing);
      await hit(t, 'card-type-toggle');
      await _choose(t, 'card-type', 'account-kind-virtual');
      await _frame(t, 'type-dark');
      await _choose(t, 'card-icons', 'symbol-45');
      await _choose(t, 'card-styles', 'card-style-9');
      expect(
        t.getCenter(key('card-preview')).dy,
        closeTo(t.getCenter(key('card-photo')).dy, .01),
      );
      await _frame(t, 'art-dark');
      await hit(t, 'card-preview');
      await _frame(t, 'preview-dark');
      await tap(t, '预览贴膜');
      await back(t);
      await tap(t, const Key('card-save'));
      final saved = decodeBook(encodeBook(b)).accounts
          .singleWhere((a) => a.name == '一张自定义卡');
      expect(
        (saved.type, saved.icon, saved.style),
        (AccountType.virtual, 45, 9),
      );
    },
  );

  testWidgets(
    'legacy debit retains its kind, balance and tail after deep edits and cancellation',
    (t) async {
      await _start(t);
      final b = bookOf(t);
      final old = b.usable.first..type = AccountType.debit;
      b.touch();
      final before = encodeBook(b);
      final net = b.position().net;
      await tap(t, 4);
      await t.tapAt(t.getTopLeft(key('bank-0')) + const Offset(52, 25));
      await t.pumpAndSettle();
      await showAndTap(t, '编辑');
      expect(key('account-kind-debit'), findsOneWidget);
      await hit(t, 'card-type-toggle');
      expect(key('account-kind-bank'), findsNothing);
      await hit(t, 'account-kind-other');
      await hit(t, 'account-kind-debit');
      await hit(t, 'card-type-toggle');
      await hit(t, 'card-network');
      await showAndTap(t, 'JCB');
      await _choose(t, 'card-icons', 'symbol-44');
      await _choose(t, 'card-styles', 'card-style-8');
      await _frame(t, 'legacy-art');
      await back(t);
      expect(encodeBook(b), before);
      await tap(t, '接着填');
      expect(key('symbol-44'), findsOneWidget);
      expect(key('card-style-8'), findsOneWidget);
      await tap(t, const Key('card-save'));
      final saved = decodeBook(encodeBook(b)).card(old.id)!;
      expect(
        (saved.type, saved.tail, saved.network, saved.icon, saved.style),
        (AccountType.debit, old.tail, CardNetwork.jcb, 44, 8),
      );
      expect(net, b.position().net);
    },
  );
}
