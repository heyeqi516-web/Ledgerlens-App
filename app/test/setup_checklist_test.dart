import 'dart:io';

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart'
    show BrandCache, Overview, ledgerLocales, device;
import 'package:ledger/services.dart';
import 'package:ledger/storage.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'bills_test.dart' show by, hit, pop;

Future<void> mount(
  WidgetTester t,
  LedgerBook book,
  Json prefs, {
  bool narrow = false,
  bool english = false,
  Library? library,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = narrow ? const Size(320, 650) : const Size(380, 810);
  t.platformDispatcher.textScaleFactorTestValue = narrow ? 1.5 : 1;
  final cache = BrandCache(prefs, () async => null, () async => false);
  addTearDown(() {
    cache.dispose();
    t.view.reset();
    t.platformDispatcher.clearAllTestValues();
  });
  await t.pumpWidget(
    MaterialApp(
      locale: english ? const Locale('en') : ledgerLocales.first,
      supportedLocales: ledgerLocales,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      key: UniqueKey(),
      theme: narrow ? ThemeData.dark() : ThemeData.light(),
      home: Overview(
        library: library,
        memoryBook: book,
        memoryPrefs: prefs,
        brands: cache,
        classic: true,
        restart: () {},
        mode: ThemeMode.system,
        changeMode: (_) {},
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> openHiddenChecklist(WidgetTester t) async {
  expect(by('setup-settings'), findsNothing);
  expect(by('setup-count'), findsNothing);
  await pop(t);
  await t.enterText(by('global-query'), '待设置项');
  await t.pumpAndSettle();
  await hit(t, by('action-待设置项'));
}

Future<void> _openSettings(WidgetTester t) async {
  await hit(t, by('dock-search'));
  // The last grid of shortcuts may not be built yet on a narrow screen.
  await t.enterText(by('global-query'), '全部设置');
  await t.pumpAndSettle();
  await hit(t, by('action-全部设置'));
}

// Include defaults, including disabled preferences. A false choice is still a choice.
const groups = {
  'ledger': ['budget', 'week', 'month', 'accounts', 'caps'],
  'display': ['theme', 'style', 'layout', 'pool', 'language', 'widgets'],
  'assistant': ['api', 'voice', 'receipt', 'computer'],
  'shortcuts': [
    'categories',
    'merchants',
    'templates',
    'plus',
    'search',
    'payments',
  ],
  'bills': ['plans', 'posting', 'reminders', 'insights'],
  'services': ['network', 'brands', 'rates'],
  'privacy': ['lock', 'hidden', 'film', 'backup'],
  'feedback': ['haptics', 'reduced'],
};
Json onlyPending(Set<String> tasks) => {
  'summaryFirst': true,
  for (final id in groups.values.expand((g) => g))
    if (!tasks.contains(id)) 'setup.skip.$id': true,
};

Future<void> reveal(WidgetTester t, String group) async {
  if (by('setup-group-$group').evaluate().isNotEmpty &&
      !groups[group]!.any((id) => by('setup-$id').evaluate().isNotEmpty)) {
    await hit(t, by('setup-group-$group'));
  }
}

Future<void> restoreTask(WidgetTester t, String task) async {
  final row = by('setup-restore-$task');
  if (row.evaluate().isEmpty) await hit(t, by('setup-group-dismissed'));
  await hit(t, row);
  expect(row, findsNothing);
}

void checked(String id) {
  final row = by('setup-$id');
  expect(row, findsOneWidget, reason: id);
  final mark = find.descendant(of: row, matching: by('setup-checked-$id'));
  expect(mark, findsOneWidget, reason: id);
  expect(
    find.descendant(of: mark, matching: find.byIcon(Icons.check_rounded)),
    findsOneWidget,
    reason: id,
  );
  expect(by('setup-skip-$id'), findsNothing, reason: id);
}

void remaining(String group, int count) {
  final pending = groups[group]!.where(
    (id) =>
        by('setup-$id').evaluate().isNotEmpty &&
        by('setup-checked-$id').evaluate().isEmpty,
  );
  expect(pending, hasLength(count), reason: group);
  expect(by('setup-ignore-$group'), findsOneWidget);
  final badge = by('setup-remaining-$group');
  expect(badge, findsOneWidget);
  expect(
    find.descendant(of: badge, matching: find.text('$count'), matchRoot: true),
    findsOneWidget,
    reason: group,
  );
  expect(by('setup-done-$group'), findsNothing);
}

void _completedGroup(String group) {
  expect(by('setup-group-$group'), findsOneWidget);
  expect(by('setup-remaining-$group'), findsNothing);
  expect(by('setup-ignore-$group'), findsNothing);
  expect(by('setup-done-$group'), findsOneWidget);
}

void main() {
  setUp(() {
    setBookDay(sampleDay);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(device, (call) async {
      if (call.method == 'serviceToken' || call.method == 'semanticReady') {
        return false;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(device, null));
  });

  testWidgets('open each optional route without enrolling in any service', (
    t,
  ) async {
    final prefs = <String, dynamic>{};
    await mount(t, LedgerBook.blank(), prefs);
    await _openSettings(t);
    await hit(t, by('setup-settings'));
    for (final group in groups.entries) {
      await reveal(t, group.key);
      for (final id in group.value) {
        // Inline switches are exercised separately.
        if (const {
          'pool',
          'hidden',
          'film',
          'haptics',
          'reduced',
        }.contains(id)) {
          continue;
        }
        await hit(t, by('setup-$id'));
        expect(
          by('setup-group-${group.key}').hitTestable(),
          findsNothing,
          reason: id,
        );
        await pop(t);
        checked(id);
        expect(t.takeException(), isNull, reason: id);
      }
      if (by('setup-group-${group.key}').evaluate().isNotEmpty) {
        await hit(t, by('setup-group-${group.key}'));
      }
    }
    expect(Online.values.any((s) => prefs[s.key] == true), isFalse);
    expect(prefs['speechCleanup'], isNull);
    expect(prefs['bill.enabled'], isNull);
    expect(prefs['respondOnline'], isNot(true));
  });

  testWidgets('review keeps the row, counts it once and clears it on reentry', (
    t,
  ) async {
    final prefs = onlyPending({'theme', 'style'});
    final book = LedgerBook.blank();
    await mount(t, book, prefs);
    await _openSettings(t);
    final badge = by('setup-count');
    expect(
      find.descendant(of: badge, matching: find.text('2')),
      findsOneWidget,
    );
    await hit(t, by('setup-settings'));
    expect(by('setup-group-ledger'), findsNothing);
    final ignore = by('setup-ignore-display');
    expect(find.text('忽略'), findsOneWidget);
    expect(by('setup-skip-theme'), findsNothing);
    expect(by('setup-skip-style'), findsNothing);
    remaining('display', 2);
    expect(
      find.descendant(of: ignore, matching: find.text('忽略')),
      findsOneWidget,
    );
    expect(
      t.getTopLeft(ignore).dx,
      greaterThan(t.getTopRight(find.text('外观与显示')).dx),
    );
    expect(
      t.getCenter(ignore).dy,
      closeTo(t.getCenter(find.text('外观与显示')).dy, 2),
    );
    final before = t.getCenter(by('setup-theme')).dy;
    await hit(t, by('setup-theme'));
    await pop(t);
    checked('theme');
    remaining('display', 1);
    expect(t.getCenter(by('setup-theme')).dy, closeTo(before, 1));
    expect(by('setup-style'), findsOneWidget);
    expect(by('setup-checked-style'), findsNothing);
    await hit(t, by('setup-theme'));
    await pop(t);
    checked('theme');
    remaining('display', 1);
    expect(prefs.containsKey('theme'), isFalse);
    expect(prefs.containsKey('dock'), isFalse);
    await pop(t);
    expect(
      find.descendant(of: badge, matching: find.text('1')),
      findsOneWidget,
    );
    await hit(t, by('setup-settings'));
    expect(by('setup-theme'), findsNothing);
    remaining('display', 1);
    await hit(t, by('setup-style'));
    await pop(t);
    checked('style');
    _completedGroup('display');
    expect(find.text('清单已完成'), findsOneWidget);
    await pop(t);
    expect(by('setup-settings'), findsNothing);
    await pop(t);
    expect(by('setup-list'), findsNothing);
    expect(prefs.containsKey('dock'), isFalse);
    await mount(t, book, Map<String, dynamic>.of(prefs));
    expect(by('setup-list'), findsNothing);
    await _openSettings(t);
    await openHiddenChecklist(t);
    await restoreTask(t, 'theme');
    expect(by('setup-theme'), findsOneWidget);
    expect(by('setup-style'), findsNothing);
    await pop(t);
    expect(by('setup-list'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('real choices stick, skipping a switch never flips it', (
    t,
  ) async {
    final prefs = <String, dynamic>{'summaryFirst': true};
    final book = LedgerBook.blank();
    await mount(t, book, prefs);
    await hit(t, by('setup-list'));
    final top = t.getTopLeft(by('setup-group-ledger')).dy;
    for (final id in ['snooze', 'dismiss']) {
      final button = by('setup-$id');
      expect(button.hitTestable(), findsOneWidget);
      expect(t.getSize(button).height, greaterThanOrEqualTo(48));
      expect(t.getBottomLeft(button).dy, lessThan(top));
    }
    await reveal(t, 'display');
    await hit(t, by('setup-theme'));
    await hit(t, find.text('跟随系统'));
    await pop(t);
    expect(prefs['theme'], 'system');
    await hit(t, by('setup-style'));
    await hit(t, find.text('简约'));
    await pop(t);
    expect(prefs['dock'], 0);
    await hit(t, by('setup-language'));
    await hit(t, by('locale-zh'));
    await pop(t);
    checked('theme');
    checked('style');
    checked('language');
    remaining('display', 2);
    await hit(t, by('setup-ignore-display'));
    checked('theme');
    checked('style');
    checked('language');
    _completedGroup('display');
    expect(prefs['setup.skip.pool'], isTrue);
    expect(prefs['setup.skip.widgets'], isTrue);
    for (final id in ['theme', 'style', 'language']) {
      expect(prefs['setup.skip.$id'], isNot(true));
    }
    expect(prefs['pool'], isNull);
    await reveal(t, 'privacy');
    await hit(t, by('setup-hidden'));
    expect(prefs['hidden'], true);
    checked('hidden');
    expect(prefs.containsKey('haptics'), isFalse);
    expect(prefs.containsKey('reduced'), isFalse);
    await reveal(t, 'feedback');
    remaining('feedback', 2);
    await hit(t, by('setup-haptics'));
    expect(prefs['haptics'], isFalse);
    checked('haptics');
    remaining('feedback', 1);
    expect(by('setup-checked-reduced'), findsNothing);
    await hit(t, by('setup-haptics'));
    expect(prefs['haptics'], isTrue);
    checked('haptics');
    remaining('feedback', 1);
    await reveal(t, 'assistant');
    await hit(t, by('setup-voice'));
    await hit(t, by('speech-basic'));
    await pop(t);
    expect(prefs['speechCleanup'], '');
    expect(prefs['respondOnline'], isNot(true));
    await mount(t, book, prefs);
    await hit(t, by('setup-list'));
    for (final group in ['display', 'assistant', 'privacy', 'feedback']) {
      await reveal(t, group);
    }
    for (final id in [
      'theme',
      'style',
      'layout',
      'language',
      'voice',
      'haptics',
      'hidden',
    ]) {
      expect(by('setup-$id'), findsNothing, reason: id);
      expect(by('setup-skip-$id'), findsNothing, reason: id);
    }
    expect(by('setup-api'), findsOneWidget);
    expect(by('setup-reduced'), findsOneWidget);
    expect(by('setup-group-display'), findsNothing);
    expect(by('setup-pool'), findsNothing);
    await restoreTask(t, 'pool');
    await reveal(t, 'display');
    expect(by('setup-pool'), findsOneWidget);
    expect(prefs['pool'], isNull);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'group ignore only dismisses unseen items and never starts permissions',
    (t) async {
      final calls = <String>[];
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(device, (call) async {
        if (const {
              'microphoneAccess',
              'speechInstall',
              'semanticInstall',
              'configureLock',
              'paymentSettings',
              'serviceToken',
              'pinWidget',
            }.contains(call.method) ||
            call.method == 'reminders' &&
                call.arguments['operation'] == 'request') {
          calls.add(call.method);
        }
        return null;
      });
      final prefs = onlyPending({
        'network',
        'brands',
        'rates',
        'lock',
        'hidden',
        'film',
        'haptics',
        'reduced',
      });
      final book = LedgerBook.blank();
      await mount(t, book, prefs, narrow: true);
      await hit(t, by('setup-list'));
      await hit(t, by('setup-network'));
      await pop(t);
      checked('network');
      remaining('services', 2);
      await hit(t, by('setup-ignore-services'));
      checked('network');
      expect(by('setup-brands'), findsNothing);
      expect(by('setup-rates'), findsNothing);
      _completedGroup('services');
      expect(prefs['setup.skip.hidden'], isNot(true));
      await hit(t, by('setup-ignore-privacy'));
      expect(by('setup-group-privacy'), findsNothing);
      expect(by('setup-remaining-privacy'), findsNothing);
      expect(by('setup-done-privacy'), findsNothing);
      expect(by('setup-group-feedback'), findsOneWidget);
      await hit(t, by('setup-group-dismissed'));
      expect(by('setup-restore-network'), findsNothing);
      for (final id in ['brands', 'rates', 'lock', 'hidden', 'film']) {
        expect(by('setup-restore-$id'), findsOneWidget);
        expect(prefs['setup.skip.$id'], isTrue);
      }
      expect(calls, isEmpty);
      for (final key in ['autoBrand', 'film', 'hidden', 'haptics', 'reduced']) {
        expect(prefs.containsKey(key), isFalse, reason: key);
      }
      expect(Online.values.any((s) => prefs.containsKey(s.key)), isFalse);
      await mount(t, book, Map<String, dynamic>.of(prefs));
      await hit(t, by('setup-list'));
      expect(by('setup-group-services'), findsNothing);
      expect(by('setup-group-privacy'), findsNothing);
      remaining('feedback', 2);
      await restoreTask(t, 'hidden');
      await reveal(t, 'privacy');
      remaining('privacy', 1);
      expect(by('setup-hidden'), findsOneWidget);
      expect(by('setup-checked-hidden'), findsNothing);
      expect(by('setup-film'), findsNothing);
      expect(calls, isEmpty);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'existing customizations count and a saved local API choice stays offline',
    (t) async {
      final messenger = t.binding.defaultBinaryMessenger;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(device, (call) async {
        if (call.method == 'serviceToken') {
          calls.add(call.arguments['operation']);
          return true;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(device, null));
      final book = LedgerBook.blank();
      book.categories.first.name = '自选';
      book.shops.set('food', []);
      final prefs = <String, dynamic>{
        'provider': 'deepseek',
        'respondOnline': false,
        'summaryFirst': true,
        'dock': 0,
        'speechCleanup': '',
        'film': false,
        'reduced': false,
        'haptics': true,
        'pool': false,
        'backup': false,
        'bill.enabled': false,
      };
      await mount(t, book, prefs, narrow: true, english: true);
      await hit(t, by('setup-list'));
      for (final group in groups.keys) {
        await reveal(t, group);
      }
      for (final id in [
        'categories',
        'merchants',
        'api',
        'voice',
        'style',
        'film',
        'reduced',
        'haptics',
        'pool',
        'backup',
        'reminders',
      ]) {
        expect(by('setup-$id'), findsNothing, reason: id);
        expect(by('setup-skip-$id'), findsNothing, reason: id);
      }
      expect(calls, ['exists']);
      expect(prefs['respondOnline'], false);
      expect(Online.values.any((s) => prefs[s.key] == true), false);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'pending items sit above the ledger group and disappear after the last skip',
    (t) async {
      final prefs = <String, dynamic>{'summaryFirst': true};
      await mount(t, LedgerBook.blank(), prefs, narrow: true);
      await _openSettings(t);
      final setup = by('setup-settings');
      expect(
        t.getBottomLeft(setup).dy,
        lessThan(t.getTopLeft(find.text('账本')).dy),
      );
      expect(t.getTopLeft(setup).dx, t.getTopLeft(by('book-settings')).dx);
      expect(
        find.descendant(of: setup, matching: by('setup-count')),
        findsOneWidget,
      );
      expect(by('replay-tour'), findsOneWidget);
      await hit(t, setup);
      final ledgerCount = groups['ledger']!.length;
      for (final group in groups.keys.where((g) => g != 'ledger')) {
        await hit(t, by('setup-ignore-$group'));
        expect(by('setup-group-$group'), findsNothing);
        expect(by('setup-remaining-$group'), findsNothing);
        expect(by('setup-done-$group'), findsNothing);
      }
      await pop(t);
      expect(
        find.descendant(of: setup, matching: find.text('$ledgerCount')),
        findsOneWidget,
      );
      await hit(t, setup);
      await hit(t, by('setup-ignore-ledger'));
      expect(by('setup-group-ledger'), findsNothing);
      expect(by('setup-remaining-ledger'), findsNothing);
      await pop(t);
      await openHiddenChecklist(t);
      expect(find.text('清单已完成'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'English setup keeps dates and status readable at large text scale',
    (t) async {
      await mount(
        t,
        LedgerBook.blank(),
        {'summaryFirst': true},
        english: true,
        narrow: true,
      );
      await hit(t, by('dock-search'));
      await hit(t, by('action-全部设置'));
      expect(find.text('Take a tour'), findsOneWidget);
      expect(find.text('CNY'), findsOneWidget);
      await hit(t, by('setup-settings'));
      expect(find.text('Mon'), findsOneWidget);
      expect(find.text('Day 1'), findsOneWidget);
      await hit(t, by('setup-budget'));
      expect(find.text('Weekly'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'first install asks only by tap, respects offline and does not prompt twice',
    (t) async {
      final messenger = t.binding.defaultBinaryMessenger;
      final requests = <String>[];
      messenger.setMockMethodCallHandler(device, (call) async {
        if (call.method == 'microphoneAccess') {
          requests.add(call.method);
          if (requests.length == 1) {
            throw PlatformException(code: 'speechMissing');
          }
          return requests.length > 2;
        }
        if (call.method == 'speechReady') return false;
        if (call.method == 'speechInstall') requests.add(call.method);
        if (call.method == 'reminders' &&
            call.arguments['operation'] == 'request') {
          requests.add(call.method);
          return {'granted': true};
        }
        if (call.method == 'holdDictation' || call.method == 'dictate') {
          requests.add(call.method);
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(device, null));
      final root = (await t.runAsync(
        () => Directory.systemTemp.createTemp('network-setup-'),
      ))!;
      addTearDown(() => root.delete(recursive: true));
      final lib = Library(root, clock: () => sampleDay);
      await t.runAsync(() => lib.open());
      await mount(t, lib.book, lib.preferences, narrow: true, library: lib);
      expect(by('welcome-next'), findsOneWidget);
      expect(by('net-recommend'), findsNothing);
      expect(requests, isEmpty);
      await hit(t, by('allow-mic'));
      expect(by('speech-pack-download'), findsOneWidget);
      expect(by('speech-pack-import'), findsOneWidget);
      await hit(t, by('speech-pack-later'));
      expect(requests, ['microphoneAccess']);
      expect(find.text('重试'), findsNothing);
      await hit(t, by('allow-mic'));
      expect(find.text('重试'), findsOneWidget);
      await hit(t, by('allow-mic'));
      expect(find.text('重试'), findsNothing);
      await hit(t, by('allow-notifications'));
      expect(lib.preferences['bill.enabled'], true);
      expect(requests, [
        'microphoneAccess',
        'microphoneAccess',
        'microphoneAccess',
        'reminders',
      ]);
      await hit(t, by('welcome-next'));
      expect(find.text('联网选项'), findsOneWidget);
      expect(by('net-recommend'), findsOneWidget);
      expect(by('net-speech-pack'), findsNothing);
      await hit(t, by('net-brands'));
      await hit(t, by('net-updates'));
      expect(lib.preferences['autoBrand'], isNull);
      expect(lib.preferences[Online.updates.key], isNull);
      await hit(t, by('net-offline'));
      expect(by('try-ticket'), findsOneWidget);
      expect(by('deck'), findsOneWidget);
      await hit(t, by('guide-close'));
      expect(by('try-ticket'), findsNothing);
      await t.pumpWidget(const SizedBox());
      var flushed = false;
      lib.flush().then((_) => flushed = true);
      for (int i = 0; i < 100 && !flushed; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await t.pump(const Duration(milliseconds: 24));
      }
      expect(flushed, isTrue);
      final next = Library(root, clock: () => sampleDay);
      await t.runAsync(() => next.open());
      expect(next.preferences['setup.network.seen'], true);
      expect(next.preferences['autoBrand'], isNull);
      expect(Online.values.any((s) => next.preferences[s.key] == true), false);
      await mount(t, next.book, next.preferences, library: next);
      expect(by('welcome-next'), findsNothing);
      expect(by('try-ticket'), findsNothing);
      expect(by('net-save'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'network, search and setup share the optional speech pack manager',
    (t) async {
      var installed = false;
      final changes = <String>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(device, (
        call,
      ) async {
        switch (call.method) {
          case 'speechReady':
            return installed;
          case 'speechInstall':
            changes.add(call.arguments as String);
            return installed = true;
          case 'microphoneAccess':
          case 'speechRemove':
          case 'semanticInstall':
          case 'pickSemantic':
            changes.add(call.method);
            return false;
          case 'semanticReady':
          case 'serviceToken':
            return false;
          default:
            return null;
        }
      });
      final prefs = onlyPending({'voice'});
      await mount(t, LedgerBook.blank(), prefs, narrow: true);
      await hit(t, by('dock-search'));
      await t.enterText(by('global-query'), '语音包');
      await t.pumpAndSettle();
      await hit(t, by('action-语音识别包'));
      expect(by('speech-pack-import'), findsOneWidget);
      await hit(t, by('speech-pack-later'));
      await hit(t, by('setup-list'));
      await hit(t, by('setup-voice'));
      await hit(t, by('speech-pack'));
      expect(by('speech-pack-download'), findsOneWidget);
      await hit(t, by('speech-pack-later'));
      await pop(t);
      await pop(t);
      await hit(t, by('dock-search'));
      await t.enterText(by('global-query'), '联网');
      await t.pumpAndSettle();
      await hit(t, by('action-联网'));
      Finder value(String text) =>
          find.descendant(of: by('net-speech-pack'), matching: find.text(text));
      expect(value('下载或导入'), findsOneWidget);
      await hit(t, by('net-speech-pack'));
      expect(changes, isEmpty);
      await hit(t, by('speech-pack-import'));
      expect(value('已安装'), findsOneWidget);
      await hit(t, by('net-speech-pack'));
      expect(by('speech-pack-remove'), findsOneWidget);
      expect(changes, ['import']);
      expect(prefs['speechCleanup'], isNull);
      expect(Online.values.any((s) => prefs[s.key] == true), isFalse);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'review preserves earlier manual checks and Wi-Fi settings and retires a stale repository',
    (t) async {
      final prefs = <String, dynamic>{
        'summaryFirst': true,
        'autoBrand': true,
        'brandWifi': false,
        Online.updates.key: true,
        'updatesAuto': false,
        'releaseRepo': 'example/alternate',
        Online.coins.key: true,
        'ratesAuto': true,
      };
      await mount(t, LedgerBook.showcase(), prefs);
      expect(by('net-save'), findsNothing);
      await _openSettings(t);
      await hit(t, by('setup-settings'));
      expect(by('setup-group-ledger'), findsNothing);
      expect(by('setup-group-services'), findsNothing);
      await pop(t);
      await pop(t);
      await t.enterText(by('global-query'), '联网');
      await t.pumpAndSettle();
      await hit(t, by('action-联网'));
      await hit(t, by('net-icons'));
      await hit(t, by('net-icons'));
      expect(prefs[Online.updates.key], true);
      expect(prefs['updatesAuto'], false);
      expect(prefs['releaseRepo'], projectReleaseRepo);
      expect(prefs['autoBrand'], true);
      expect(prefs['brandWifi'], false);
      expect(prefs['ratesAuto'], true);
      expect(prefs[Online.coins.key], true);
      expect(prefs[Online.chat.key], isNot(true));
    },
  );

  testWidgets(
    'one checklist sheet saves Wi-Fi, updates and quotes independently from AI and search',
    (t) async {
      final prefs = <String, dynamic>{'summaryFirst': true};
      await mount(t, LedgerBook.blank(), prefs, narrow: true);
      await hit(t, by('setup-list'));
      await reveal(t, 'services');
      await hit(t, by('setup-network'));
      await hit(t, by('net-brands'));
      await hit(t, by('net-wifi'));
      await hit(t, by('net-updates'));
      await pop(t);
      expect(prefs['brandWifi'], isNull);
      expect(prefs['updatesAuto'], isNull);
      checked('network');
      remaining('services', 2);
      await hit(t, by('setup-network'));
      for (final key in ['brands', 'updates', 'fiat']) {
        await hit(t, by('net-$key'));
      }
      expect(prefs.containsKey('autoBrand'), false);
      expect(prefs.containsKey(Online.fiat.key), false);
      await hit(t, by('net-save'));
      expect(prefs['autoBrand'], true);
      expect(prefs['brandWifi'], true);
      expect(prefs['updatesAuto'], true);
      expect(prefs[Online.updates.key], true);
      expect(prefs['ratesAuto'], true);
      expect(prefs[Online.fiat.key], true);
      for (final s in [Online.chat, Online.icons, Online.coins]) {
        expect(prefs[s.key], isNot(true));
      }
      for (final id in ['network', 'brands', 'rates']) {
        checked(id);
      }
      _completedGroup('services');
      await pop(t);
      await hit(t, by('setup-list'));
      expect(by('setup-group-services'), findsNothing);
      expect(prefs['brandWifi'], true);
      expect(prefs['updatesAuto'], true);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'recommended network choices are explicit, optional access stays off',
    (t) async {
      final prefs = <String, dynamic>{'summaryFirst': true};
      await mount(t, LedgerBook.blank(), prefs, narrow: true);
      await hit(t, by('setup-list'));
      await reveal(t, 'services');
      await hit(t, by('setup-network'));
      Semantics state(String name) => t.widget<Semantics>(
        find
            .descendant(of: by('net-$name'), matching: find.byType(Semantics))
            .first,
      );
      expect(state('wifi').properties.enabled, false);
      expect(state('refresh').properties.enabled, false);
      await hit(t, by('net-brands'));
      expect(state('wifi').properties.enabled, true);
      expect(state('wifi').properties.toggled, true);
      await hit(t, by('net-fiat'));
      expect(state('refresh').properties.toggled, true);
      await hit(t, by('net-refresh'));
      await hit(t, by('net-fiat'));
      await hit(t, by('net-fiat'));
      expect(state('refresh').properties.toggled, false);
      expect(prefs['ratesAuto'], isNull);
      await hit(t, by('net-recommend'));
      expect(by('net-save'), findsNothing);
      for (final k in [
        'autoBrand',
        'brandWifi',
        'updatesAuto',
        'ratesAuto',
        Online.fiat.key,
        Online.updates.key,
        Online.icons.key,
      ]) {
        expect(prefs[k], true, reason: k);
      }
      expect(prefs[Online.coins.key], isNot(true));
      expect(prefs[Online.chat.key], isNot(true));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'budget and period only commit together, default days count as confirmed',
    (t) async {
      final book = LedgerBook.blank();
      final prefs = <String, dynamic>{'summaryFirst': true};
      await mount(t, book, prefs);
      expect(find.text('待设置项'), findsOneWidget);
      expect(by('setup-dot'), findsOneWidget);
      expect(by('setup-next'), findsNothing);
      expect(by('setup-more'), findsNothing);
      expect(find.text('预算与周期'), findsNothing);
      expect(by('setup-count'), findsNothing);
      await hit(t, by('setup-list'));
      await hit(t, by('setup-budget'));
      await hit(
        t,
        find.descendant(of: by('amount-mode'), matching: find.text('每周预算')),
      );
      await pop(t);
      expect(prefs['budget.focus'], isNull);
      checked('budget');
      expect(book.weekBudget, 0);
      await hit(t, by('setup-budget'));
      await hit(
        t,
        find.descendant(of: by('amount-mode'), matching: find.text('每周预算')),
      );
      await hit(t, by('amount-8'));
      await hit(t, by('amount-0'));
      await hit(t, find.text('完成'));
      expect(prefs['budget.focus'], 'week');
      expect((book.weekBudget, book.budget), (8000, 0));
      await hit(t, by('setup-week'));
      await hit(t, by('week-origin-1'));
      await hit(t, by('setup-month'));
      await hit(t, by('month-origin-1'));
      expect((book.weekStart, book.statementDay), (1, 1));
      expect(book.records, isEmpty);
      expect(book.plans, isEmpty);
      await mount(t, book, prefs);
      await hit(t, by('setup-list'));
      for (final id in ['budget', 'week', 'month']) {
        expect(by('setup-$id'), findsNothing);
        expect(by('setup-skip-$id'), findsNothing);
      }
    },
  );

  testWidgets(
    'existing decisions, skip, restore and global controls stay offline on narrow screens',
    (t) async {
      final book = LedgerBook.blank()
        ..budget = 150000
        ..weekStart = 7
        ..statementDay = 23;
      final prefs = onlyPending({
        'budget',
        'week',
        'month',
        'plans',
        'network',
        'brands',
        'rates',
      })..['brandAsked'] = true;
      await mount(t, book, prefs, narrow: true);
      await hit(t, by('setup-list'));
      await reveal(t, 'ledger');
      await reveal(t, 'services');
      expect(by('setup-brands'), findsNothing);
      expect(by('setup-group-ledger'), findsNothing);
      for (final group in ['bills', 'services']) {
        await hit(t, by('setup-ignore-$group'));
        expect(by('setup-group-$group'), findsNothing);
      }
      expect(find.text('清单已完成'), findsOneWidget);
      await restoreTask(t, 'network');
      await hit(t, find.text('不再提醒'));
      await pop(t);
      expect(by('setup-list'), findsNothing);
      await mount(t, book, prefs, narrow: true);
      expect(by('setup-list'), findsNothing);
      await _openSettings(t);
      await openHiddenChecklist(t);
      await hit(t, find.text('恢复提醒'));
      expect(prefs['setup.resume'], 0);
      await pop(t);
      expect(by('setup-list'), findsOneWidget);
      expect(Online.values.any((s) => prefs.containsKey(s.key)), isFalse);
      expect(prefs.containsKey('autoBrand'), isFalse);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'dismissal survives a preferences save and restart, expiration restores only pending tasks',
    (t) async {
      final book = LedgerBook.blank();
      final prefs = <String, dynamic>{'summaryFirst': true};
      await mount(t, book, prefs);
      await hit(t, by('setup-list'));
      await hit(t, by('setup-ignore-ledger'));
      expect(prefs['setup.skip.budget'], isTrue);
      await hit(t, find.text('7 天后提醒'));
      expect(by('setup-resume'), findsOneWidget);
      await pop(t);
      expect(by('setup-list'), findsNothing);
      final loaded = await t.runAsync(() async {
        final dir = await Directory.systemTemp.createTemp('setup_test');
        try {
          final lib = Library(dir, clock: () => sampleDay);
          await lib.open(target: false);
          lib.preferences.addAll(prefs);
          expect(await lib.save(), isTrue);
          final again = Library(dir, clock: () => sampleDay);
          await again.open();
          return again;
        } finally {
          await dir.delete(recursive: true);
        }
      });
      expect(loaded!.book.demo, isFalse);
      final data = loaded.preferences;
      expect(
        DateTime.fromMillisecondsSinceEpoch(data['setup.resume'])
            .difference(DateTime.now())
            .inHours,
        inInclusiveRange(167, 168),
      );
      await mount(t, loaded.book, data);
      expect(by('setup-list'), findsNothing);
      data['setup.resume'] = DateTime.now().millisecondsSinceEpoch - 100;
      await mount(t, loaded.book, data);
      expect(by('setup-list'), findsOneWidget);
      await hit(t, by('setup-list'));
      expect(by('setup-budget'), findsNothing);
      await hit(t, by('setup-group-dismissed'));
      expect(
        find.descendant(
          of: by('setup-restore-budget'),
          matching: find.text('恢复'),
        ),
        findsOneWidget,
      );
      await mount(t, LedgerBook.showcase(), data);
      expect(by('setup-list'), findsNothing);
      expect(find.text('品牌图标未下载'), findsOneWidget);
    },
  );

  testWidgets(
    'viewed service reminders stay checked without consent or configuration',
    (t) async {
      final b = LedgerBook.blank();
      final prefs = <String, dynamic>{'summaryFirst': true};
      await mount(t, b, prefs);
      await hit(t, by('setup-list'));
      await reveal(t, 'services');
      await reveal(t, 'bills');
      for (final s in ['network', 'rates', 'plans']) {
        await hit(t, by('setup-$s'));
        await pop(t);
        checked(s);
        expect(prefs['setup.confirmed.$s'], isNot(true));
        expect(prefs['setup.skip.$s'], isTrue);
      }
      await hit(t, by('setup-brands'));
      expect(find.text('联网下载品牌图标？'), findsOneWidget);
      await hit(t, find.text('暂不开启'));
      checked('brands');
      expect(prefs['autoBrand'], isNot(true));
      expect(Online.values.any((s) => prefs[s.key] == true), isFalse);
      expect(b.plans, isEmpty);
    },
  );
}
