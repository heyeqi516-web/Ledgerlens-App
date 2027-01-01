import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show Overview, device;
import 'package:material_ui/material_ui.dart' hide Flow;

import 'classic_ui_test.dart' show openAction;
import 'overview_test.dart' show boot;
import 'pass_test.dart' show bookOf, png, setField, showAndTap;
import 'posting_test.dart' show tap;
import 'support/card_fixture.dart';

Finder key(String name) => find.byKey(Key(name));

void mockPictures(String? Function() cover) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    device,
    (call) async => switch (call.method) {
      'pickEmblem' => png,
      'pickCardImage' => cover(),
      _ => null,
    },
  );
  addTearDown(() => messenger.setMockMethodCallHandler(device, null));
}

void main() {
  testWidgets(
    'narrow editor keeps the network, emblem and custom crop independent',
    (t) async {
      final jpeg = cardFixture();
      String? value = jpeg;
      mockPictures(() => value);
      await boot(
        t,
        classic: true,
        night: true,
        size: const Size(320, 665),
        scale: 1.65,
      );
      final book = bookOf(t);
      await openAction(t, '添加账户');
      final preview = t.getSize(key('pass-preview'));
      expect(preview.aspectRatio, closeTo(85.60 / 53.98, .0001));
      await setField(t, 'bank-name', '独立卡面');
      await showAndTap(t, '选择图标');
      await showAndTap(t, const Key('mark-photo'));
      await showAndTap(t, const Key('card-network'));
      await showAndTap(t, 'American Express');
      await showAndTap(t, const Key('card-photo'));
      expect(key('pass-cover'), findsOneWidget);
      await showAndTap(t, const Key('card-photo-reset'));
      expect(key('pass-cover'), findsNothing);
      await showAndTap(t, const Key('card-photo'));
      await showAndTap(t, const Key('card-styles-toggle'));
      await showAndTap(t, const Key('card-style-8'));
      expect(key('pass-cover'), findsNothing);
      await showAndTap(t, const Key('card-photo'));
      value = null;
      await showAndTap(t, const Key('card-photo'));
      expect(key('pass-cover'), findsOneWidget);
      expect(key('card-save').hitTestable(), findsOneWidget);
      await tap(t, const Key('card-save'));
      final saved = decodeBook(encodeBook(book)).accounts
          .singleWhere((a) => a.name == '独立卡面');
      expect(
        (saved.network, saved.style, saved.cardImage, saved.emblem),
        (CardNetwork.amex, 8, jpeg, png),
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'a cover edit is not a balance correction and cannot reveal a hidden photo',
    (t) async {
      final jpg = cardFixture();
      mockPictures(() => jpg);
      await boot(t, classic: true, size: const Size(394, 853));
      final b = bookOf(t);
      final original = b.usable.first;
      original.exactOpening = ExactMinor.fromRatio(
        BigInt.from(original.opening * 10 + 1),
        BigInt.from(10),
      );
      b.touch();
      final count = b.records.length;
      final net = b.position().net;
      await tap(t, 4);
      final card = key('bank-0');
      expect(t.getSize(card).aspectRatio, closeTo(85.60 / 53.98, .0001));
      await t.tapAt(t.getTopLeft(card) + const Offset(56, 25));
      await t.pumpAndSettle();
      await showAndTap(t, '编辑');
      await showAndTap(t, const Key('card-photo'));
      await showAndTap(t, const Key('card-network'));
      await showAndTap(t, 'Visa');
      await tap(t, const Key('card-save'));
      final saved = b.card(original.id)!;
      expect(saved.exactOpening, same(original.exactOpening));
      expect((saved.cardImage, saved.network), (jpg, CardNetwork.visa));
      expect((count, net), (b.records.length, b.position().net));
      expect(
        find.descendant(of: card, matching: key('pass-cover')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text('Visa')),
        findsOneWidget,
      );
      final dynamic host = t.state(find.byType(Overview));
      host.change(() {
        host.hidden = true;
      });
      await t.pumpAndSettle();
      expect(key('pass-cover'), findsNothing);
      await showAndTap(t, '编辑');
      expect(key('pass-cover'), findsNothing);
      await showAndTap(t, const Key('card-photo-reset'));
      await tap(t, const Key('card-save'));
      expect(b.card(original.id)!.cardImage, isEmpty);
      expect(b.card(original.id)!.network, CardNetwork.visa);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'a card returning midway retraces its lift without changing size or order',
    (t) async {
      await boot(t, classic: true, size: const Size(394, 853));
      final b = bookOf(t);
      final order = b.usable;
      final card = key('bank-2');
      await tap(t, 4);
      final initial = t.getRect(card);
      await t.tapAt(initial.topLeft + const Offset(54, 24));
      await t.pump();
      await t.pump(const Duration(milliseconds: 210));
      final before = t.getRect(card);
      await t.tapAt(before.topLeft + const Offset(54, 24));
      await t.pump();
      final after = t.getRect(card);
      expect((after.topLeft - before.topLeft).distance, lessThan(.01));
      expect(after.height, closeTo(before.height, .01));
      await t.pump(const Duration(milliseconds: 105));
      expect(t.getRect(card).top, greaterThan(before.top));
      expect(t.getSize(card).aspectRatio, closeTo(85.6 / 53.98, .001));
      await t.pumpAndSettle();
      expect(t.getRect(card), initial);
      expect(b.usable, order);
      expect(t.takeException(), isNull);
    },
  );
}
