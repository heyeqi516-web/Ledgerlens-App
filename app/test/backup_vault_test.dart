import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/backup_vault.dart';
import 'package:ledger/storage.dart';
import 'package:ledger/book.dart';

void main() {
  late Directory root;
  late BackupVault vault;
  late bool unavailable;
  setUp(() async {
    setBookDay(sampleDay);
    root = await Directory.systemTemp.createTemp('ledger-backup-');
    unavailable = false;
    // Test double for the platform channel. Android Keystore is exercised on device.
    final frames = <String, Uint8List>{};
    vault = BackupVault((write, scope, bytes) async {
      if (unavailable) throw StateError('offline');
      if (write) {
        frames[scope] = Uint8List.fromList(bytes);
        return Uint8List(bytes.length + 28);
      }
      if (bytes.any((b) => b != 0) || !frames.containsKey(scope)) {
        throw const FormatException('invalid');
      }
      return frames[scope]!;
    });
  });
  tearDown(() async {
    await root.delete(recursive: true);
    setBookDay(sampleDay);
  });
  test('first manual backup before any edit survives a cold restart', () async {
    final first = Library(root, vault: vault);
    await first.open();
    expect(await first.createPoint(), isTrue);
    final reopened = Library(root, vault: vault);
    await reopened.open();
    final point = (await reopened.points()).single;
    expect(point.encrypted, isTrue);
    expect(
      (await reopened.restorePreview(point.name)).records.length,
      first.book.records.length,
    );
    final file = File('${root.path}/${point.name}.json');
    final raw = await file.readAsBytes();
    expect(BackupVault.protected(raw), true);
    raw[raw.length - 1]++;
    await file.writeAsBytes(raw);
    await expectLater(
      reopened.restorePreview(point.name),
      throwsFormatException,
    );
    await reopened.open();
    expect(reopened.book.records.length, first.book.records.length);
  });
  test('old snapshots stay readable on migration failure; retry preserves date and contents', () async {
    final old = Library(root);
    await old.open();
    expect(await old.createPoint(), true);
    final point = (await old.points()).single;
    final file = File('${root.path}/${point.name}.json');
    final plain = await file.readAsString();
    final current = Library(root, vault: vault);
    await current.open();
    unavailable = true;
    expect(await current.protectBackups(), false);
    expect(await file.readAsString(), plain);
    expect(await current.createPoint(), false);
    expect(await current.restores(), [point.name]);
    unavailable = false;
    expect(await current.protectBackups(), true);
    expect(
      (await current.points()).single.savedAt
          .difference(point.savedAt)
          .inMilliseconds
          .abs(),
      lessThan(2),
    );
    expect((await current.restorePreview(point.name)).demo, true);
    expect(await current.protectBackups(), true);
  });
  test(
    'multi-frame backup rejects truncation and a different file scope',
    () async {
      final file = File('${root.path}/frames');
      final text = '记账' * 180000;
      await vault.write(file, 'a', text);
      expect(await vault.read(file, 'a'), text);
      await expectLater(vault.read(file, 'b'), throwsFormatException);
      final handle = await file.open(mode: FileMode.append);
      await handle.truncate(await file.length() - 1);
      await handle.close();
      await expectLater(vault.read(file, 'a'), throwsFormatException);
    },
  );
  test(
    'automatic and rotated prior books remain readable and separate',
    () async {
      final lib = Library(root, vault: vault);
      await lib.open();
      expect(await lib.changeBook(false), isTrue);
      lib.preferences['backup'] = true;
      lib.book.add(const Entry(0, '07:15', '早餐', 501, Kind.food, account: ''));
      expect(await lib.save(), true);
      final auto = (await lib.restores(automatic: true)).single;
      expect((await lib.restorePreview(auto)).records.length, 1);
      expect(await lib.replace(LedgerBook.blank()), true);
      lib.book.add(const Entry(0, '07:15', '早餐', 777, Kind.food, account: ''));
      expect(await lib.replace(LedgerBook.blank()), true);
      final backups = (await lib.restores()).where(
        (s) => s.startsWith('before-'),
      );
      expect(backups.length, 2);
      expect(
        {
          for (final key in backups)
            (await lib.restorePreview(key)).records.values.single.raw,
        },
        {501, 777},
      );
    },
  );
}
