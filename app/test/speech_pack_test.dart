import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart' show MethodCall, PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show device, Ledger, Overview;
import 'package:ledger/storage.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'bills_test.dart' show by, hit, pop;
import 'hold_harness.dart' show selectQuickHold;
import 'overview_test.dart' show boot;

class _Local extends Library {
  _Local() : super(Directory('.')) {
    sample = LedgerBook.showcase();
    personal = LedgerBook.blank();
  }

  @override
  Future<bool> save({bool prefsOnly = false}) async => true;
}

void main() {
  late List<String> calls;
  late bool installed;
  late Future<bool> Function() install;
  late bool allowRemoval;

  setUp(() {
    setBookDay(sampleDay);
    calls = [];
    installed = false;
    allowRemoval = true;
    install = () async => true;
    final bus =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    bus.setMockMethodCallHandler(device, (c) async {
      switch (c.method) {
        case 'speechReady':
          return installed;
        case 'semanticReady':
          return true;
        case 'serviceToken':
          return false;
        case 'speechInstall':
          calls.add('install ${c.arguments}');
          return installed = await install();
        case 'speechRemove':
          calls.add(c.method);
          if (allowRemoval) installed = false;
          return allowRemoval;
        case 'dictate':
        case 'holdDictation':
          calls.add(c.method);
          if (!installed) throw PlatformException(code: 'speechMissing');
          return '早餐八块五';
        case 'microphoneAccess':
        case 'speechCancelInstall':
        case 'semanticInstall':
        case 'semanticRemove':
          calls.add(c.method);
      }
      return null;
    });
    addTearDown(() => bus.setMockMethodCallHandler(device, null));
  });

  testWidgets('missing pack offers choices and leaves manual entry usable', (
    t,
  ) async {
    await boot(t, classic: true);
    final dynamic owner = t.state(find.byType(Overview));
    final book = owner.book as LedgerBook;
    final before = book.records.length;
    await t.longPress(by('tab-2'));
    await t.pumpAndSettle();
    expect(by('hold-voice'), findsNothing);
    expect(find.text('魔搭 · 约 128 MiB'), findsOneWidget);
    expect(find.text('GitHub · 124 MiB'), findsOneWidget);
    expect(by('speech-pack-import'), findsOneWidget);
    await hit(t, by('speech-pack-later'));
    expect(calls, ['holdDictation']);
    await hit(t, by('tab-2'));
    await hit(t, by('entry-voice'));
    await pop(t);
    expect(by('entry-voice'), findsOneWidget);
    expect(calls, ['holdDictation', 'dictate']);
    await hit(t, by('key-4'));
    await hit(t, by('key-完成'));
    expect(book.records.length, before + 1);
    expect(book.records.values.last.raw, 400);
  });

  testWidgets('ModelScope failure waits for a deliberate GitHub retry', (
    t,
  ) async {
    await boot(
      t,
      classic: true,
      size: const Size(320, 665),
      scale: 1.45,
      night: true,
    );
    await hit(t, by('dock-search'));
    await t.enterText(by('global-query'), '魔搭');
    await t.pumpAndSettle();
    await hit(t, by('action-语音识别包'));
    expect(calls, isEmpty);
    install = () async => throw PlatformException(code: 'speechDownload');
    await hit(t, by('speech-pack-download'));
    await t.pump(const Duration(seconds: 4));
    expect(find.textContaining('下载失败'), findsOneWidget);
    expect(calls, ['install download']);
    final pending = Completer<bool>();
    install = () => pending.future;
    await hit(t, by('speech-pack-github'));
    final dynamic owner = t.state(find.byType(Overview));
    owner.speechPackProgress.value = .25;
    await t.pumpAndSettle();
    expect(find.text('GitHub · 25%'), findsOneWidget);
    expect(by('speech-pack-download'), findsNothing);
    pending.complete(true);
    await t.pumpAndSettle();
    expect(calls, ['install download', 'install github']);
    expect(by('speech-pack-github'), findsNothing);
    expect(installed, isTrue);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'GitHub cancellation and verification errors never change hosts',
    (t) async {
      await boot(t, classic: true);
      await t.longPress(by('tab-2'));
      await t.pumpAndSettle();
      install = () async => throw PlatformException(code: 'speechArchive');
      await hit(t, by('speech-pack-github'));
      expect(find.textContaining('校验失败'), findsOneWidget);
      expect(calls, ['holdDictation', 'install github']);
      final pending = Completer<bool>();
      install = () => pending.future;
      await hit(t, by('speech-pack-github'));
      await hit(t, by('speech-pack-cancel'));
      pending.complete(false);
      await t.pumpAndSettle();
      expect(calls, [
        'holdDictation',
        'install github',
        'install github',
        'speechCancelInstall',
      ]);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'quick voice file picker dismiss, wrong ZIP, retry without recording',
    (t) async {
      await boot(t, classic: true);
      await selectQuickHold(t);
      await t.longPress(by('tab-2'));
      await t.pumpAndSettle();
      await hit(t, by('quick-voice'));
      install = () async => false;
      await hit(t, by('speech-pack-import'));
      expect(find.textContaining('无效'), findsNothing);
      install = () async => throw PlatformException(code: 'speechArchive');
      await hit(t, by('speech-pack-import'));
      expect(find.textContaining('识别包无效'), findsOneWidget);
      install = () async => true;
      await hit(t, by('speech-pack-import'));
      expect(installed, isTrue);
      expect(calls, [
        'dictate',
        'install import',
        'install import',
        'install import',
      ]);
      expect(by('key-完成'), findsNothing);
      await hit(t, by('tab-2'));
      await hit(t, by('entry-voice'));
      expect(calls.last, 'dictate');
      expect(by('key-完成'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'download receives progress, cancels once and ignores a late callback',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(360, 740);
      addTearDown(t.view.reset);
      await t.pumpWidget(Ledger(library: _Local()));
      await t.pumpAndSettle();
      final pending = Completer<bool>();
      install = () => pending.future;
      await t.longPress(by('tab-2'));
      await t.pumpAndSettle();
      await hit(t, by('speech-pack-download'));
      Future<void> progress(double value) async {
        await t.binding.defaultBinaryMessenger.handlePlatformMessage(
          device.name,
          device.codec.encodeMethodCall(
            MethodCall('speechInstallProgress', value),
          ),
          null,
        );
        await t.pump();
      }

      await progress(.625);
      expect(
        t.widget<LinearProgressIndicator>(by('speech-pack-progress')).value,
        .625,
      );
      expect(find.text('魔搭 · 62%'), findsOneWidget);
      await hit(t, by('speech-pack-cancel'));
      await progress(1);
      pending.complete(false);
      await t.pumpAndSettle();
      expect(calls, [
        'holdDictation',
        'install download',
        'speechCancelInstall',
      ]);
      expect(by('speech-pack-progress'), findsNothing);
      expect(find.textContaining('已安装'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'English large text handles storage errors and back cancels an import once',
    (t) async {
      await boot(
        t,
        classic: true,
        size: const Size(320, 650),
        scale: 1.5,
        night: true,
      );
      final dynamic app = t.state(find.byType(Ledger));
      app.chooseLocale('en');
      await t.pumpAndSettle();
      await hit(t, by('tab-2'));
      await hit(t, by('entry-voice'));
      expect(find.text('Speech pack'), findsOneWidget);
      install = () async => throw PlatformException(code: 'speechStorage');
      await hit(t, by('speech-pack-import'));
      expect(find.text('Not enough storage'), findsOneWidget);
      final pending = Completer<bool>();
      install = () => pending.future;
      await hit(t, by('speech-pack-import'));
      await pop(t);
      pending.complete(false);
      await t.pumpAndSettle();
      expect(calls, [
        'dictate',
        'install import',
        'install import',
        'speechCancelInstall',
      ]);
      expect(by('entry-voice'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'speech settings manage pack without changing cleanup or receipts',
    (t) async {
      await boot(
        t,
        classic: true,
        size: const Size(320, 665),
        scale: 1.45,
        night: true,
      );
      final dynamic owner = t.state(find.byType(Overview));
      owner.prefs['speechCleanup'] = 'local-v1';
      owner.prefs['receiptCleanup'] = 'local-v1';
      await hit(t, by('dock-search'));
      await t.enterText(by('global-query'), '语音整理');
      await t.pumpAndSettle();
      await hit(t, by('action-语音整理'));
      await hit(t, by('speech-pack'));
      install = () async => throw PlatformException(code: 'speechDownload');
      await hit(t, by('speech-pack-download'));
      expect(find.textContaining('下载失败'), findsOneWidget);
      install = () async => true;
      await hit(t, by('speech-pack-download'));
      expect(installed, isTrue);
      await hit(t, by('speech-pack'));
      await hit(t, by('speech-pack-remove'));
      await pop(t);
      expect(installed, isTrue);
      allowRemoval = false;
      await hit(t, by('speech-pack-remove'));
      await hit(t, find.text('移除'));
      expect(find.textContaining('移除失败'), findsOneWidget);
      allowRemoval = true;
      await hit(t, by('speech-pack-remove'));
      await hit(t, find.text('移除'));
      expect(installed, isFalse);
      await hit(t, by('speech-pack-import'));
      expect(installed, isTrue);
      expect(calls, [
        'install download',
        'install download',
        'speechRemove',
        'speechRemove',
        'install import',
      ]);
      expect(owner.prefs['speechCleanup'], 'local-v1');
      expect(owner.prefs['receiptCleanup'], 'local-v1');
      expect(t.takeException(), isNull);
    },
  );
}
