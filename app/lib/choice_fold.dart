part of 'main.dart';

/// A single-choice shelf. A deep selection replaces just the last visible
/// tile when folded. Expanding restores the original order, including the
/// displaced tile. Build only visible choices, keeping hidden taps, semantics
/// and image requests out of the tree. Use -1 for no current selection.
class _ChoiceFold extends StatefulWidget {
  const _ChoiceFold({
    required this.id,
    required this.selectedIndex,
    required this.itemCount,
    required this.itemBuilder,
    required this.minItemWidth,
    this.maxColumns,
    this.spacing = 8,
    this.reduce = false,
    super.key,
  }) : assert(itemCount >= 0),
       assert(selectedIndex >= -1 && selectedIndex < itemCount),
       assert(minItemWidth > 0),
       assert(spacing >= 0),
       assert(maxColumns == null || maxColumns > 0);

  final String id;
  final int selectedIndex, itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final double minItemWidth, spacing;
  final int? maxColumns;
  final bool reduce;

  @override
  State<_ChoiceFold> createState() => _ChoiceFoldState();
}

class _ChoiceFoldState extends State<_ChoiceFold> {
  bool open = false;

  @override
  Widget build(BuildContext context) {
    final count = widget.itemCount;
    if (count == 0) return const SizedBox.shrink();
    final gap = widget.spacing;
    final duration = widget.reduce || MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 205);
    return LayoutBuilder(
      builder: (ctx, box) {
        const button = 48.0;
        final max = math.min(count, widget.maxColumns ?? count);
        final slot = math.max(button, widget.minItemWidth) + gap;
        final columns = ((box.maxWidth + gap) / slot).floor().clamp(1, max);
        final folds = columns < count;
        final first = folds
            ? ((box.maxWidth - button) / slot).floor().clamp(1, max)
            : count;
        final selected = widget.selectedIndex;
        final expanded = folds && open;

        Widget item(int i) => Semantics(
          key: ValueKey(i),
          selected: i == selected,
          button: true,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: widget.itemBuilder(ctx, i),
          ),
        );

        Widget toggle() {
          final label = context.english
              ? (expanded ? 'Collapse' : 'Expand')
              : (expanded ? '收起' : '展开');
          return Semantics(
            button: true,
            expanded: expanded,
            label: label,
            child: GestureDetector(
              key: Key('${widget.id}-toggle'),
              onTap: () => setState(() => open = !open),
              behavior: HitTestBehavior.opaque,
              child: Container(
                width: button,
                height: button,
                decoration: BoxDecoration(
                  color: ctx.sheet,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: ctx.secondary.withValues(alpha: .2),
                  ),
                ),
                child: AnimatedRotation(
                  turns: expanded ? .5 : 0,
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  child: Icon(
                    Icons.expand_more_rounded,
                    size: 24,
                    color: ctx.text,
                  ),
                ),
              ),
            ),
          );
        }

        return AnimatedSize(
          alignment: Alignment.topCenter,
          duration: duration,
          curve: Curves.easeOutCubic,
          child: Column(
            children: [
              Row(
                children: [
                  for (int i = 0; i < first; i++) ...[
                    if (i != 0) SizedBox(width: gap),
                    Expanded(
                      child: item(
                        !expanded && i == first - 1 && selected >= first
                            ? selected
                            : i,
                      ),
                    ),
                  ],
                  if (folds) ...[SizedBox(width: gap), toggle()],
                ],
              ),
              if (expanded)
                for (int i = first; i < count; i += columns) ...[
                  SizedBox(height: gap),
                  Row(
                    children: [
                      for (int j = 0; j < columns; j++) ...[
                        if (j != 0) SizedBox(width: gap),
                        Expanded(
                          child: i + j < count
                              ? item(i + j)
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ],
                  ),
                ],
            ],
          ),
        );
      },
    );
  }
}
