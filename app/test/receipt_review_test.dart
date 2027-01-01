import 'dart:async';
import 'dart:io';

import 'package:ledger/storage.dart';
import 'package:ledger/services.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show device;
import 'package:material_ui/material_ui.dart' hide Flow;

import 'bills_test.dart' show by, hit, pop;
import 'setup_checklist_test.dart' show mount;

const tea = '支付成功\n实付 15.90\n商家：茶餐厅\n支付时间 2025-03-05 10:35:13\n支付方式 测试卡';
const lunch = '账单详情\n西街餐厅\n-26.50\n交易成功\n支付时间 2025-03-05 12:03:00\n付款方式 测试卡';

void main() {
  late LedgerBook book;
  late List<String> images;
  late List<String> calls;
  late Completer<List<String>>? held;
  late Completer<String>? delayed;
  setUp(() {
    setBookDay(sampleDay);
    book = LedgerBook.blank()
      ..accounts.add(Account('bank', '测试卡', 50000, type: AccountType.bank));
    images = [tea, lunch];
    calls = [];
    held = null;
    delayed = null;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(device, (call) async {
      if (call.method == 'consumeRoute' && !calls.contains('consumeRoute')) {
        calls.add(call.method);
        return 'receiptImage';
      }
      calls.add(call.method);
      if (call.method == 'semanticReceipt') return delayed?.future;
      if (['pickReceipts', 'readReceipts'].contains(call.method)) {
        return held?.future ?? images;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(device, null));
  });

  Future<void> start(
    WidgetTester t, {
    bool narrow = false,
    bool en = false,
  }) async {
    calls.clear();
    await mount(t, book, {}, narrow: narrow, english: en);
    for (final id in ['tab-2', 'entry-screenshot']) {
      await hit(t, by(id));
    }
    expect(calls, isNot(contains('pickReceipts')));
    await hit(t, by('receipt-pick'));
    expect(calls.where((v) => v == 'pickReceipts'), hasLength(1));
  }

  testWidgets(
    'a local category is reviewable and cannot change payment fields',
    (t) async {
      images = [
        '支付成功\n实付 15.90\n商家：春山小店\n商品说明 生椰拿铁\n支付时间 2025-03-05 10:35:13\n支付方式 测试卡',
      ];
      delayed = Completer<String>()..complete('咖啡茶饮');
      await mount(t, book, {'receiptCleanup': 'local-v1'});
      for (final id in ['tab-2', 'entry-screenshot', 'receipt-pick']) {
        await hit(t, by(id));
      }
      expect(calls.where((s) => s == 'semanticReceipt'), hasLength(1));
      expect(book.records, isEmpty);
      await hit(t, by('receipt-check-0'));
      await hit(t, by('receipt-save'));
      final saved = book.records.values.single;
      expect(
        (saved.raw, saved.time, saved.account, saved.income),
        (1590, '10:35', 'bank', false),
      );
      expect(saved.categoryId, 'coffee');
      expect(saved.title, '春山小店');
    },
  );

  testWidgets('late cleanup cannot alter a checked receipt', (t) async {
    delayed = Completer<String>();
    images = [
      '支付成功\n实付 15.90\n商家：春山小店\n商品说明 生椰拿铁\n支付时间 2025-03-05 10:35:13\n支付方式 测试卡',
    ];
    await mount(t, book, {'receiptCleanup': 'local-v1'});
    await hit(t, by('tab-2'));
    await hit(t, by('entry-screenshot'));
    await t.tap(by('receipt-pick'));
    await t.pump(const Duration(milliseconds: 250));
    await t.pump(const Duration(milliseconds: 260));
    expect(calls, contains('semanticReceipt'));
    expect(find.text('春山小店'), findsOneWidget);
    await t.tap(by('receipt-check-0'));
    await t.pump(const Duration(milliseconds: 110));
    delayed!.complete('咖啡茶饮');
    await t.pumpAndSettle();
    expect(find.text('春山小店'), findsOneWidget);
    await hit(t, by('receipt-save'));
    final result = book.records.values.single;
    expect((result.raw, result.title, result.time), (1590, '春山小店', '10:35'));
    expect(result.account, 'bank');
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'external images cannot trigger an online request by themselves',
    (t) async {
      images = ['支付成功\n实付 18.60\n商家：饮品店\n商品说明 生椰拿铁'];
      final dir = (await t.runAsync(
        () => Directory.systemTemp.createTemp('ledger-shared-'),
      ))!;
      final lib = Library(dir);
      await t.runAsync(() => lib.open(target: false));
      addTearDown(() async {
        await dir.delete(recursive: true);
      });
      lib.preferences.addAll({
        Online.chat.key: true,
        'model.deepseek': 'deepseek-v4-flash',
      });
      lib.preferences['receiptCleanup'] = OnlineServices(lib.preferences)
          .receiptDestination
          .consent;
      await mount(t, lib.book, lib.preferences, library: lib);
      expect(calls, contains('readReceipts'));
      expect(by('receipt-share-clean'), findsOneWidget);
      expect(calls, isNot(contains('semanticReceipt')));
      expect(lib.book.records, isEmpty);
      await hit(t, by('receipt-close'));
    },
  );

  testWidgets('image settings return to the same unposted review', (t) async {
    final prefs = <String, dynamic>{};
    await mount(t, book, prefs, narrow: true);
    await hit(t, by('tab-2'));
    await hit(t, by('entry-screenshot'));
    await hit(t, by('receipt-mode'));
    expect(by('receipt-basic'), findsOneWidget);
    await hit(t, by('receipt-basic'));
    await pop(t);
    await hit(t, by('receipt-pick'));
    await hit(t, by('receipt-check-0'));
    await hit(t, by('receipt-mode-edit'));
    expect(by('receipt-local'), findsOneWidget);
    await pop(t);
    expect(by('receipt-save'), findsOneWidget);
    expect(book.records, isEmpty);
    await hit(t, by('receipt-close'));
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'multiple pictures require selection and a single explicit commit',
    (t) async {
      await start(t);
      expect(by('receipt-check-1'), findsOneWidget);
      await hit(t, by('receipt-save'));
      expect(book.records, isEmpty);
      await hit(t, by('receipt-check-1'));
      expect(book.records, isEmpty);
      await hit(t, by('receipt-save'));
      expect(book.records, hasLength(1));
      final posted = book.records.values.single;
      expect(
        (posted.raw, posted.time, posted.account),
        (2650, '12:03', 'bank'),
      );
      expect(book.balance('bank'), 47350);
      expect(by('entry-screenshot'), findsNothing);
      await hit(t, find.text('撤销'));
      expect(book.records, isEmpty);
      expect(book.balance('bank'), 50000);
    },
  );

  testWidgets(
    'duplicate within selection is reviewed before posting, not posted twice',
    (t) async {
      images = [tea, tea];
      await start(t);
      expect(find.textContaining('疑似重复'), findsOneWidget);
      await hit(t, by('receipt-check-0'));
      await hit(t, by('receipt-check-1'));
      await hit(t, by('receipt-save'));
      expect(book.records, isEmpty);
      await hit(t, find.text('同一笔'));
      expect(book.records, hasLength(1));
      expect(book.balance('bank'), 48410);
      await start(t);
      await hit(t, by('receipt-check-0'));
      await hit(t, by('receipt-save'));
      await hit(t, find.text('同一笔'));
      expect(by('receipt-save'), findsOneWidget);
      expect(book.records, hasLength(1));
    },
  );

  testWidgets(
    'partial failure keeps source indices, corrections are staged and do not overwrite drafts',
    (t) async {
      final draft = book.draft = {'title': '未完成', 'amount': '5'};
      images = [tea, '', '支付成功\n¥32.00\n收款方\n小店'];
      await start(t, narrow: true);
      expect(find.textContaining('未识别'), findsWidgets);
      expect(find.textContaining('缺日期'), findsWidgets);
      await hit(t, by('receipt-check-2'));
      expect(by('key-完成').hitTestable(), findsOneWidget);
      await hit(t, by('key-完成'));
      expect(book.records, isEmpty);
      expect(book.draft, same(draft));
      await hit(t, by('receipt-close'));
      expect(book.records, isEmpty);
      expect(book.draft, same(draft));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('multiple statement rows can be reviewed from Android shares', (
    t,
  ) async {
    images = [
      '账单\n本月 支出 ¥55.00 收入 ¥99.00\n发普通红包 -55.00\n人情来往\n07-14 08:33\n收到普通红包 +99.00\n人情来往\n07-13 23:22',
      tea,
    ];
    final dir = (await t.runAsync(
      () => Directory.systemTemp.createTemp('ledger-review-'),
    ))!;
    setBookDay(DateTime.now());
    final lib = Library(dir);
    await t.runAsync(() => lib.open(target: false));
    addTearDown(() async {
      await dir.delete(recursive: true);
    });
    book = lib.book;
    await mount(
      t,
      book,
      lib.preferences,
      library: lib,
      english: true,
      narrow: true,
    );
    expect(calls, contains('readReceipts'));
    expect(calls, isNot(contains('pickReceipts')));
    for (final id in [0, 1]) {
      await hit(t, by('receipt-edit-$id'));
      await hit(t, by('key-Done'));
    }
    expect(book.records, isEmpty);
    await hit(t, by('receipt-save'));
    expect(book.records.values.map((e) => (e.income, e.raw)), [
      (false, 5500),
      (true, 9900),
    ]);
    for (var i = 0; i < 60 && by('receipt-save').evaluate().isNotEmpty; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await t.pumpAndSettle();
    }
    expect(by('receipt-save'), findsNothing);
    await t.pumpWidget(const SizedBox());
    var flushed = false;
    lib.flush().then((_) => flushed = true);
    for (int i = 0; i < 80 && !flushed; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await t.pump(const Duration(milliseconds: 30));
    }
    expect(flushed, isTrue);
    final again = Library(dir);
    await t.runAsync(() => again.open(target: false));
    expect(again.book.records.values.map((e) => (e.income, e.raw)), [
      (false, 5500),
      (true, 9900),
    ]);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'cancel while recognizing discards late results and releases the batch',
    (t) async {
      held = Completer<List<String>>();
      await mount(t, book, {});
      await hit(t, by('tab-2'));
      await hit(t, by('entry-screenshot'));
      await t.tap(by('receipt-pick'));
      await t.pump(const Duration(milliseconds: 130));
      expect(find.text('本机识别中'), findsOneWidget);
      await pop(t);
      expect(calls, contains('cancelReceipts'));
      held!.complete(images);
      await t.pumpAndSettle();
      expect(book.records, isEmpty);
      expect(by('entry-screenshot'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  test('batch validation and stale undo are all or nothing', () {
    const e = Entry(
      0,
      '11:40',
      '奶茶',
      650,
      Kind.food,
      categoryId: 'food',
      account: 'bank',
    );
    expect(
      () => book.postReceipts([e, e.copy(account: 'missing')]),
      throwsFormatException,
    );
    expect(book.balance('bank'), 50000);
    expect(book.records, isEmpty);
    final posted = book.postReceipts([e, e.copy(time: '14:00')]);
    expect(book.balance('bank'), 48700);
    book.withdraw(posted[0]);
    expect(book.undoReceipts(posted), isFalse);
    expect(book.balance('bank'), 49350);
    expect(book.records, hasLength(1));
  });
}
