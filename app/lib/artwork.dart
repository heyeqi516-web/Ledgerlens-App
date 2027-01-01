part of 'main.dart';

/// Keep the shadow outside the clip, regardless of where the image came
/// from. A stack already supplies a single raised plate for its contents.
class _MarkShadow extends StatelessWidget {
  const _MarkShadow(
    this.size, {
    required this.child,
    this.radius = .24,
    this.behind = false,
  });
  final double size, radius;
  final bool behind;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (context.dependOnInheritedWidgetOfExactType<_EmbeddedMark>() != null) {
      return child;
    }
    return CustomPaint(
      painter: _PaperShadows(
        size * radius,
        BoxShadow(
          color: Colors.black.withValues(alpha: context.dark ? .32 : .14),
          blurRadius: size * (behind ? .075 : .2),
          offset: Offset(0, size * (behind ? .03 : .085)),
        ),
        behind
            ? null
            : const BoxShadow(color: Color(0x0f000000), blurRadius: 4),
      ),
      child: child,
    );
  }
}

class _EmbeddedMark extends InheritedWidget {
  const _EmbeddedMark({required super.child});
  @override
  bool updateShouldNotify(_EmbeddedMark oldWidget) => false;
}

extension _DraftArtwork on _OverviewState {
  Widget draftMarkEditor(
    BuildContext ctx, {
    required Key key,
    required String label,
    required double size,
    required String? image,
    required Widget fallback,
    required String Function() query,
    required ValueChanged<String> onChanged,
  }) => _EditableMark(
    key: key,
    label: label,
    size: size,
    image: image,
    fallback: fallback,
    onTap: () async {
      FocusScope.of(ctx).unfocus();
      final choice = await getMark(
        query: query().trim(),
        reset: image?.isNotEmpty == true,
      );
      if (mounted && ctx.mounted && choice != null) onChanged(choice);
    },
  );
}

/// Local art is stored as the original base64 string in the book. Use it
/// as a stable Flutter image key so a rebuild or a second receipt can reuse
/// the decoded image. No separate cache survives Flutter's memory cleanup.
class _BookImage extends ImageProvider<_BookImage> {
  const _BookImage(this._encoded);
  final String _encoded;

  @override
  Future<_BookImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_BookImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _decode(decode), scale: 1);

  Future<ui.Codec> _decode(ImageDecoderCallback decode) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(
      base64Decode(_encoded),
    );
    return decode(buffer);
  }

  @override
  int get hashCode => _encoded.hashCode;
  @override
  bool operator ==(Object other) =>
      other is _BookImage && _encoded == other._encoded;
}

/// Shared order for receipts, scheduled charges, shortcuts and edits.
/// Only the public brand layer may request a network image.
Widget _artwork(
  BuildContext ctx,
  LedgerBook book,
  String title,
  double size,
  Widget fallback, {
  Category? category,
  String? alias,
}) {
  final custom =
      titleMark(book, title, size) ??
      (alias == null ? null : titleMark(book, alias, size));
  if (custom != null) return custom;
  final base = _categoryArt(category, size) ?? fallback;
  return autoMark(ctx, title, size, base) ?? base;
}

Widget? _categoryArt(Category? category, double size) {
  final png = category?.emblem;
  return png == null || png.isEmpty ? null : BrandTile.stored(png, size);
}

Widget? titleMark(LedgerBook book, String title, double size) {
  final encoded = resolvedMark(book, title);
  if (encoded == null) return null;
  return BrandTile.stored(encoded, size);
}

// Exact overrides are scoped to the book. A named service can also provide
// the mark for its offers, without overwriting a different account's logo.
String? resolvedMark(LedgerBook book, String title) {
  final marks = book.titleMarks;
  if (marks.isEmpty) return null;
  final direct = marks[title] ?? marks[title.split(' · ').first.trim()];
  if (direct != null) return direct;
  final brand = brandForTitle(title);
  return brand == null ? null : marks[brand.name];
}

/// All editors keep the selection in their draft until the user saves it.
class _EditableMark extends StatelessWidget {
  const _EditableMark({
    super.key,
    required this.label,
    required this.onTap,
    required this.size,
    required this.image,
    required this.fallback,
  });
  final String label;
  final VoidCallback onTap;
  final double size;
  final String? image;
  final Widget fallback;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: context.uiLabel(label),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (image?.isNotEmpty == true)
            BrandTile.stored(image!, size)
          else
            fallback,
          Positioned(
            right: -5,
            bottom: -4,
            child: Container(
              height: 28,
              width: 28,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: context.surface,
                border: Border.all(color: context.text.withValues(alpha: .10)),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x18000000),
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Icon(LucideIcons.pencil, size: 13.5, color: context.text),
            ),
          ),
        ],
      ),
    ),
  );
}
