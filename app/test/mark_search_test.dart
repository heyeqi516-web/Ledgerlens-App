import 'dart:convert';
import 'dart:typed_data';

import 'package:ledger/book.dart';

import 'pass_test.dart' show png;

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/main.dart'
    show liftMarkBorder, resolvedMark, brandForTitle;
import 'package:ledger/services.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'pass_test.dart' show showAndTap;
import 'classic_ui_test.dart' show openAction;
import 'overview_test.dart' show boot;

void main() {
  test('service plans, carrier names and category art all survive export', () {
    final book = LedgerBook.showcase();
    for (final name in [
      'Google AI Pro',
      'Google AI Pro · 工作',
      'Google AI Pro (2 TB)',
      'Google AI Pro（家庭版）',
      'Google AI Pro 年付',
      'Google AI Ultra',
      'Gemini Pro',
    ]) {
      expect(brandForTitle(name)?.name, 'Gemini');
    }
    for (final name in ['中国电信宽带', '电信话费', '中国电信话费套餐 · 家庭']) {
      expect(brandForTitle(name)?.name, '中国电信');
    }
    expect(brandForTitle('话费'), isNull);
    book.setTitleMark('Gemini', png);
    expect(resolvedMark(book, 'Google AI Pro · 工作'), png);
    book.categories.first.emblem = png;
    final copy = decodeBook(encodeBook(book));
    expect(copy.categories.first.emblem, png);
    expect(() => book.validateCategoryArt('bad'), throwsFormatException);
  });
  test('merchant artwork is scoped to a ledger and survives export without changing postings', () {
    final book = LedgerBook.showcase();
    final prior = encodeBook(book);
    book.setTitleMark('咖啡', png);
    final copy = decodeBook(encodeBook(book));
    expect(copy.titleMarks['咖啡'], png);
    expect(() => copy.setTitleMark('咖啡', 'fake'), throwsFormatException);
    expect(copy.titleMarks['咖啡'], png);
    copy.setTitleMark('咖啡', '');
    expect(encodeBook(copy), prior);
    expect(book.titleMarks['咖啡'], png);
  });
  test(
    'site mapping never treats a URL, path or card number as an icon host',
    () {
      expect(markSites('招行'), contains('cmbchina.com'));
      expect(markSites('GitHub'), ['github.com']);
      expect(markSites('支付宝'), ['alipay.com']);
      expect(markSites('example.org'), ['example.org']);
      for (final s in [
        'https://a.cn?card=1',
        '127.0.0.1',
        'localhost:8080',
        '张三的储蓄卡',
        '622234567890',
        'a/b',
      ]) {
        expect(markSites(s), isEmpty);
      }
      expect(() => MarkSource.duck.image('a.com/path'), throwsFormatException);
      expect(() => MarkSource.self.image('/a'), throwsFormatException);
    },
  );
  test('resource indexes only admit png names', () {
    Uint8List raw(String s) => Uint8List.fromList(utf8.encode(s));
    expect(
      parseMarkIndex(
        raw('{"png":["x.png","../a.png","a.svg"]}'),
        MarkSource.dashboard,
      ),
      ['x'],
    );
    expect(
      parseMarkIndex(
        raw('[{"Reference":"pay","PNG":"Yes"},{"Reference":"xyz","PNG":"No"}]'),
        MarkSource.self,
      ),
      ['pay'],
    );
  });
  test('denied, cancelled and revoked icon requests remain offline', () async {
    final api = OnlineServices({});
    Future<void> check(MarkSearch job) async {
      await expectLater(
        job.search('GitHub', null, (hit) async {
          fail('unexpected image');
        }),
        throwsA(isA<ServiceCancelled>()),
      );
    }

    await check(MarkSearch(api));
    api.setAllowed(Online.icons, true);
    await check(MarkSearch(api)..cancel());
    final stale = MarkSearch(api);
    api.setAllowed(Online.icons, false);
    api.setAllowed(Online.icons, true);
    await check(stale);
  });
  test(
    'edge cut preserves enclosed white, refuses empty and multicolor borders',
    () {
      final img = Uint8List(400)..fillRange(0, 400, 255);
      expect(liftMarkBorder(img, 10, 10), isFalse);
      for (int i = 2; i < 8; i++) {
        for (int j = 2; j < 8; j++) {
          if (i == 2 || i == 7 || j == 2 || j == 7) img[(i * 10 + j) * 4] = 0;
        }
      }
      expect(liftMarkBorder(img, 10, 10), isTrue);
      expect(img[3], 0);
      expect(img[55 * 4 + 3], 255);
      expect(img[22 * 4 + 3], 255);
      expect(liftMarkBorder(img, 10, 10), isFalse);
    },
  );
  testWidgets(
    'icon search is opt-in and cancellation does not replace the card art',
    (t) async {
      await boot(
        t,
        classic: true,
        size: const Size(320, 640),
        scale: 1.35,
        night: true,
      );
      await openAction(t, '添加账户');
      await showAndTap(t, '选择图标');
      await t.enterText(find.byKey(const Key('mark-query')), '622234567890');
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('mark-go')));
      await t.pumpAndSettle();
      expect(find.textContaining('请输入品牌名'), findsOneWidget);
      await showAndTap(t, '支付宝');
      expect(find.text('允许在线搜图联网？'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('选择图标'), findsOneWidget);
      expect(find.byKey(const Key('photo-mark')), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
}
