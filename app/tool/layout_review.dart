// Run with flutter test tool/layout_review.dart. Only the synthetic showcase
// is mounted. There is no device library, credential, or network transport.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart' show sampleDay, setBookDay;
import 'package:ledger/main.dart' show BrandCache, Ledger, Overview, device;
import 'package:ledger/storage.dart' show Library;
import 'package:material_ui/material_ui.dart';

const _english = bool.fromEnvironment('LEDGER_REVIEW_ENGLISH');
const _private = bool.fromEnvironment('LEDGER_REVIEW_HIDDEN');
const _font = String.fromEnvironment('LEDGER_REVIEW_FONT');
const _redmi = bool.fromEnvironment('LEDGER_REVIEW_REDMI');
const _reviewAll = bool.fromEnvironment('LEDGER_REVIEW_ALL');
const _output =
    'build/layout-review/${_english ? "en" : "zh"}-${_private ? "hidden" : "visible"}${_redmi ? "-redmi" : ""}';

// 1280 × 2772 panel at 520 dpi. Run the same routes at both brightnesses.
const profiles = _redmi
    ? [
        (1280 / 3.25, 2772 / 3.25, 1.0, true),
        (1280 / 3.25, 2772 / 3.25, 1.0, false),
      ]
    : [
        (360.0, 780.0, 1.0, true),
        (390.0, 844.0, 1.0, false),
        (320.0, 660.0, 1.35, true),
        (360.0, 760.0, 1.7, false),
        (411.0, 891.0, 1.15, true),
        (600.0, 940.0, 1.45, true),
        (340.0, 580.0, 1.15, false),
        (370.0, 810.0, 2.0, true),
      ];
const pages = [
  '首次启动',
  '按住说话',
  '预算明细',
  '账单缺口',
  '小票',
  '概览',
  '日历',
  '报告',
  '钱包',
  '搜索',
  '记支出',
  '记收入',
  '转账',
  '随手记',
  '游戏充值',
  '加账单',
  '欠款借出',
  '添加账户',
  '周期账单',
  '欠款',
  '别人欠我',
  '问助手',
  '全部流水',
  '每月预算',
  '分类预算',
  '每周预算',
  '分类',
  '账户管理',
  '数据与备份',
  '汇率与币价',
  '账单提醒',
  '桌面组件',
  '长按直达',
  '支付通知记账',
  '常用商家',
  '语音整理',
  '待设置项',
  '电脑助手',
  '联网',
  '应用锁',
  '语言',
  '助手设置',
  '外观',
  '界面布置',
  '记账设置',
  '版本与来源',
  '全部设置',
  '使用引导',
];

// Use the same icon families as the app. The reviewer supplies a local CJK
// font for screenshots. Without one, the tests still check navigation.
var _loaded = false;
Future<void> _loadFonts(WidgetTester tester) async {
  if (_loaded || _font.isEmpty) return;
  await tester.runAsync(() async {
    final data = File(_font).readAsBytesSync().buffer.asByteData();
    for (final name in ['Roboto', 'Ahem', 'sans-serif']) {
      await (FontLoader(name)..addFont(Future.value(data))).load();
    }
    final fonts =
        jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
    for (final family in fonts) {
      final loader = FontLoader(family['family'] as String);
      for (final face in family['fonts'] as List) {
        loader.addFont(rootBundle.load(face['asset'] as String));
      }
      await loader.load();
    }
    _loaded = true;
  });
}

