// flutter test --no-pub --concurrency=1 --dart-define=GLASS_PHASE=before
//   --dart-define=LEDGER_REVIEW_FONT=/path/to/font.ttf tool/glass_review_test.dart
// No image assets, network requests, device or personal ledger.
import 'dart:convert';
import 'dart:io';

import 'package:ledger/main.dart' show Ledger, Overview;

import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show OffsetLayer, RenderRepaintBoundary;
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import '../test/studio_harness.dart' show id;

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

const _phase = String.fromEnvironment('GLASS_PHASE', defaultValue: 'after');
const _screen = Key('glass-review');
const _ratio = 3.25;

class _Texture extends CustomPainter {
  const _Texture(this.dark);
  final bool dark;
  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    final ink = dark ? Colors.white : const Color(0xff172234);
    canvas.drawRect(
      area,
      Paint()..color = dark ? const Color(0xff101216) : const Color(0xfff5f6f8),
    );
    final colors = [
      const Color(0xff5976ff),
      const Color(0xff56caaa),
      const Color(0xffffb348),
      const Color(0xffff6374),
      const Color(0xffa488f6),
    ];
    for (var i = 0; i < colors.length; i++) {
      final x = (i + .5) * size.width / colors.length;
      canvas.drawLine(
        Offset(x - 29, 18),
        Offset(x + 29, size.height - 18),
        Paint()
          ..strokeWidth = 48
          ..color = colors[i],
      );
    }
    for (var j = 0; j < size.width; j += 10) {
      canvas.drawLine(
        Offset(j.toDouble(), 12),
        Offset(j.toDouble(), size.height - 12),
        Paint()
          ..strokeWidth = .75
          ..color = ink.withValues(alpha: .26),
      );
    }
    for (var i = 0; i < 3; i++) {
      final text = TextPainter(
        text: TextSpan(
          text: 'Ledger   12.29   1234   ￥68.80   Ledger   12.29',
          style: TextStyle(
            fontFamily: 'Roboto',
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: ink,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(canvas, Offset(6, size.height / 2 - 13 + (i - 1) * 58));
      text.dispose();
    }
  }

  @override
  bool shouldRepaint(_Texture old) => old.dark != dark;
}

Future<void> _shot(WidgetTester t, String name, {Rect? crop}) async {
  expect(t.takeException(), isNull, reason: name);
  final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(_screen));
  final layer = boundary.debugLayer! as OffsetLayer;
  final bounds = crop ?? (Offset.zero & boundary.size);
  await t.runAsync(() async {
    final img = await layer.toImage(bounds, pixelRatio: _ratio);
    try {
      final file = File('build/glass-review/$_phase/$name.png');
      await file.parent.create(recursive: true);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      await file.writeAsBytes(data!.buffer.asUint8List());
    } finally {
      img.dispose();
    }
  });
}

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));
  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';
    testWidgets('Production glass dock, $mode', (t) async {
      await _fonts(t);
      t.view.devicePixelRatio = _ratio;
      t.view.physicalSize = const Size(1280, 2772);
      t.view.padding = const FakeViewPadding(top: 110, bottom: 62);
      t.platformDispatcher.platformBrightnessTestValue = dark
          ? Brightness.dark
          : Brightness.light;
      addTearDown(() {
        t.view.reset();
        t.platformDispatcher.clearAllTestValues();
      });
      await t.pumpWidget(
        const RepaintBoundary(key: _screen, child: Ledger(studio: false)),
      );
      await t.pumpAndSettle();
      final dynamic owner = t.state(find.byType(Overview));
      owner.change(() {
        owner.prefs['dock'] = 1;
      });
      await t.pumpAndSettle();
      final original = t.widget(
        find.ancestor(
          of: id('tab-0'),
          matching: find.byWidgetPredicate(
            (w) => w.runtimeType.toString() == '_Dock',
          ),
        ),
      );
      final strip = Rect.fromLTWH(0, _page.height - 180, _page.width, 180);
      await _shot(t, '$mode-home');
      final header = Rect.fromLTWH(0, 24, _page.width, 92);
      await _shot(t, '$mode-heading', crop: header);
      final press = await t.startGesture(
        t.getCenter(id('dock-search')) + const Offset(-8, -8),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 112));
      await _shot(t, '$mode-heading-press', crop: header);
      await press.cancel();
      await t.pumpAndSettle();
      final scroll = owner.scroll as ScrollController;
      if (scroll.hasClients) {
        final max = scroll.position.maxScrollExtent;
        scroll.jumpTo((max * .51).roundToDouble());
        await t.pumpAndSettle();
      } else {
        await t.dragFrom(const Offset(178, 620), const Offset(0, -286));
        await t.pumpAndSettle();
      }
      await _shot(t, '$mode-scroll');
      await _shot(t, '$mode-scroll-strip', crop: strip);
      final overlay = Overlay.of(t.element(id('tab-0')));
      const texture = Key('test-texture');
      final entry = OverlayEntry(
        builder: (context) => Positioned(
          left: 0,
          right: 0,
          bottom: 230,
          height: 204,
          child: Stack(
            fit: StackFit.expand,
            children: [
              CustomPaint(key: texture, painter: _Texture(dark)),
              Center(
                child: MediaQuery.removePadding(
                  context: context,
                  removeBottom: true,
                  child: Material(
                    type: MaterialType.transparency,
                    child: original,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      overlay.insert(entry);
      try {
        await t.pumpAndSettle();
        final crop = t.getRect(find.byKey(texture));
        final target = id('tab-0').last;
        expect(t.getCenter(target).dy, inInclusiveRange(crop.top, crop.bottom));
        await _shot(t, '$mode-idle', crop: crop);
        final g = await t.startGesture(t.getCenter(target));
        await t.pump();
        await t.pump(const Duration(milliseconds: 120));
        await _shot(t, '$mode-press', crop: crop);
        await g.moveBy(const Offset(43, 0));
        await t.pump(const Duration(milliseconds: 16));
        await _shot(t, '$mode-drag', crop: crop);
        await g.cancel();
        await t.pumpAndSettle();
      } finally {
        entry.remove();
        entry.dispose();
        await t.pumpAndSettle();
      }
    });
  }
}
