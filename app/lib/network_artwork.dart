import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_svg/flutter_svg.dart' show SvgBytesLoader, vg;

import 'book.dart' show CardNetwork;
import 'services.dart' show NetworkEmblem;

/// These trim boxes belong to the pinned revision (780×500, Amex 256×256).
/// They are not a general SVG importer. Decode once, outside build.
abstract final class NetworkArtwork {
  static const _width = 400;
  static const _height = 208;

  static ui.Rect _box(CardNetwork network) => switch (network) {
    CardNetwork.amex => const ui.Rect.fromLTRB(0, 0, 256, 256),
    CardNetwork.diners => const ui.Rect.fromLTRB(180, 83, 600, 417),
    CardNetwork.discover => const ui.Rect.fromLTRB(61, 197, 719, 303),
    CardNetwork.jcb => const ui.Rect.fromLTRB(174, 88, 606, 412),
    CardNetwork.mastercard => const ui.Rect.fromLTRB(109, 76, 671, 424),
    CardNetwork.unionPay => const ui.Rect.fromLTRB(104, 69, 676, 431),
    CardNetwork.visa => const ui.Rect.fromLTRB(60, 143, 720, 357),
    CardNetwork.none => throw const FormatException(),
  };

  static double _scale(ui.Rect b) =>
      math.min((_width - 4) / b.width, (_height - 4) / b.height);

  static (int, int) _size(ui.Rect b, double scale) =>
      ((b.width * scale).round() + 4, (b.height * scale).round() + 4);

  static bool validSize(NetworkEmblem mark, int width, int height) {
    final b = _box(mark.network);
    return (width, height) == _size(b, _scale(b));
  }

  static Future<Uint8List> render(NetworkEmblem mark, Uint8List svg) async {
    if (!mark.acceptsVector(svg)) throw const FormatException('卡组织图标校验失败');
    final b = _box(mark.network);
    final scale = _scale(b);
    final (width, height) = _size(b, scale);
    final source = await vg.loadPicture(SvgBytesLoader(svg), null);
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)
      ..translate(2, 2)
      ..scale(scale)
      ..translate(-b.left, -b.top);
    try {
      if (mark.network == CardNetwork.amex) {
        // The original lettering touches both edges. Keep a small breathing
        // space in the same blue so the final S is visible on a dark pass.
        canvas
          ..drawRect(b, ui.Paint()..color = const ui.Color(0xff006fcf))
          ..translate(12, 12)
          ..scale(232 / 256);
      }
      // This source paints a single white plate under all three bands.
      // Keep its white lettering, not the outside border or the two gutters.
      if (mark.network == CardNetwork.jcb) {
        final bands = ui.Path();
        for (final left in [176.5, 325.5, 474.5]) {
          const corner = ui.Radius.circular(51);
          bands.addRRect(
            ui.RRect.fromRectAndCorners(
              ui.Rect.fromLTWH(left, 91, 129, 318),
              topLeft: corner,
              bottomRight: corner,
            ),
          );
        }
        canvas.clipPath(bands);
      }
      canvas.drawPicture(source.picture);
    } finally {
      source.picture.dispose();
    }
    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(width, height);
      try {
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        if (png == null) throw const FormatException('图标生成失败');
        return Uint8List.sublistView(png);
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  }
}