Future<void> _inspect(WidgetTester tester, String path) async {
  expect(tester.takeException(), isNull, reason: path);
  if (_font.isEmpty) return;
  final layer = tester.binding.renderViews.single.debugLayer! as OffsetLayer;
  await tester.runAsync(() async {
    final image = await layer.toImage(
      Offset.zero & tester.view.physicalSize,
      pixelRatio: _redmi ? 3.25 : 1,
    );
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final target = File('$_output/$path.png');
      await target.parent.create(recursive: true);
      await target.writeAsBytes(data!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

void main() {
  setUp(() => setBookDay(sampleDay));
  final count = _reviewAll ? profiles.length : 2;
  for (var i = 0; i < count; i++) {
    final profile = i;
    final (width, height, scale, dark) = profiles[profile];
    for (final page in pages) {
      testWidgets('$i $page', (t) async {
        final recording = Completer<String?>();
        final messenger = t.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          device,
          (c) async => switch (c.method) {
            'holdDictation' => recording.future,
            'serviceToken' => false,
            'semanticReady' => false,
            'lockDelay' => -1,
            'reminders' => {
              'granted': false,
              'requestable': true,
              'restricted': false,
            },
            _ => null,
          },
        );
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = Size(width, height);
        t.view.padding = const FakeViewPadding(top: 32, bottom: 18);
        t.platformDispatcher.textScaleFactorTestValue = scale;
        t.platformDispatcher.platformBrightnessTestValue = dark
            ? Brightness.dark
            : Brightness.light;
        addTearDown(() {
          t.view.reset();
          t.platformDispatcher.clearAllTestValues();
          messenger.setMockMethodCallHandler(device, null);
        });
        final shadows = debugDisableShadows;
        debugDisableShadows = false;
        addTearDown(() => debugDisableShadows = shadows);
        await _loadFonts(t);
        Library? fresh;
        if (page == '首次启动') {
          final root = (await t.runAsync(
            () => Directory.systemTemp.createTemp('ledger-setup-preview-'),
          ))!;
          addTearDown(() => root.delete(recursive: true));
          fresh = Library(root, clock: () => sampleDay);
          await t.runAsync(fresh.open);
        }
        await t.pumpWidget(Ledger(key: UniqueKey(), planG: false));
        await t.pumpAndSettle();
        if (_english) {
          final dynamic app = t.state(find.byType(Ledger));
          app.chooseLocale('en');
          await t.pumpAndSettle();
        }
        if (fresh != null) {
          // Desktop tests lack Android's on-device icon service. Supply
          // a closed, in-memory boundary while retaining the app themes.
          final base = t.widget<MaterialApp>(find.byType(MaterialApp));
          final cache = BrandCache(
            fresh.preferences,
            () async => null,
            () async => false,
          );
          addTearDown(cache.dispose);
          await t.pumpWidget(
            MaterialApp(
              theme: base.theme,
              darkTheme: base.darkTheme,
              locale: base.locale,
              supportedLocales: base.supportedLocales,
              localizationsDelegates: base.localizationsDelegates,
              debugShowCheckedModeBanner: false,
              builder: base.builder,
              home: Overview(
                library: fresh,
                brands: cache,
                classic: true,
                mode: ThemeMode.system,
                changeMode: (_) {},
                restart: () {},
              ),
            ),
          );
          await t.pumpAndSettle();
        }
        Finder key(String name) => find.byKey(Key(name));
        Future<void> hit(String name) async {
          final f = key(name);
          if (f.evaluate().isEmpty && name.startsWith('action-')) {
            final list = find
                .descendant(
                  of: find.byType(CustomScrollView).last,
                  matching: find.byType(Scrollable),
                )
                .first;
            await t.scrollUntilVisible(
              f,
              300,
              scrollable: list,
              maxScrolls: 80,
            );
            await t.pumpAndSettle();
          }
          expect(f, findsOneWidget, reason: name);
          if (f.hitTestable().evaluate().isEmpty) {
            await Scrollable.ensureVisible(t.element(f), alignment: .5);
            await t.pumpAndSettle();
          }
          await t.tap(f);
          await t.pumpAndSettle();
        }

        Future<void> inspect(String section) =>
            _inspect(t, '$profile/$page-$section');
        if (_private && fresh == null) {
          final dynamic owner = t.state(find.byType(Overview));
          owner.change(() => owner.hidden = true);
          await t.pumpAndSettle();
        }
        if (page == '首次启动') {
          await inspect('first');
          await hit('welcome-next');
          await inspect('network');
          expect(key('net-recommend').hitTestable(), findsOneWidget);
          await t.pumpWidget(const SizedBox());
          return;
        }
        if (page == '账单缺口') {
          await hit('drawer-grip');
          await hit('indicator-1');
          expect(key('gap-forecast-Plasma 卡'), findsOneWidget);
          await inspect('first');
          await hit('gap-forecast-Plasma 卡');
          await inspect('projection');
          return;
        }
        if (page == '预算明细') {
          await hit('drawer-grip');
          await hit('summary-budget');
          expect(key('budget-detail'), findsOneWidget);
          await inspect('first');
          if (!_private) {
            await hit('budget-day');
            await inspect('day');
            Navigator.of(t.element(find.byType(BottomSheet).last)).pop();
            await t.pumpAndSettle();
          }
          await hit('budget-group-0');
          await inspect('group');
          return;
        }
        if (page == '按住说话') {
          final dynamic owner = t.state(find.byType(Overview));
          final origin = t.getCenter(key('tab-2'));
          final grip = await t.startGesture(origin);
          await t.pump(const Duration(milliseconds: 420));
          await t.pump();
          owner.speechProgress.value = '地铁三块，咖啡十二块五';
          for (var i = 0; i < 6; i++) {
            owner.heldVoice.level(i.isEven ? .32 : .7);
            await t.pump();
            for (var frame = 0; frame < 4; frame++) {
              await t.pump(const Duration(milliseconds: 13));
            }
          }
          expect(key('hold-voice'), findsOneWidget);
          final dynamic wave = t.widget<CustomPaint>(key('hold-wave')).painter;
          expect(wave.heightAt(0), greaterThan(18));
          await inspect('first');
          await grip.moveTo(origin + const Offset(0, -108));
          await t.pump();
          await t.pump(const Duration(milliseconds: 240));
          await inspect('cancel');
          await grip.up();
          recording.complete(null);
          await t.pumpAndSettle();
          expect(key('hold-voice'), findsNothing);
          return;
        }
        if (page == '使用引导') {
          await hit('dock-search');
          await hit('action-全部设置');
          await hit('replay-tour');
          await inspect('first');
          for (final stage in [
            'ruler',
            'voice',
            'calendar',
            'graph',
            'wallet',
            'assistant',
          ]) {
            await hit('guide-next');
            expect(key('try-$stage'), findsOneWidget, reason: stage);
            await inspect(stage);
          }
          await hit('guide-close');
          expect(key('practice-bubble'), findsNothing);
          return;
        }
        if (page == '小票') {
        } else if (page == '概览') {
          await hit('drawer-grip');
        } else if (const ['日历', '报告', '钱包'].contains(page)) {
          await hit('tab-${const {"日历": 1, "报告": 3, "钱包": 4}[page]}');
        } else {
          await hit('dock-search');
          if (page != '搜索') {
            await t.enterText(key('global-query'), page);
            await t.pumpAndSettle();
            await hit('action-$page');
          }
        }
        await inspect('first');
        Future<void> pop() async {
          t.state<NavigatorState>(find.byType(Navigator).last).pop();
          await t.pumpAndSettle();
        }

        if (page == '钱包') {
          await t.tapAt(t.getTopLeft(key('bank-2')) + const Offset(60, 35));
          await t.pumpAndSettle();
          await inspect('active');
          final chart = key('forecast');
          if (chart.evaluate().isNotEmpty) {
            await Scrollable.ensureVisible(t.element(chart), alignment: .45);
            await t.pumpAndSettle();
            await inspect('forecast');
            await hit('forecast');
            await inspect('outlook');
          }
          return;
        }
        if (page == '小票') {
          final dynamic owner = t.state(find.byType(Overview));
          owner.change(
            () => owner.book.draft = <String, dynamic>{
              'amount': '12+3',
              'title': '午餐',
              'category': 'food',
            },
          );
          await t.pumpAndSettle();
          expect(key('draft-ticket').hitTestable(), findsOneWidget);
          await inspect('draft');
          final drag = await t.startGesture(t.getCenter(key('draft-ticket')));
          await drag.moveBy(const Offset(-82, 36));
          await t.pump(const Duration(milliseconds: 130));
          await inspect('drag');
          await drag.cancel();
          await t.pumpAndSettle();
          await hit('drawer-grip');
          expect(key('draft-ticket').hitTestable(), findsOneWidget);
          await inspect('folded');
          await hit('draft-ticket');
          await inspect('resume');
          await hit('entry-date');
          await inspect('dates');
          await hit('date-keypad');
          await inspect('keys');
          await hit('date-keypad');
          await hit('entry-plan');
          await inspect('schedule');
          await hit('date-repeat-weekly');
          await inspect('weekly');
          return;
        }
        if (page == '概览') {
          await hit('summary-budget');
          await hit('budget-adjust');
          await inspect('budget');
          await pop();
          final dynamic owner = t.state(find.byType(Overview));
          owner.mutate(() {
            owner.book.budget = 2000000;
          });
          await t.pumpAndSettle();
          await inspect('left');
          owner.mutate(() {
            owner.book.budget = 0;
          });
          await t.pumpAndSettle();
          await inspect('unset');
          return;
        }
        if (page == '日历') {
          await hit('calendar-legend');
          await inspect('key');
          await pop();
        }
        if (page == '账户管理') {
          await hit('manage-account-招商银行');
          await inspect('actions');
          await hit('account-edit-details');
          await inspect('edit');
          await hit('card-bank');
          await inspect('bank');
          await pop();
          for (final shelf in ['card-type', 'card-icons', 'card-styles']) {
            final name = '$shelf-toggle';
            if (key(name).evaluate().isEmpty) continue;
            await hit(name);
            await inspect(shelf);
            await hit(name);
          }
          await hit('card-network');
          await inspect('network');
          await pop();
          await hit('card-preview');
          await inspect('film');
          return;
        }
        if (page == '周期账单') {
          final bill = find
              .byWidgetPredicate(
                (w) =>
                    w.key is ValueKey<String> &&
                    (w.key! as ValueKey<String>).value.startsWith('bill-row-'),
              )
              .first;
          await t.tap(bill);
          await t.pumpAndSettle();
          await inspect('detail');
          await hit('bill-edit');
          await inspect('editor');
        }
        if (page == '随手记') {
          await hit('quick-manage');
          await inspect('manage');
          final item = find
              .byWidgetPredicate(
                (w) =>
                    w.key is ValueKey<String> &&
                    (w.key! as ValueKey<String>).value.startsWith(
                      'quick-edit-',
                    ),
              )
              .first;
          await t.tap(item);
          await t.pumpAndSettle();
          await inspect('edit');
          await hit('quick-amount');
          await inspect('amount');
          await pop();
        }
        if (key('page-help').evaluate().length == 1) {
          await hit('page-help');
          await inspect('help');
          t.state<NavigatorState>(find.byType(Navigator).last).pop();
          await t.pumpAndSettle();
        }
        if (_font.isNotEmpty &&
            !const [
              '小票',
              '日历',
              '应用锁',
              '语言',
              '语音整理',
              '长按直达',
              '每周预算',
              '每月预算',
              '问助手',
              '欠款借出',
            ].contains(page)) {
          final scrollables = find.byType(Scrollable).hitTestable();
          for (final e in scrollables.evaluate().toList().reversed) {
            if (!e.mounted) continue;
            final state = (e as StatefulElement).state as ScrollableState;
            if (!state.position.hasContentDimensions ||
                state.position.axis != Axis.vertical ||
                state.position.maxScrollExtent <= 16 ||
                state.position.maxScrollExtent > 15000) {
              continue;
            }
            final pos = state.position;
            final n = (pos.maxScrollExtent / (pos.viewportDimension * .8))
                .ceil()
                .clamp(1, 4);
            for (int shift = 1; shift <= n; shift++) {
              if (!state.mounted || !pos.hasPixels) break;
              pos.jumpTo(shift / n * pos.maxScrollExtent);
              await t.pumpAndSettle();
              await inspect('part$shift');
            }
            break;
          }
        }
      }, timeout: const Timeout(Duration(seconds: 60)));
    }
  }
}
