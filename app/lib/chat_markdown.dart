part of 'main.dart';

/// Replies are untrusted text. No HTML view, external images, or URL handlers.
class _ChatMarkdown extends StatefulWidget {
  const _ChatMarkdown(this.value);
  final String value;
  @override
  State<_ChatMarkdown> createState() => _ChatMarkdownState();
}

class _ChatMarkdownState extends State<_ChatMarkdown> {
  late List<md.Node> blocks = parse();

  List<md.Node> parse() {
    try {
      return md.Document(
        extensionSet: md.ExtensionSet.gitHubFlavored,
        encodeHtml: false,
      ).parseLines(widget.value.split('\n'));
    } catch (_) {
      return [md.Text(widget.value)];
    }
  }

  @override
  void didUpdateWidget(_ChatMarkdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) blocks = parse();
  }

  InlineSpan span(md.Node node) {
    if (node is! md.Element) return TextSpan(text: node.textContent);
    if (node.tag == 'br') return const TextSpan(text: '\n');
    if (node.tag == 'img') return TextSpan(text: node.attributes['alt'] ?? '');
    return TextSpan(
      style: switch (node.tag) {
        'strong' => const TextStyle(fontWeight: FontWeight.w700),
        'em' => const TextStyle(fontStyle: FontStyle.italic),
        'del' => const TextStyle(decoration: TextDecoration.lineThrough),
        'code' => TextStyle(
          fontFamily: 'monospace',
          backgroundColor: context.secondary.withValues(alpha: .10),
        ),
        _ => null,
      },
      children: node.children?.map(span).toList(),
    );
  }

  Widget content(List<md.Node> nodes, {double size = 16, bool bold = false}) {
    final style = type(
      size,
      weight: bold ? FontWeight.w700 : FontWeight.w400,
      color: context.text,
    ).copyWith(height: 1.5);
    if (nodes.every((n) => n is md.Text)) {
      return Text(nodes.map((n) => n.textContent).join(), style: style);
    }
    return Text.rich(
      TextSpan(children: nodes.map(span).toList()),
      style: style,
    );
  }

  Widget group(List<md.Node> nodes, [int depth = 0]) {
    final items = <Widget>[];
    final inline = <md.Node>[];
    void flush() {
      if (inline.isEmpty) return;
      items.add(content(inline));
      inline.clear();
    }

    for (final node in nodes) {
      if (node is! md.Element ||
          !const {
            'h1',
            'h2',
            'h3',
            'h4',
            'h5',
            'h6',
            'p',
            'pre',
            'table',
            'blockquote',
            'ol',
            'ul',
            'hr',
          }.contains(node.tag)) {
        inline.add(node);
        continue;
      }
      flush();
      final children = node.children ?? const <md.Node>[];
      if (depth >= 6) {
        items.add(Text(node.textContent));
        continue;
      }
      switch (node.tag) {
        case 'ol':
        case 'ul':
          var index = int.tryParse(node.attributes['start'] ?? '') ?? 1;
          for (final li in children.whereType<md.Element>()) {
            items.add(
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    node.tag == 'ol' ? '${index++}.  ' : '•  ',
                    style: type(
                      16,
                      color: context.secondary,
                    ).copyWith(height: 1.5),
                  ),
                  Expanded(child: group(li.children ?? [], depth + 1)),
                ],
              ),
            );
          }
        case 'hr':
          items.add(const Divider(height: 8));
        case 'blockquote':
          items.add(
            Container(
              padding: const EdgeInsets.only(left: 10),
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(
                    color: context.secondary.withValues(alpha: .4),
                    width: 2,
                  ),
                ),
              ),
              child: group(children, depth + 1),
            ),
          );
        case 'pre':
          items.add(
            Text(
              node.textContent.trimRight(),
              style: const TextStyle(fontFamily: 'monospace', fontSize: 14),
            ),
          );
        case 'table':
          items.add(table(children));
        default:
          items.add(
            content(
              children,
              size: node.tag == 'p' ? 16 : 18,
              bold: node.tag != 'p',
            ),
          );
      }
    }
    flush();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, item) in items.indexed) ...[
          if (i > 0) SizedBox(height: depth > 0 ? 4 : 8),
          item,
        ],
      ],
    );
  }

  Widget table(List<md.Node> groups) {
    final rows = <TableRow>[];
    var count = 0;
    for (final section in groups.whereType<md.Element>()) {
      for (final row in (section.children ?? []).whereType<md.Element>()) {
        final cells = (row.children ?? []).whereType<md.Element>().toList();
        if (count == 0) count = cells.length;
        if (count == 0 || cells.length != count) continue;
        rows.add(
          TableRow(
            children: [
              for (final c in cells)
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 6, 10, 6),
                  child: content(
                    c.children ?? [],
                    size: 14,
                    bold: c.tag == 'th',
                  ),
                ),
            ],
          ),
        );
      }
    }
    if (rows.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (ctx, box) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: math.max(
            box.maxWidth.isFinite ? box.maxWidth : 0.0,
            count * 96.0,
          ),
          child: Table(
            border: TableBorder(
              horizontalInside: BorderSide(
                color: ctx.secondary.withValues(alpha: .18),
              ),
            ),
            children: rows,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => group(blocks);
}
