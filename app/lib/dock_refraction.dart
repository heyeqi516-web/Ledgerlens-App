import 'dart:ui' as ui;

import 'package:flutter/rendering.dart'
    show ImageFilterConfig, ImageFilterContext, Matrix4, MatrixUtils, RenderBox;

// The visible outline and the refractive footprint must have the same
// centre and stretch, including while a drag reverses direction.
ui.Size lensScale(double lift, double travel, {required bool dock}) => ui.Size(
  1 + lift * .08 + travel.abs() * (dock ? .16 : .065),
  1 + lift * .07 - travel.abs() * .044,
);

/// Physical geometry of the two surfaces, independent of the tab's contents.
/// The renderer binds the first vec2 and sampler at filter time.
class DockRefraction implements ImageFilterConfig {
  const DockRefraction({
    required this.shader,
    required this.physicalBounds,
    required this.inset,
    required this.slots,
    required this.position,
    required this.lift,
    required this.travel,
    required this.dark,
    required this.labels,
  });

  static const asset = 'shaders/dock_lens.frag';
  final ui.FragmentShader shader;
  final ui.Rect Function() physicalBounds;
  final int slots;
  final double inset, position, lift, travel;
  final bool dark, labels;

  @override
  ui.ImageFilter? get filter => null;
  @override
  String get debugShortDescription => 'Dock refraction';

  // Flutter stops at logical view coordinates. The filter samples a
  // physical texture. Apply the pixel ratio to both origin and extent.
  static ui.Rect physicalRect(RenderBox box, double dpr) =>
      MatrixUtils.transformRect(
        Matrix4.diagonal3Values(dpr, dpr, 1)
          ..multiply(box.getTransformTo(null)),
        ui.Offset.zero & box.size,
      );

  void configure(ui.Size size) {
    final area = physicalBounds();
    final scale = area.width / size.width;
    final stride = (size.width - inset * 2) / slots;
    final center = inset + stride * (position + .5);
    final stretch = lensScale(lift, travel, dock: true);
    final width = (stride - 2) * stretch.width;
    final height = (size.height - (labels ? 11 : 16)) * stretch.height;
    shader
      ..setFloat(2, area.left)
      ..setFloat(3, area.top)
      ..setFloat(4, area.width)
      ..setFloat(5, area.height)
      ..setFloat(6, scale * center)
      ..setFloat(7, scale * width)
      ..setFloat(8, scale * height)
      ..setFloat(9, lift)
      ..setFloat(10, dark ? 1.0 : 0.0)
      ..setFloat(11, travel);
  }

  @override
  ui.ImageFilter resolve(ImageFilterContext context) {
    configure(context.bounds.size);
    return ui.ImageFilter.shader(shader, filterQuality: ui.FilterQuality.low);
  }
}
