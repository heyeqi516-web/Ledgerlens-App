import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart'
    show
        appVersion,
        projectRepo,
        projectSource,
        BrandCache,
        Overview,
        ledgerLocales;
import 'package:material_ui/material_ui.dart' hide Flow;
import 'package:ledger/services.dart';
import 'package:ledger/storage.dart';

void main() {
  setUp(() => setBookDay(sampleDay));

  testWidgets(
    'brand download hint fits a narrow screen and can be dismissed offline',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 680);
      t.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(() {
        t.view.reset();
        t.platformDispatcher.clearAllTestValues();
      });
      final prefs = <String, dynamic>{'summaryFirst': true};
      final cache = BrandCache(prefs, () async => null, () async => false);
      addTearDown(cache.dispose);
      await t.pumpWidget(
        MaterialApp(
          locale: ledgerLocales.first,
          supportedLocales: ledgerLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Overview(
            brands: cache,
            memoryPrefs: prefs,
            classic: true,
            restart: () {},
            mode: ThemeMode.system,
            changeMode: (_) {},
          ),
        ),
      );
      await t.pumpAndSettle();
      final hint = find.text('品牌图标未下载');
      expect(hint, findsOneWidget);
      expect(t.widget<Text>(hint).maxLines, 1);
      expect(find.text('使用个人账本'), findsOneWidget);
      expect(find.textContaining('清空'), findsNothing);
      expect(find.text('Wi-Fi 下载'), findsOneWidget);
      final download = find.byKey(const Key('brand-wifi-start'));
      await Scrollable.ensureVisible(t.element(download), alignment: .5);
      await t.pumpAndSettle();
      await t.tap(download);
      await t.pumpAndSettle();
      expect(find.text('联网下载品牌图标？'), findsOneWidget);
      expect(find.textContaining('首字或简图'), findsOneWidget);
      expect(cache.enabled, isFalse);
      await t.tap(find.text('暂不开启'));
      await t.pumpAndSettle();
      expect(hint, findsNothing);
      expect(cache.enabled, isFalse);
      expect(prefs['brandAsked'], isTrue);
    },
  );

  test('the published source link and release tag match this version', () {
    expect(repositoryName(projectRepo), isTrue);
    expect(validRelease('v$appVersion'), isTrue);
    expect(
      File('pubspec.yaml').readAsStringSync(),
      contains('version: $appVersion+'),
    );
    expect(projectSource, 'https://github.com/$projectRepo/tree/v$appVersion');
    expect(
      File('android/app/src/main/assets/ledger-agent.md').readAsStringSync(),
      contains(projectSource),
    );
    expect(
      File('assets/AGPL-3.0.txt').readAsStringSync(),
      contains('GNU AFFERO GENERAL PUBLIC LICENSE'),
    );
  });

  test('0.9.5 export restores balances, fees and one undoable cycle after a restart', () async {
    final dir = await Directory.systemTemp.createTemp('ledger-upgrade-');
    addTearDown(() => dir.delete(recursive: true));
    final lib = Library(dir, clock: () => sampleDay);
    await lib.open(target: false);
    final text = await File('test/fixtures/ledger-0.9.5.json').readAsString();
    expect(await lib.replace(Library.preview(text)), isTrue);
    final b = lib.book;
    expect(b.shops.resolve(b)['food'], ['小馆', '食堂']);
    expect(
      (b.budget, b.weekBudget, b.weekStart, b.statementDay),
      (123400, 32100, 6, 26),
    );
    expect((b.balance('debit'), b.balance('cash')), (85950, 13700));
    expect(b.feeOf(b.records.values.singleWhere((e) => e.transfer))?.raw, 50);
    final outstanding = b.nextBills;
    expect(identical(outstanding, b.nextBills), isTrue);
    final paid = b.confirm(outstanding.single)!;
    expect(b.confirm(outstanding.single), isNull);
    expect(b.balance('debit'), 85600);
    expect(b.nextBills.single.day, 31);
    expect(outstanding.single.day, 0);
    expect(await lib.save(), isTrue);
    final second = Library(dir, clock: () => sampleDay);
    await second.open(target: false);
    final after = second.book;
    expect(after.nextBills.single.day, 31);
    expect(after.remove(after.records[paid.id]!), isTrue);
    expect(after.nextBills.single.day, 0);
    expect(after.nextBills, after.all.pending);
    expect((after.balance('debit'), after.balance('cash')), (85950, 13700));
    expect(after.records.length, 3);
    expect(await second.save(), isTrue);
    final third = Library(dir, clock: () => sampleDay);
    await third.open(target: false);
    expect(
      (third.book.balance('debit'), third.book.nextBills.single.day),
      (85950, 0),
    );
  });

  test(
    'notification categorization respects user choices and ambiguous matches',
    () {
      final b = LedgerBook.blank();
      PaymentReceipt payment(String name) =>
          PaymentReceipt('a' * 32, 'wx', sampleDay, name, 800, true, 'g');
      String? match(String name) => payment(name).category(b)?.id;
      expect(match('不认识的商家'), 'misc');
      expect(match('瑞幸咖啡'), 'coffee');
      b.shops.set('coffee', []);
      expect(match('瑞幸咖啡'), 'misc');
      b.shops.set('food', ['小馆']);
      expect(match('小馆'), 'food');
      b.shops.set('market', ['小馆']);
      expect(match('小馆'), 'misc');
      b.merchants['小馆'] = 'daily';
      expect(match('小馆'), 'daily');
      final child = Category('lunch', '午餐', Kind.food, parent: 'food');
      b.categories.add(child);
      b.merchants['小馆'] = 'lunch';
      expect(match('小馆'), 'lunch');
      b.category('food')!.hidden = true;
      expect(match('小馆'), 'misc');
      expect(
        () => payment('小馆').post(b, selected: child),
        throwsFormatException,
      );
      expect(b.records, isEmpty);
    },
  );
}
