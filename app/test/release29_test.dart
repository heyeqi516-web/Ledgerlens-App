import 'dart:io';

import 'package:ledger/period.dart';

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Flow;
import 'package:ledger/main.dart' show agentPrompt, Ledger, device, Overview;
import 'package:ledger/book.dart';
import 'package:ledger/storage.dart';
import 'package:ledger/services.dart';

import 'overview_test.dart' show boot;

void main() {
  setUp(() => setBookDay(sampleDay));
  Json receipt(String id, {int fen = 1200}) => {
    'id': id * 32,
    'time': DateTime(
      today.year,
      today.month,
      today.day,
      10,
      10,
    ).millisecondsSinceEpoch,
    'source': 'wx',
    'fen': fen,
    'name': '早餐店',
    'strict': true,
    'grant': 'scope',
  };
  LedgerBook personal() {
    final b = LedgerBook.blank();
    b.accounts.add(Account('card', '储蓄卡', 9000));
    b.options.addAll({
      'payment.scope': 'a' * 32,
      'payment.wx': true,
      'payment.grant': 'scope',
      'payment.wx.account': 'card',
      'payment.auto': true,
    });
    return b;
  }

  test('notification intake validates account, deduplicates and books in integer minor units', () {
    final b = personal(), r = PaymentReceipt.read(receipt('a'))!;
    expect(r.canPost(b), isTrue);
    expect(r.canPost(LedgerBook()), isFalse);
    expect(PaymentReceipt.read(receipt('x')), isNull);
    expect(PaymentReceipt.read(receipt('a', fen: -20)), isNull);
    for (final changes in [
      {'grant': 'stale'},
      {'strict': false},
      {'name': ''},
      {'source': 'ali'},
    ]) {
      expect(
        PaymentReceipt.read({...receipt('1'), ...changes})!.canPost(b),
        isFalse,
      );
    }
    final entry = r.post(b);
    expect(entry.time, '10:10');
    expect(b.balance('card'), 7800);
    expect(r.canPost(b), isFalse);
    expect(() => r.post(b), throwsFormatException);
    final similar = PaymentReceipt.read(receipt('b'))!;
    expect(similar.possibleDuplicate(b), isTrue);
    expect(similar.canPost(b), isFalse);
    final next = PaymentReceipt.read(receipt('c', fen: 1500))!;
    expect(next.canPost(b), isTrue);
    b.card('card')!.archived = true;
    expect(next.canPost(b), isFalse);
    expect(() => next.post(b), throwsFormatException);
    expect(b.records.length, 1);
  });
  test('private options survive a disk reopen while a shared export carries no notification grants', () async {
    final dir = await Directory.systemTemp.createTemp('ledger-test-receipt');
    addTearDown(() => dir.delete(recursive: true));
    final lib = Library(dir, clock: () => sampleDay);
    await lib.open(target: false);
    lib.personal = personal();
    final first = PaymentReceipt.read(receipt('b'))!;
    first.post(lib.book);
    expect(jsonEncode(encodeBook(lib.book)), isNot(contains('payment.grant')));
    expect(await lib.save(), isTrue);
    final second = Library(dir);
    await second.open(target: false);
    expect(first.processed(second.book), isTrue);
    expect(second.book.balance('card'), 7800);
    expect(second.book.records.length, 1);
  });
  test('conversation is bounded and isolated by thread, destination, and message source', () {
    final rows = <Json>[
      for (int i = 0; i < 14; i++)
        {
          'ask': 'ask$i',
          'reply': 'r' * 700,
          'conversation': 'a',
          'audience': 'x',
        },
      {'ask': 'local-private', 'reply': 'X', 'conversation': 'a'},
      {'ask': 'different', 'reply': 'X', 'conversation': 'a', 'audience': 'y'},
      {'ask': 'previous', 'reply': 'X', 'conversation': 'b', 'audience': 'x'},
    ];
    final turns = conversationTurns(rows, 'a', 'x');
    expect(turns.length, 10);
    expect(turns.first, contains('ask4'));
    expect(turns.last, contains('ask13'));
    expect(turns.last.length, lessThan(500));
    expect(turns.join(), isNot(contains('private')));
    expect(conversationTurns(rows, 'c', 'x'), isEmpty);
    final book = LedgerBook.showcase();
    expect(sharedRows(book, '本月花了多少', SpendingIndex(book.all)).length, 25);
  });
  test(
    'agent prompt has the pin, short-lived credential and an approval step',
    () {
      final prompt = agentPrompt('192.168.1.8/abcd|fakeSpki|fixture-token');
      for (final s in [
        '--json "{}"',
        '--pinnedpubkey',
        'sha256//fakeSpki',
        'Bearer fixture-token',
        '六位码',
        'https://192.168.1.8:43762/ledger',
      ]) {
        expect(prompt, contains(s));
      }
    },
  );
  Finder key(String k) => find.byKey(Key(k));
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> show(WidgetTester t, String title) async {
    await tap(t, key('dock-search'));
    await t.enterText(key('global-query'), title);
    await t.pumpAndSettle();
    await tap(t, key('action-$title'));
  }

  testWidgets(
    'new local chat and history picker preserve the original answers',
    (t) async {
      await boot(t, classic: true);
      await show(t, '问助手');
      expect(key('chat-mode'), findsOneWidget);
      await tap(t, key('chat-prompt-0'));
      await tap(t, key('chat-new'));
      expect(key('chat-new'), findsOneWidget);
      await t.tap(key('chat-new'));
      await t.pump(const Duration(milliseconds: 200));
      expect(find.text('已经是新对话了'), findsOneWidget);
      await tap(t, key('chat-history'));
      await tap(t, find.text('这个月花了多少？').last);
      expect(key('chat-new'), findsOneWidget);
    },
  );
  testWidgets('demo never requests access or reads a personal payment', (
    t,
  ) async {
    final calls = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(device, (
      call,
    ) async {
      calls.add(call.method);
      return null;
    });
    await boot(t, classic: true);
    await show(t, '支付通知记账');
    expect(find.text('测试中 · 可能漏记，请核对账单'), findsOneWidget);
    expect(find.textContaining('示例账本不接收'), findsOneWidget);
    expect(calls.where((k) => k.startsWith('payment')), isEmpty);
  });
  testWidgets('payment beta warning fits dark narrow screens and large type', (
    t,
  ) async {
    await boot(
      t,
      classic: true,
      night: true,
      size: const Size(320, 640),
      scale: 1.7,
    );
    await show(t, '支付通知记账');
    final warning = key('payment-beta');
    final text = find.descendant(of: warning, matching: find.byType(Text));
    expect(t.widget<Text>(text).data, '测试中 · 可能漏记，请核对账单');
    expect(t.getRect(warning).contains(t.getRect(text).bottomRight), isTrue);
    expect(t.getRect(warning).bottom, lessThan(640));
    final dynamic app = t.state(find.byType(Ledger));
    app.chooseLocale('en');
    await t.pumpAndSettle();
    expect(t.widget<Text>(text).data, contains('Some payments may be missed'));
    expect(t.getRect(warning).contains(t.getRect(text).bottomRight), isTrue);
    expect(t.getRect(warning).bottom, lessThan(640));
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'personal ledger only acknowledges notification after durable write',
    (t) async {
      final dir = await t.runAsync(
        () => Directory.systemTemp.createTemp('ledger-intake-ui'),
      );
      addTearDown(() => dir!.delete(recursive: true));
      final lib = Library(dir!, clock: () => sampleDay);
      await t.runAsync(() => lib.open(target: false));
      lib.personal = personal();
      lib.preferences['brandAsked'] = true;
      final row = receipt('c');
      bool ack = false;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(device, (
        call,
      ) async {
        if (call.method == 'paymentRead') {
          return {
            'granted': true,
            'configured': true,
            'rows': jsonEncode([row, row]),
          };
        }
        if (call.method == 'paymentConsume') ack = true;
        return null;
      });
      await t.pumpWidget(Ledger(library: lib));
      await t.pumpAndSettle();
      for (int i = 0; i < 35 && !ack; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump(const Duration(milliseconds: 20));
      }
      expect(ack, isTrue);
      expect(lib.book.records.length, 1);
      expect(lib.book.balance('card'), 7800);
      final cold = Library(dir);
      await t.runAsync(() => cold.open(target: false));
      expect(cold.book.records.length, 1);
      expect(cold.book.balance('card'), 7800);
      expect(find.byType(Overview), findsOneWidget);
      await show(t, '支付通知记账');
      expect(find.text('测试中 · 可能漏记，请核对账单'), findsOneWidget);
      expect(key('notice-wx'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      // Opening a search result saves the recent action in the background.
      var flushed = false;
      lib.flush().then((_) => flushed = true);
      for (int i = 0; i < 100 && !flushed; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await t.pump(const Duration(milliseconds: 20));
      }
      expect(flushed, isTrue);
      expect(lib.failed, isFalse, reason: lib.problem);
    },
  );
}
