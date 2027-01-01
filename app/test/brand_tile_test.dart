import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/main.dart' show BrandTile, NormalizedMark, prepareMark;
import 'package:ledger/services.dart' show matchBrand;
import 'package:material_ui/material_ui.dart';

import 'pass_test.dart' show png;

void main() {
  testWidgets(
    'local marks share Flutter cache keys across sizes and rebuilds',
    (t) async {
      Future<ImageProvider> paint(String source, double size) async {
        await t.pumpWidget(
          MaterialApp(home: Center(child: BrandTile.stored(source, size))),
        );
        return t.widget<Image>(find.byType(Image)).image;
      }

      final a = await paint(png, 26);
      final b = await paint(String.fromCharCodes(png.codeUnits), 42);
      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
      expect(a.toString(), isNot(contains(png)));
      final other = await paint('not an image', 42);
      expect(other, isNot(equals(a)));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
  );

  for (final dark in [true, false]) {
    testWidgets('opaque, theme-aware brand tiles in dark=$dark', (t) async {
      const names = [
        '中国电信宽带',
        '中国移动话费',
        'X Premium',
        'Copilot Pro',
        'GitHub',
        'Apple',
      ];
      await t.pumpWidget(
        MaterialApp(
          theme: dark ? ThemeData.dark() : ThemeData.light(),
          home: Row(
            children: [
              for (final name in names)
                BrandTile(
                  base64Decode(png),
                  42,
                  brand: matchBrand(name)!,
                  key: ValueKey(name),
                ),
            ],
          ),
        ),
      );
      await t.pumpAndSettle();
      for (final name in names) {
        final tile = find.byKey(ValueKey(name));
        final container = t.widget<Container>(
          find.descendant(of: tile, matching: find.byType(Container)),
        );
        final shadow = find.descendant(
          of: tile,
          matching: find.byWidgetPredicate(
            (widget) => widget is CustomPaint && widget.painter != null,
          ),
        );
        expect(shadow, findsOneWidget);
        expect(t.getSize(shadow), const Size.square(42));
        final box = container.decoration! as BoxDecoration;
        final logo = t.widget<Image>(
          find.descendant(of: tile, matching: find.byType(Image)),
        );
        final mono = !name.startsWith('中国');
        expect(box.borderRadius, BorderRadius.circular(42 * .24));
        expect(
          box.color,
          mono && !dark ? const Color(0xff121316) : Colors.white,
        );
        expect(
          logo.color,
          !mono
              ? null
              : dark
              ? const Color(0xff121316)
              : Colors.white,
        );
      }
    });
  }

  test(
    'an older reversed badge becomes a glyph and not a filled disc',
    () async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawCircle(
        const Offset(80, 80),
        75,
        Paint()..color = Colors.black,
      );
      canvas.drawRect(
        const Rect.fromLTWH(68, 30, 24, 100),
        Paint()..color = Colors.white,
      );
      final picture = recorder.endRecording();
      final badge = await picture.toImage(160, 160);
      final data = await badge.toByteData(format: ui.ImageByteFormat.png);
      badge.dispose();
      picture.dispose();
      final art = await prepareMark(
        Uint8List.sublistView(data!),
        monochrome: true,
        keepOriginal: false,
      );
      final codec = await ui.instantiateImageCodec(art.preferred);
      final image = (await codec.getNextFrame()).image;
      final pixels = await image.toByteData();
      image.dispose();
      codec.dispose();
      int alpha(int x, int y) => pixels!.getUint8((y * 160 + x) * 4 + 3);
      expect(alpha(80, 80), 255);
      expect(alpha(35, 80), 0);
      expect(alpha(125, 80), 0);
    },
  );
}
