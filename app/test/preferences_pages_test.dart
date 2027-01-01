// Pass --dart-define=LEDGER_REVIEW_FONT=/path/to/font.ttf to also export
// settings pages at 1280 × 2772. Uses only the synthetic showcase ledger.
import 'dart:convert';
import 'dart:io';

import 'package:ledger/main.dart' show device;

import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;
import 'studio_harness.dart' show id, back, ownerOf;

const _font = String.fromEnvironment('LEDGER_REVIEW_FONT');

const _page = Size(1280 / 3.25, 2772 / 3.25);

Future<void> _fonts(WidgetTester t) async {
  if (_font.isNotEmpty) {
    final off = debugDisableShadows;
    debugDisableShadows = false;
    addTearDown(() => debugDisableShadows = off);
    await t.runAsync(() async {
      final bytes = File(_font).readAsBytesSync().buffer.asByteData();
      for (final name in ['Roboto', 'Ahem', 'sans-serif']) {
        await (FontLoader(name)..addFont(Future.value(bytes))).load();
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
    });
  }
}

Future<void> _shot(WidgetTester t, String name) async {
  expect(t.takeException(), isNull);
  if (_font.isEmpty) return;
  final layer = t.binding.renderViews.single.debugLayer! as OffsetLayer;
  final rect = Offset.zero & t.view.physicalSize;
  await t.runAsync(() async {
    for (final ratio in [1.0, 3.25]) {
      final image = await layer.toImage(rect, pixelRatio: ratio);
      try {
        final path = File(
          'build/settings-review/${ratio == 1 ? "preview/" : ""}$name.png',
        );
        await path.parent.create(recursive: true);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await path.writeAsBytes(data!.buffer.asUint8List());
      } finally {
        image.dispose();
      }
    }
  });
}

Future<void> _hit(WidgetTester t, String key) async {
  final target = id(key);
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

Future<void> _open(WidgetTester t, String query, String option) async {
  await _hit(t, 'dock-search');
  await t.enterText(id('global-query'), query);
  await t.pumpAndSettle();
  await _hit(t, 'action-$query');
  expect(id(option), findsOneWidget);
  expect(ModalRoute.of(t.element(id(option))), isA<PageRoute>());
  expect(
    find.ancestor(of: id(option), matching: find.byType(BottomSheet)),
    findsNothing,
  );
}

void _checked(WidgetTester t, String option) {
  final f = find
      .descendant(of: id(option), matching: find.byType(Semantics))
      .first;
  expect(t.widget<Semantics>(f).properties.selected, isTrue);
}

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));
  for (final narrow in [false, true]) {
    final style = narrow ? 'compact-dark' : 'light';
    testWidgets(
      'Search opens full setting pages, selections persist after back · $style',
      (t) async {
        final calls = <String>[];
        final channel =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        int delay = -1;
        channel.setMockMethodCallHandler(device, (c) async {
          calls.add(c.method);
          if (c.method == 'configureLock') return delay = c.arguments as int;
          if (c.method == 'lockDelay') return delay;
          if (c.method == 'semanticReady') return true;
          if (c.method == 'serviceToken') return false;
          return null;
        });
        addTearDown(() => channel.setMockMethodCallHandler(device, null));
        await _fonts(t);
        await boot(
          t,
          classic: true,
          night: narrow,
          size: narrow ? const Size(320, 665) : _page,
          scale: narrow ? 1.45 : 1,
        );
        final host = ownerOf(t);
        await _open(t, '语音整理', 'speech-basic');
        _checked(t, 'speech-basic');
        await _hit(t, 'speech-local');
        _checked(t, 'speech-local');
        await _hit(t, 'speech-follow');
        expect(id('speech-provider'), findsOneWidget);
        await _shot(t, '$style-speech');
        await back(t);
        expect(host.prefs['speechCleanup'], 'local-v1');
        await _open(t, '应用锁', 'lock-delay--1');
        _checked(t, 'lock-delay--1');
        await _hit(t, 'lock-delay-1');
        _checked(t, 'lock-delay-1');
        await _shot(t, '$style-lock');
        await back(t);
        expect(host.lockDelay, 1);
        expect(calls.where((v) => v == 'configureLock'), hasLength(1));
        await _open(t, '语言', 'locale-en');
        _checked(t, 'locale-zh');
        await _hit(t, 'locale-en');
        _checked(t, 'locale-en');
        expect(find.text('Language'), findsOneWidget);
        await _shot(t, '$style-language');
        await back(t);
        expect(host.prefs['language'], 'en');
        expect(t.takeException(), isNull);
      },
    );
  }
}
