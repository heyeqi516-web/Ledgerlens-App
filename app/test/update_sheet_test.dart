import 'dart:async';

import 'package:flutter/services.dart'
    show MethodCall, PlatformException, SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/main.dart' show Overview, device, projectRepo;
import 'package:ledger/services.dart' show LedgerRelease, LedgerApk;
import 'package:material_ui/material_ui.dart';

import 'bills_test.dart' show by, hit, pop;
import 'overview_test.dart' show boot;

void main() {
  const tag = 'v9.9.9';
  const notes = '语音识别包可按需安装\n优化日历切换和账本恢复';
  final apk = LedgerApk(
    name: 'Ledger-9.9.9.apk',
    size: 38 * 1024 * 1024,
    sha256: 'ab' * 32,
  );
  late dynamic owner;
  late List<MethodCall> calls;
  late List<String> clipboard;
  late Future<bool> Function() download;
  late Future<String> Function() install;
  setUp(() {
    calls = [];
    clipboard = [];
    download = () async => true;
    install = () async => 'opened';
    final bus =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    bus.setMockMethodCallHandler(SystemChannels.platform, (c) async {
      if (c.method == 'Clipboard.setData') clipboard.add(c.arguments['text']);
      return null;
    });
    bus.setMockMethodCallHandler(device, (c) async {
      if (c.method.startsWith('update') || c.method == 'source') calls.add(c);
      return switch (c.method) {
        'updateDownload' => await download(),
        'updateInstall' => await install(),
        'source' => true,
        _ => null,
      };
    });
    addTearDown(() {
      bus.setMockMethodCallHandler(device, null);
      bus.setMockMethodCallHandler(SystemChannels.platform, null);
    });
  });

  Future<void> open(
    WidgetTester t, {
    String repo = projectRepo,
    bool asset = true,
    bool narrow = false,
  }) async {
    await boot(
      t,
      classic: true,
      size: narrow ? const Size(320, 646) : const Size(390, 820),
      night: narrow,
      scale: narrow ? 1.7 : 1,
    );
    owner = t.state(find.byType(Overview));
    final release = LedgerRelease(
      repo: repo,
      version: tag,
      notes: notes,
      url: 'https://github.com/$repo/releases/tag/$tag',
      apk: asset ? apk : null,
    );
    owner.prefs['releaseRepo'] = repo;
    owner.prefs['releaseVersion'] = tag;
    owner.prefs['releaseInfo'] = release.toJson();
    await hit(t, by('dock-search'));
    await t.enterText(by('global-query'), '版本与来源');
    await t.pumpAndSettle();
    await hit(t, by('action-版本与来源'));
    await hit(t, by('about-update'));
    expect(find.text('Ledger $tag'), findsOneWidget);
    expect(find.text(notes), findsOneWidget);
    expect(calls, isEmpty);
    expect(clipboard, isEmpty);
  }

  testWidgets(
    'only tapping the official mirror copies its code and opens Lanzou',
    (t) async {
      await open(t, narrow: true);
      expect(find.textContaining('38.0 MiB'), findsOneWidget);
      expect(
        find.descendant(
          of: by('update-mirror'),
          matching: find.textContaining('5n00'),
        ),
        findsOneWidget,
      );
      await hit(t, by('update-mirror'));
      expect(clipboard, ['5n00']);
      expect(calls.single.method, 'source');
      expect(calls.single.arguments, 'https://sierror.lanzout.com/b0j25q14d');
      await hit(t, by('update-github'));
      expect(clipboard, ['5n00']);
      expect(
        calls.last.arguments,
        'https://github.com/$projectRepo/releases/tag/$tag',
      );
      await hit(t, by('update-skip'));
      expect(by('update-sheet'), findsNothing);
      expect(owner.prefs['releaseSkip'], '$projectRepo#$tag');
      expect(owner.prefs['releaseLater'], isNull);
      await hit(t, by('about-update'));
      await hit(t, by('update-later'));
      expect(by('update-sheet'), findsNothing);
      expect(owner.prefs['releaseSkip'], isNull);
      expect(owner.prefs['releaseLater']['key'], '$projectRepo#$tag');
      expect(t.takeException(), isNull);
    },
  );

  for (final repo in [projectRepo, 'example/alternate']) {
    testWidgets('no verified asset gives only external links for $repo', (
      t,
    ) async {
      await open(t, repo: repo, asset: repo != projectRepo);
      expect(by('update-download'), findsNothing);
      expect(by('update-install'), findsNothing);
      expect(
        by('update-mirror'),
        repo == projectRepo ? findsOneWidget : findsNothing,
      );
      await hit(t, by('update-github'));
      expect(
        calls.single.arguments,
        'https://github.com/$repo/releases/tag/$tag',
      );
      expect(clipboard, isEmpty);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets(
    'download, permission and install each require a deliberate action',
    (t) async {
      await open(t);
      final pending = Completer<bool>();
      download = () => pending.future;
      await hit(t, by('update-download'));
      expect(calls.single.arguments, {
        'repo': projectRepo,
        'version': tag,
        'name': apk.name,
        'sha256': apk.sha256,
        'size': apk.size,
        'mirror': false,
      });
      owner.updateProgress.value = .5;
      await t.pumpAndSettle();
      expect(find.textContaining('50%'), findsOneWidget);
      expect(by('update-install'), findsNothing);
      pending.complete(true);
      await t.pumpAndSettle();
      expect(calls.single.method, 'updateDownload');
      install = () async => 'permission';
      await hit(t, by('update-install'));
      expect(find.textContaining('允许 Ledger 安装应用'), findsOneWidget);
      expect(calls.last.arguments, calls.first.arguments);
      expect(calls.length, 2);
      install = () async => 'opened';
      await hit(t, by('update-install'));
      expect(calls.length, 3);
      expect(by('update-sheet'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('cancel and system back stop downloads and ignore late replies', (
    t,
  ) async {
    await open(t);
    final first = Completer<bool>();
    final second = Completer<bool>();
    download = () => first.future;
    await hit(t, by('update-download'));
    await hit(t, by('update-cancel'));
    download = () => second.future;
    await hit(t, by('update-download'));
    first.complete(true);
    await t.pumpAndSettle();
    expect(by('update-progress'), findsOneWidget);
    await pop(t);
    second.complete(true);
    await t.pumpAndSettle();
    expect(by('update-sheet'), findsNothing);
    expect(calls.map((e) => e.method), [
      'updateDownload',
      'updateCancel',
      'updateDownload',
      'updateCancel',
    ]);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'closing during native install checks cancels without popping About',
    (t) async {
      await open(t);
      final pending = Completer<String>();
      install = () => pending.future;
      await hit(t, by('update-download'));
      await hit(t, by('update-install'));
      await pop(t);
      pending.complete('opened');
      await t.pumpAndSettle();
      expect(calls.map((e) => e.method), [
        'updateDownload',
        'updateInstall',
        'updateCancel',
      ]);
      expect(by('update-sheet'), findsNothing);
      expect(by('about-update'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'verification and connection failures remain retryable in large text',
    (t) async {
      await open(t, narrow: true);
      for (final (code, message) in [
        ('updateVerify', '校验失败'),
        ('updateStorage', '存储空间不足'),
        ('updateNetwork', '检查网络'),
        ('busy', '正在进行'),
      ]) {
        download = () async => throw PlatformException(code: code);
        await hit(t, by('update-download'));
        expect(find.textContaining(message), findsOneWidget);
        expect(by('update-install'), findsNothing);
        expect(by('update-github'), findsOneWidget);
      }
      download = () async => true;
      await hit(t, by('update-download'));
      install = () async => throw PlatformException(code: 'updateInstall');
      await hit(t, by('update-install'));
      expect(find.textContaining('系统安装器'), findsOneWidget);
      install = () async => throw PlatformException(code: 'updateMismatch');
      await hit(t, by('update-install'));
      expect(by('update-install'), findsNothing);
      expect(find.textContaining('不匹配'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
