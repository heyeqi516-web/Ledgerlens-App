import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart' show sampleDay, setBookDay;
import 'package:ledger/calendar_ripples.dart';
import 'package:ledger/main.dart' show Overview;
import 'package:material_ui/material_ui.dart';

import 'overview_test.dart' show boot;

Finder _key(String name) => find.byKey(Key(name));
const _density = 3.25;
const _pad = 52.0;

Future<void> _withBlur(Future<void> Function() run) async {
  // AutomatedTestWidgetsFlutterBinding normally suppresses BoxShadow.
  final previous = debugDisableShadows;
  debugDisableShadows = false;
  try {
    await run();
  } finally {
    debugDisableShadows = previous;
  }
}

Future<ByteData> _render(Size size, void Function(Canvas) draw) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..scale(_density)
    ..translate(_pad, _pad);
  draw(canvas);
  final picture = recorder.endRecording();
  final image = await picture.toImage(
    ((size.width + 2 * _pad) * _density).ceil(),
    ((size.height + 2 * _pad) * _density).ceil(),
  );
  try {
    return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  } finally {
    image.dispose();
    picture.dispose();
  }
}

// Draw each production painter on transparent backing, beside a reference
// with an actual Gaussian. No screen capture or ledger contents are needed.
Future<void> _check(
  WidgetTester t,
  String key, {
  required double sigma,
  required double radius,
  required double alpha,
  required double drop,
  double? side,
  bool hollow = false,
}) async {
  final dock = key.startsWith('dock');
  final found = dock
      ? find
            .ancestor(of: _key(key), matching: _key('dock-shadow-surface'))
            .first
      : find
            .descendant(of: _key(key), matching: find.byType(CustomPaint))
            .first;
  final painter = t.widget<CustomPaint>(found).painter!;
  final size = t.getSize(found);
  final shape = side == null
      ? Offset.zero & size
      : Rect.fromCenter(
          center: size.center(Offset.zero),
          width: side,
          height: side,
        );
  await t.runAsync(() async {
    final original = await _render(size, (canvas) {
      if (hollow) {
        // Only the exterior of a transmitting surface casts a shadow.
        canvas.clipPath(
          Path()
            ..fillType = PathFillType.evenOdd
            ..addRect(shape.inflate(100))
            ..addRRect(RRect.fromRectAndRadius(shape, Radius.circular(radius))),
        );
      }
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          shape.shift(Offset(0, drop)),
          Radius.circular(radius),
        ),
        Paint()
          ..color = Colors.black.withValues(alpha: alpha)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma),
      );
      if (dock) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            shape.shift(const Offset(0, 2)),
            Radius.circular(radius),
          ),
          Paint()
            ..color = const Color(0x15161110)
            ..maskFilter = MaskFilter.blur(
              BlurStyle.normal,
              ui.Shadow.convertRadiusToSigma(3),
            ),
        );
      }
    });
    final prepared = await _render(
      size,
      (canvas) => painter.paint(canvas, size),
    );
    final width = ((size.width + 2 * _pad) * _density).ceil();
    if (hollow) {
      final center =
          ((shape.center.dy + _pad) * _density).floor() * width +
          ((shape.center.dx + _pad) * _density).floor();
      expect(
        prepared.getUint8(4 * center + 3),
        0,
        reason: 'No interior shadow',
      );
    }
    var worst = 0, strongest = 0;
    for (var i = 3; i < original.lengthInBytes; i += 4) {
      // A date also paints its plate, underline and a possible marker.
      // Compare the unobstructed left halo on dates and every pixel elsewhere.
      if (side != null &&
          (i ~/ 4) % width >= (_pad + shape.left - 1) * _density) {
        continue;
      }
      final expected = original.getUint8(i);
      final error = (expected - prepared.getUint8(i)).abs();
      if (expected > strongest) strongest = expected;
      if (error > worst) worst = error;
    }
    expect(strongest, greaterThan(5), reason: key);
    expect(worst, lessThanOrEqualTo(3), reason: key);
  });
  expect(t.takeException(), isNull);
}

void main() {
  setUp(() => setBookDay(sampleDay));
  for (final night in [false, true]) {
    testWidgets(
      'fixed glass and grass shadows follow both Gaussian lobes, dark=$night',
      (t) => _withBlur(() async {
        await boot(t, classic: true, referenceSurface: true, night: night);
        t.view.devicePixelRatio = _density;
        t.view.physicalSize = const Size(1280, 2772);
        await t.pumpAndSettle();
        final dynamic owner = t.state(find.byType(Overview));
        for (final glass in [false, true]) {
          if (glass) {
            owner.change(() => owner.prefs['dock'] = 1, local: true);
            await t.pumpAndSettle();
          }
          for (final target in ['dock', 'dock-search']) {
            await _check(
              t,
              target,
              sigma: ui.Shadow.convertRadiusToSigma(glass ? 21 : 12),
              radius: 45,
              alpha: night
                  ? .33
                  : glass
                  ? .12
                  : .19,
              drop: 7,
              hollow: glass,
            );
          }
        }
      }),
    );
    testWidgets(
      'calendar halos follow the Gaussian at 3.25x, dark=$night',
      (t) => _withBlur(() async {
        await boot(t, classic: true, referenceSurface: true, night: night);
        t.view.devicePixelRatio = _density;
        t.view.physicalSize = const Size(1280, 2772);
        await t.pumpAndSettle();
        await t.tap(_key('tab-1'));
        await t.pumpAndSettle();
        for (final key in ['calendar-year', 'calendar-add']) {
          await _check(
            t,
            key,
            sigma: ui.Shadow.convertRadiusToSigma(17),
            radius: 27,
            alpha: 0x21 / 255,
            drop: 6,
          );
        }
        final step = t
            .widget<CalendarRippleGrid>(find.byType(CalendarRippleGrid))
            .step;
        final side = (step - 12).clamp(31.0, 41.0);
        await _check(
          t,
          'date-0',
          sigma: 8,
          radius: 13,
          alpha: night ? .20 : .12,
          drop: 3,
          side: side + 6,
        );
        await t.tap(_key('date--1'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 24));
        final k = Curves.easeOutQuart.transform(24 / 175);
        final focus = find
            .descendant(of: _key('date--1'), matching: find.byType(CustomPaint))
            .first;
        final dynamic active = t.widget<CustomPaint>(focus).painter;
        await _check(
          t,
          'date--1',
          sigma: 4.5 + 3.5 * k,
          radius: 10.5 + 2.5 * k,
          alpha: (night ? .20 : .12) * (active.shadow == true ? 1.0 : k),
          drop: 3,
          side: side + 6 * k,
        );
        await t.pumpAndSettle();
        await t.tap(_key('calendar-year'));
        await t.pumpAndSettle();
        await _check(
          t,
          'month-1',
          sigma: ui.Shadow.convertRadiusToSigma(15),
          radius: 20,
          alpha: night ? .20 : .055,
          drop: 7,
        );
      }),
    );
  }
}
