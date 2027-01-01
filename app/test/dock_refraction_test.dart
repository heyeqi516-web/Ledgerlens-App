import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/dock_refraction.dart';

// The host test engine cannot attach a shader to a BackdropFilter. Drive the
// actual compiled program using a controlled sampler so CI still tests optics.
void main() {
  testWidgets(
    'physical footprint includes the bottom offset at fractional DPR',
    (t) async {
      t.view.devicePixelRatio = 3.25;
      t.view.physicalSize = const Size(1280, 2772);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      const key = Key('glass');
      await t.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(
            children: [
              Positioned(
                left: 20,
                right: 20,
                bottom: 16,
                height: 64,
                child: SizedBox(key: key),
              ),
            ],
          ),
        ),
      );
      final rect = DockRefraction.physicalRect(
        t.renderObject<RenderBox>(find.byKey(key)),
        t.view.devicePixelRatio,
      );
      expect(rect.left, closeTo(65, .01));
      expect(rect.width, closeTo(1150, .01));
      expect(rect.top, closeTo(2512, .01));
      expect(rect.bottom, closeTo(2720, .01));
    },
  );

  testWidgets('the lens transmits, bends and follows the selected slot', (
    t,
  ) async {
    await t.runAsync(() async {
      const area = ui.Rect.fromLTWH(42, 104, 700, 128);
      const full = ui.Size(784, 256);
      final program = await ui.FragmentProgram.fromAsset(DockRefraction.asset);
      final shader = program.fragmentShader();
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawColor(const ui.Color(0xffecf1fa), ui.BlendMode.src);
      final p = ui.Paint();
      for (int i = 0; i < 16; i++) {
        p.color = i.isEven
            ? const ui.Color(0xff176cdf)
            : const ui.Color(0xfff75842);
        canvas.drawRect(ui.Rect.fromLTWH(50.0 * i, 0, 50, 256), p);
      }
      final source = recorder.endRecording();
      final image = await source.toImage(
        full.width.toInt(),
        full.height.toInt(),
      );
      source.dispose();
      shader
        ..setImageSampler(0, image)
        ..setFloat(0, full.width)
        ..setFloat(1, full.height);
      Future<ByteData> draw(double x) async {
        DockRefraction(
          shader: shader,
          physicalBounds: () => area,
          inset: 6,
          slots: 5,
          position: x,
          lift: 1,
          travel: 0,
          dark: false,
          labels: true,
        ).configure(area.size / 2);
        final record = ui.PictureRecorder();
        ui.Canvas(record).drawRect(area, ui.Paint()..shader = shader);
        final picture = record.endRecording();
        final render = await picture.toImage(
          full.width.toInt(),
          full.height.toInt(),
        );
        try {
          return (await render.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        } finally {
          picture.dispose();
          render.dispose();
        }
      }

      try {
        final a = await draw(0), b = await draw(3);
        int channel(ByteData d, int x, int y, int c) =>
            d.getUint8(4 * (y * 784 + x) + c);
        // The flat part passes through opposing colours rather than painting
        // the whole glass face with a uniform tint.
        expect(
          channel(a, 274, 168, 0) - channel(a, 274, 168, 2),
          greaterThan(65),
        );
        expect(
          channel(a, 324, 168, 2) - channel(a, 324, 168, 0),
          greaterThan(65),
        );
        int changed(int x0, int x1) {
          var changed = 0;
          for (int x = x0; x < x1; x++) {
            for (int y = 118; y < 218; y++) {
              if ((channel(a, x, y, 2) - channel(b, x, y, 2)).abs() > 20) {
                changed++;
              }
            }
          }
          return changed;
        }

        // Displacement follows the tab, leaving the middle of the rail alone.
        expect(changed(54, 190), greaterThan(400));
        expect(changed(450, 592), greaterThan(400));
        expect(changed(315, 435), 0);
        // Close to the left wall, an otherwise blue pixel samples the
        // neighbouring red strip on its right.
        expect(channel(b, 45, 168, 0), greaterThan(channel(b, 45, 168, 2)));
      } finally {
        shader.dispose();
        image.dispose();
      }
    });
    expect(t.takeException(), isNull);
  });
}
