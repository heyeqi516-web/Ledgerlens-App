import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/storage.dart';

void main() {
  late Directory root;
  late String legacy;
  File file(String key) => File('${root.path}/$key.json');
  Library device() => Library.onDevice(root, clock: () => sampleDay);
  setUp(() async {
    setBookDay(sampleDay);
    root = await Directory.systemTemp.createTemp('ledger-legacy-');
    // The 1.0.0+33 writer saved the synthetic 0.9.5 fixture after a USD
    // quote, a coffee, a template, a pending draft and one test chat.
    legacy = await File('test/fixtures/ledger-1.0.0-local.json').readAsString();
  });
  tearDown(() async {
    await root.delete(recursive: true);
    setBookDay(sampleDay);
  });

  void checkLedger(LedgerBook book) {
    expect(book.demo, isFalse);
    expect(book.balance('debit'), 85225);
    expect(book.balance('cash'), 13700);
    expect(book.records.length, 4);
    expect(
      book.feeOf(book.records.values.singleWhere((e) => e.transfer))?.raw,
      50,
    );
    expect(
      book.records.values
          .singleWhere((e) => e.title == '手冲')
          .bookedRates?['USD']
          ?.micros,
      7250000,
    );
    expect(book.nextBills.single.raw, 350);
    expect(book.options['quick.shop.q1'], '北街咖啡');
    expect(book.templates.single.askAccount, isFalse);
    expect(
      (book.budget, book.weekBudget, book.weekStart, book.statementDay),
      (123400, 32100, 6, 26),
    );
  }

  Json withDeviceData() {
    final data = jsonDecode(legacy) as Json;
    (data['options'] as Json).addAll({
      'chat.alwaysRead': 'old-approval',
      'payment.auto': true,
      'link.devices': {'a' * 64: 'old-device'},
      'serviceToken': 'fake-test-token',
    });
    return data;
  }

  test('1.0.0 local data survives first launch and restart, with portable data kept separate', () async {
    await file('preferences').writeAsString(
      jsonEncode({
        'demo': false,
        'hidden': true,
        'saved.personal': true,
        'favorite': '代扣账单',
      }),
    );
    await file('personal').writeAsString(legacy);
    final lib = device();
    await lib.open();
    checkLedger(lib.book);
    expect(await file('personal').readAsString(), legacy);
    expect(await lib.save(), isTrue);
    final reopened = device();
    await reopened.open();
    checkLedger(reopened.book);
    expect(reopened.preferences['hidden'], isTrue);
    expect(reopened.preferences['favorite'], '代扣账单');
    expect(reopened.book.draft?['title'], '未提交样例');
    expect(reopened.book.options['questions'].single['ask'], '测试私有问题');
    final encoded = await Library.exportChecked(reopened.book);
    final json = jsonDecode(encoded) as Json;
    expect(json.keys, isNot(contains('options')));
    expect(json.keys, isNot(contains('draft')));
    final imported = await Library.importPreview(encoded);
    checkLedger(imported.book);
    expect(imported.book.options, {'quick.shop.q1': '北街咖啡'});
  });

  test('external import ignores local grants, drafts, conversations and lock preferences', () async {
    final source = withDeviceData()
      ..['preferences'] = {
        'hidden': false,
        'ledger_local_gate': {'minutes': -1},
      };
    final book = (await Library.importPreview(jsonEncode(source))).book;
    checkLedger(book);
    expect(book.draft, isNull);
    expect(book.options, {'quick.shop.q1': '北街咖啡'});
    final lib = device();
    await lib.open(target: false);
    lib.preferences['hidden'] = true;
    expect(await lib.save(), isTrue);
    expect(await lib.replace(book), isTrue);
    final cold = device();
    await cold.open();
    expect(cold.preferences['hidden'], isTrue);
    expect(cold.preferences.containsKey('ledger_local_gate'), isFalse);
    expect(cold.book.options, {'quick.shop.q1': '北街咖啡'});
    checkLedger(cold.book);
  });

  test('an older undo file may restore its draft, never its authorizations or chats', () async {
    final lib = device();
    await lib.open(target: false);
    expect(await lib.save(), isTrue);
    await file('before-import').writeAsString(jsonEncode(withDeviceData()));
    final restored = await lib.restorePreview('before-import');
    checkLedger(restored);
    expect(restored.draft?['title'], '未提交样例');
    expect(restored.options, {'quick.shop.q1': '北街咖啡'});
    expect(await lib.replace(restored), isTrue);
    final next = device();
    await next.open();
    expect(next.book.options, {'quick.shop.q1': '北街咖啡'});
    expect(next.book.draft?['title'], '未提交样例');
  });

  test('a failed first settings write does not publish a replacement and can retry', () async {
    final lib = device();
    await lib.open(target: false);
    final blocked = await Directory(file('preferences.next').path).create();
    expect(await lib.replace(Library.preview(legacy)), isFalse);
    expect(lib.book.records, isEmpty);
    expect(lib.failedStage, WriteStage.settings);
    expect(await lib.restores(), isEmpty);
    expect(lib.preferences['saved.personal'], isNot(true));
    await blocked.delete();
    expect(await lib.replace(Library.preview(legacy)), isTrue);
    final cold = device();
    await cold.open();
    checkLedger(cold.book);
  });

  for (final operation in ['restore', 'manual', 'settings']) {
    test(
      'cold restart on fresh personal book if $operation is the first write',
      () async {
        final lib = device();
        await lib.open(target: false);
        lib.preferences['hidden'] = true;
        final ok = switch (operation) {
          'restore' => await lib.replace(Library.preview(legacy)),
          'manual' => await lib.createPoint(),
          _ => await lib.save(prefsOnly: true),
        };
        expect(ok, isTrue);
        final reopened = device();
        await reopened.open();
        expect(reopened.demo, isFalse);
        expect(reopened.preferences['hidden'], isTrue);
        if (operation == 'restore') {
          checkLedger(reopened.book);
          expect(
            (await reopened.restorePreview('before-import')).records,
            isEmpty,
          );
        }
        if (operation == 'manual') {
          expect(await reopened.restores(), hasLength(1));
        }
      },
    );
  }
}
