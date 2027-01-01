import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show Ledger, Overview, device;
import 'package:ledger/storage.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'bills_test.dart' show by, hit;
import 'recovery_test.dart' show expense;

void main() {
  testWidgets(
    'legacy demo: cancel, complete missing months and reopen from disk',
    (t) async {
      final root = (await t.runAsync(
        () => Directory.systemTemp.createTemp('ledger-demo-ui-'),
      ))!;
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(device, (call) async => null);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(380, 810);
      addTearDown(() async {
        messenger.setMockMethodCallHandler(device, null);
        t.view.reset();
        setBookDay(sampleDay);
        await root.delete(recursive: true);
      });

      // A saved pre-expansion sample. A single edit protects its whole month.
      final legacy = Library(root, clock: () => sampleDay);
      await t.runAsync(() => legacy.open());
      final kept = legacy.book.add(
        expense(
          1260,
          day: dayOffset(DateTime(2025, 8, 7)),
          title: '旧账手填',
        ).copy(account: '微信'),
      );
      final balance = legacy.book.balance('微信');
      expect(await t.runAsync(() => legacy.save()), isTrue);
      final lib = Library(root, clock: () => sampleDay);
      await t.runAsync(() => lib.open());
      await t.pumpWidget(Ledger(library: lib));
      await t.pumpAndSettle();
      Future<void> openBackup() async {
        await hit(t, by('dock-search'));
        await hit(t, find.text('全部设置'));
        await hit(t, find.text('数据与备份'));
      }

      await openBackup();
      // The production shell seeds its usual child categories on startup.
      expect(lib.book.records.length, legacy.book.records.length);
      final before = Library.export(lib.book);
      final fill = by('add-sample-history');
      await hit(t, fill);
      expect(find.text('补全往年示例？'), findsOneWidget);
      await hit(t, find.text('取消'));
      expect(fill, findsOneWidget);
      expect(Library.export(lib.book) == before, isTrue);

      await hit(t, fill);
      await hit(t, find.text('补全'));
      // Replacement validates both files and writes a rollback in real time.
      for (var i = 0; i < 250 && fill.evaluate().isNotEmpty; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump(const Duration(milliseconds: 40));
      }
      await t.pumpAndSettle();
      expect(fill, findsNothing);
      expect(find.byType(Overview), findsOneWidget);
      final dynamic home = t.state(find.byType(Overview));
      expect(home.book, same(lib.book));
      void check(LedgerBook book) {
        expect(book.month(DateTime(2024, 1)), isNotEmpty);
        expect(book.month(DateTime(2026, 6)), isNotEmpty);
        expect(book.month(DateTime(2025, 8)).single.id, kept.id);
        expect(book.balance('微信'), balance);
        expect(book.canFillSampleHistory, isFalse);
        for (final row in legacy.book.records.values) {
          expect(encodeEntry(book.records[row.id]!), encodeEntry(row));
        }
      }

      check(lib.book);
      final updated = Library.export(lib.book);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
      await t.runAsync(() => lib.flush());
      final reopened = Library(root, clock: () => sampleDay);
      await t.runAsync(() => reopened.open());
      check(reopened.book);
      expect(Library.export(reopened.book) == updated, isTrue);
      await t.pumpWidget(Ledger(library: reopened));
      await t.pumpAndSettle();
      await openBackup();
      expect(fill, findsNothing);
      expect(find.text('重置示例账本'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
  );
}
