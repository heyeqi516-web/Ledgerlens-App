import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';

import 'support/card_fixture.dart';

void main() {
  setUp(() => setBookDay(sampleDay));

  testWidgets(
    'a cover survives a book round trip separately from issuer and balance',
    (t) async {
      final b = LedgerBook.showcase();
      final account = b.accounts.first;
      final old = encodeBook(b);
      final restored = decodeBook(old).accounts.first;
      expect(restored.network, CardNetwork.none);
      expect(restored.cardImage, isEmpty);
      final jpeg = cardFixture();
      final codec = await t.runAsync(
        () => ui.instantiateImageCodec(base64Decode(jpeg)),
      );
      final frame = await t.runAsync(() => codec!.getNextFrame());
      expect(frame!.image.width, 1080);
      expect(frame.image.height, 681);
      frame.image.dispose();
      codec!.dispose();
      account.cardImage = jpeg;
      account.network = CardNetwork.visa;
      final saved = decodeBook(encodeBook(b));
      final card = saved.accounts.first;
      expect(card.cardImage, jpeg);
      expect(card.network, CardNetwork.visa);
      expect(card.emblem, restored.emblem);
      expect(card.icon, restored.icon);
      expect(saved.computeChanges(), b.computeChanges());
      card.cardImage = '';
      card.network = CardNetwork.none;
      expect(encodeBook(saved), old);
    },
  );

  test(
    'import never accepts a path, huge or mis-sized cover, or unknown network',
    () {
      final b = LedgerBook.showcase();
      final acct = b.accounts.first;
      for (final bad in [
        'content://arbitrary',
        'a' * 512004,
        cardFixture(width: 90),
        '////',
      ]) {
        acct.cardImage = bad;
        expect(() => decodeBook(encodeBook(b)), throwsFormatException);
      }
      acct.cardImage = '';
      final invalid = encodeBook(b);
      (invalid['accounts'] as List).first['network'] = 'x';
      expect(() => decodeBook(invalid), throwsFormatException);
    },
  );
}
