// Pass --dart-define=LEDGER_REVIEW_FONT=/path/to/font.ttf to also export
// report frames at 1280 × 2772. Uses only the synthetic showcase ledger.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;
import 'studio_harness.dart' show id, hit, ownerOf;

const _font = String.fromEnvironment('LEDGER_REVIEW_FONT');
const _baseline = bool.fromEnvironment('REPORT_BASELINE');
const _page = Size(1280 / 3.25, 2772 / 3.25);

Future<void> _start(WidgetTester t, {bool dark = false}) async {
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
  await boot(t, classic: true, size: _page, night: dark);
  await hit(t, 'tab-3');
  await _frame(t, dark ? 'statement-dark' : 'statement', full: true);
  await t.drag(id('classic-summary'), const Offset(0, -442));
  await t.pumpAndSettle();
  await Scrollable.ensureVisible(
    t.element(id('classic-breakdown')),
    alignment: .28,
  );
  await t.pumpAndSettle();
}

Future<void> _frame(WidgetTester t, String label, {bool full = false}) async {
  expect(t.takeException(), isNull, reason: label);
  if (_font.isEmpty) return;
  final root = t.binding.renderViews.single.debugLayer! as OffsetLayer;
  final crop = full
      ? Offset.zero & _page
      : t.getRect(id('classic-breakdown')).inflate(4);
  await t.runAsync(() async {
    final image = await root.toImage(crop, pixelRatio: 3.25);
    try {
      final file = File(
        'build/report-motion/${_baseline ? 'before' : 'after'}/$label.png',
      );
      await file.parent.create(recursive: true);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await file.writeAsBytes(data!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));
  testWidgets('report shape visits intermediate frames in both directions', (
    t,
  ) async {
    await _start(t);
    final plot = id('classic-donut');
    final first = t.getRect(plot);
    await _frame(t, 'ring', full: true);
    await _frame(t, '00-ring');
    await t.tap(id('report-shape'));
    await t.pump();
    final widths = <double>[first.width];
    for (int i = 1; i <= 8; i++) {
      await t.pump(const Duration(milliseconds: 60));
      await _frame(t, '0$i-open');
      widths.add(t.getSize(plot).width);
    }
    await t.pumpAndSettle();
    await _frame(t, 'bars', full: true);
    expect(widths[4], inExclusiveRange(widths.first, widths.last));
    await t.tap(id('report-shape'));
    await t.pump();
    for (int i = 1; i <= 8; i++) {
      await t.pump(const Duration(milliseconds: 60));
      await _frame(t, '1$i-close');
    }
    await t.pumpAndSettle();
    expect(t.getRect(plot), first);
    await t.tap(id('report-shape'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    final middle = t.getSize(plot).width;
    await t.tap(id('report-shape'));
    await t.pump();
    expect(t.getSize(plot).width, closeTo(middle, .1));
    await t.pumpAndSettle();
    expect(t.getSize(plot).width, first.width);
  });

  testWidgets(
    'slow sweep selects a segment, drill-down returns to the same data',
    (t) async {
      await _start(t, dark: true);
      final owner = ownerOf(t);
      final plot = t.getRect(id('classic-donut'));
      Offset at(double f) =>
          plot.center +
          Offset.fromDirection(math.pi * (1.5 - 2 * f), plot.width * .405);
      await _frame(t, 'night-ring');
      final g = await t.startGesture(at(.24));
      final selections = <String>{};
      for (int i = 0; i <= 38; i++) {
        await g.moveTo(at(.24 + i * .014));
        await t.pump(const Duration(milliseconds: 26));
        if (owner.window.selected != null) {
          selections.add(owner.window.selected as String);
        }
        if (i % 10 == 0) await _frame(t, 'sweep-$i');
      }
      await g.up();
      await t.pumpAndSettle();
      expect(selections, containsAll(['餐饮', '购物']));
      await t.tapAt(at(.45));
      await t.pumpAndSettle();
      expect(owner.window.selected, '餐饮');
      await _frame(t, 'selected');
      await t.tapAt(plot.center);
      await t.pumpAndSettle();
      expect(find.text('餐饮 · 12月'), findsOneWidget);
      expect(find.text('68 笔'), findsOneWidget);
      await _frame(t, 'receipts', full: true);
      await hit(t, 'classic-sheet-close');
      expect(owner.window.selected, '餐饮');
      await _frame(t, 'returned');
      await hit(t, 'report-shape');
      expect(find.text('本期 · 餐饮'), findsOneWidget);
      await _frame(t, 'night-bars');
      await hit(t, 'report-prior-category');
      expect(find.byType(BottomSheet), findsOneWidget);
      await hit(t, 'classic-sheet-close');
      await hit(t, 'classic-kind-1');
      await _frame(t, 'merchants', full: true);
      await hit(t, 'classic-merchant-0');
      expect(find.byType(BottomSheet), findsOneWidget);
      await hit(t, 'classic-sheet-close');
      await hit(t, 'classic-kind-0');
      expect(id('report-expand-trend'), findsNothing);
      expect(id('report-trend-bars'), findsOneWidget);
      expect(
        t.getBottomLeft(id('classic-trend')).dy,
        lessThanOrEqualTo(t.getTopLeft(id('classic-breakdown')).dy),
      );
      await Scrollable.ensureVisible(
        t.element(id('classic-trend')),
        alignment: .4,
      );
      await t.pumpAndSettle();
      await _frame(t, 'trend', full: true);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'one sector closes and reduced motion changes view without frames',
    (t) async {
      await _start(t);
      final owner = ownerOf(t);
      final book = LedgerBook.blank(demo: true)
        ..add(const Entry(0, '11:00', '早午餐', 2500, Kind.food, account: ''))
        ..add(const Entry(-33, '11:00', '早午餐', 2200, Kind.food, account: ''));
      owner.change(() {
        owner.book = book;
        owner.reduced = true;
      });
      await t.pumpAndSettle();
      await Scrollable.ensureVisible(
        t.element(id('classic-breakdown')),
        alignment: .35,
      );
      await t.pumpAndSettle();
      final plot = id('classic-donut');
      final diameter = t.getSize(plot).width;
      await _frame(t, 'single');
      await t.tap(id('report-shape'));
      await t.pump();
      expect(t.getSize(plot).width, greaterThan(diameter));
      await _frame(t, 'single-flat');
      await t.tap(id('report-shape'));
      await t.pump();
      expect(t.getSize(plot).width, diameter);
      owner.change(() {
        book.add(const Entry(0, '12:00', '小额消费', 1, Kind.train, account: ''));
      });
      await t.pumpAndSettle();
      await _frame(t, 'small');
      await hit(t, 'classic-category-1');
      expect(find.text('小额消费'), findsWidgets);
      expect(t.takeException(), isNull);
    },
  );
}
