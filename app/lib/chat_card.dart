part of 'main.dart';

class _ChatChange {
  _ChatChange(
    this.intent,
    this.book,
    this.service,
    this.epoch,
    this.revision,
    this.thread,
  );
  final ChatProposal intent;
  final LedgerBook book;
  final AiDestination service;
  final int epoch, revision;
  final String thread;
  late final _edits = PostingEdits(book);
  List<Entry> choices = const [];
  bool available = false;
  bool valid(_AssistantState view) =>
      available &&
      view.mounted &&
      view.owner.mounted &&
      !view.practice &&
      view.useOnline &&
      view.owner.online.canPropose &&
      service == view.owner.online.assistant &&
      view.owner.privacyEpoch.value == epoch &&
      !view.owner.hidden &&
      identical(view.book, book) &&
      view.thread == thread &&
      book.revision == revision;
  bool accepts(Entry original) =>
      choices.contains(original) &&
      identical(book.records[original.id], original) &&
      !original.isRefund &&
      _edits.eligible(original);
  String details(Entry e) => [
    '${stamp(dateAt(e.day))}  ${e.time} · ${book.nameOf(e.account)}',
    book.labelOf(e),
  ].join(' · ');
  String label(Entry row) =>
      '${shortDate(dateAt(row.day))} · ${row.title} · ${row.amount(false)}';
  String describe(Entry row) => [
    label(row),
    book.labelOf(row),
    if (row.excludeBudget) '不计预算',
  ].join(' · ');
  String summary(SpendingIndex index) {
    if (intent.add) {
      final after = intent.preview(book);
      available = true;
      return '新增建议 · ${after.income ? "收入" : "支出"}\n${describe(after)}';
    }
    choices = intent.matches(book, index);
    if (choices.isEmpty) {
      final verb = intent.delete ? '删除' : '修改';
      return '在${intent.span.label}没有找到可$verb的「${intent.match}」。';
    }
    if (choices.length > 20) return '匹配到超过 20 笔，请缩小日期范围。';
    if (choices.length > 1) {
      available = true;
      return '有 ${choices.length} 笔「${intent.match}」，请先选择一笔。';
    }
    final before = choices.single;
    if (intent.delete) {
      available = true;
      return '删除建议\n${describe(before)}';
    }
    final after = intent.preview(book, original: before);
    if (after.title == before.title &&
        after.raw == before.raw &&
        after.excludeBudget == before.excludeBudget &&
        book.categoryKey(after) == book.categoryKey(before)) {
      return '这笔记录已是这个值。';
    }
    available = true;
    return '修改建议\n${describe(before)}\n→ ${describe(after)}';
  }
}

extension _ChatActions on _AssistantState {
  List<Widget> chatAttachments(Json entry) => owner.hidden
      ? const []
      : [
          if (LedgerPlot.restore(entry['chart']) case final chart?)
            _ChatPlot(chart, reduce: owner.reduce),
          if (!practice && entry['tryOnline'] == true && !useOnline)
            _ChatLink(
              'chat-try-online',
              context.english ? 'Ask online' : '转到在线提问',
              Icons.arrow_outward_rounded,
              () => continueOnline(entry),
            ),
          if (useOnline &&
              !owner.online.canPropose &&
              identical(_blockedChange, entry) &&
              _blockedEpoch == owner.privacyEpoch.value)
            _ChatLink(
              'chat-change-access',
              context.english ? 'Ledger access' : '更改权限',
              LucideIcons.shield,
              openLedgerAccess,
            ),
          if (proposals[entry] case final proposal?
              when !practice && proposal.valid(this))
            _ChatLink(
              'chat-review',
              proposal.intent.delete
                  ? (context.english ? 'Review deletion' : '核对删除')
                  : (context.english ? 'Review' : '核对并编辑'),
              proposal.intent.delete
                  ? Icons.delete_outline_rounded
                  : Icons.edit_note_rounded,
              () => reviewChange(entry, proposal),
            ),
        ];

  Future<void> continueOnline(Json item) async {
    if (busy || practice || switching || useOnline || owner.hidden) return;
    final epoch = owner.privacyEpoch.value;
    final ledger = book;
    await switchMode(1);
    if (!mounted ||
        !useOnline ||
        owner.hidden ||
        epoch != owner.privacyEpoch.value ||
        !identical(ledger, book)) {
      return;
    }
    final prompt = item['ask'] as String;
    if (question.text.isNotEmpty && question.text != prompt) {
      if (!await owner.confirmAction('替换在线草稿？', '', action: '替换') ||
          !mounted ||
          !useOnline ||
          owner.hidden ||
          epoch != owner.privacyEpoch.value) {
        return;
      }
    }
    question.value = TextEditingValue(
      text: prompt,
      selection: TextSelection.collapsed(offset: prompt.length),
    );
  }
}

class _ChatLink extends StatelessWidget {
  const _ChatLink(this.id, this.title, this.icon, this.onTap);
  final String id, title;
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => TextButton.icon(
    key: Key(id),
    onPressed: onTap,
    icon: Icon(icon, size: 18),
    label: Text(title),
  );
}

class _ChatPlot extends StatefulWidget {
  const _ChatPlot(this.data, {required this.reduce});
  final LedgerPlot data;
  final bool reduce;
  @override
  State<_ChatPlot> createState() => _ChatPlotState();
}

class _ChatPlotState extends State<_ChatPlot> {
  int? selected;
  @override
  Widget build(BuildContext context) {
    final plot = widget.data, pts = plot.points;
    final pie = plot.kind == ChartKind.pie;
    final bars = plot.kind == ChartKind.bar;
    final initial = switch (plot.kind) {
      ChartKind.line => pts.length - 1,
      ChartKind.histogram => pts.indexOf(
        pts.reduce((a, b) => a.value >= b.value ? a : b),
      ),
      _ => 0,
    };
    final index = (selected ?? initial).clamp(0, pts.length - 1);
    final total = pts.fold<double>(0, (n, p) => n + p.value);
    final peak = pts.fold(1.0, (n, p) => math.max(n, p.value.abs().toDouble()));
    final ink = context.text;
    final colors = [
      context.dark ? const Color(0xff84b3ff) : const Color(0xff316fd6),
      const Color(0xff34ac94),
      const Color(0xffee9749),
      const Color(0xff9974db),
      const Color(0xffe76b82),
      const Color(0xff8995a5),
    ];
    void pick(int i) {
      if (index == i) return;
      setState(() => selected = i);
    }

    final detail = pts[index];
    String spoken(int i) => '${pts[i].label} ${plot.value(pts[i].value)}';
    return Container(
      key: Key('chat-plot-${plot.kind.name}'),
      margin: const EdgeInsets.only(top: 12),
      constraints: const BoxConstraints(maxWidth: 360),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!bars) ...[
            LayoutBuilder(
              builder: (ctx, size) {
                final w = size.maxWidth, h = pie ? 136.0 : 110.0;
                void track(Offset local) {
                  if (pie) {
                    final d = local - Offset(w / 2, h / 2);
                    if (d.distance < 26) return;
                    final a = (d.direction + math.pi * 2.5) % (math.pi * 2);
                    double end = 0;
                    for (int i = 0; i < pts.length; i++) {
                      end += pts[i].value / total * math.pi * 2;
                      if (a <= end) {
                        pick(i);
                        break;
                      }
                    }
                  } else {
                    final x = unit((local.dx - 8) / math.max(1.0, w - 16));
                    pick(
                      plot.kind == ChartKind.line
                          ? (x * (pts.length - 1)).round()
                          : math.min(pts.length - 1, (x * pts.length).floor()),
                    );
                  }
                }

                return Semantics(
                  label: pie
                      ? '分类占比'
                      : plot.kind == ChartKind.line
                      ? '趋势'
                      : '单笔金额分布',
                  value: spoken(index),
                  increasedValue: index + 1 < pts.length
                      ? spoken(index + 1)
                      : null,
                  decreasedValue: index > 0 ? spoken(index - 1) : null,
                  onIncrease: index + 1 < pts.length
                      ? () => pick(index + 1)
                      : null,
                  onDecrease: index > 0 ? () => pick(index - 1) : null,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (d) => track(d.localPosition),
                    onHorizontalDragUpdate: (d) => track(d.localPosition),
                    child: RepaintBoundary(
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: widget.reduce ? 1 : 0, end: 1),
                        duration: Duration(
                          milliseconds: widget.reduce ? 0 : 305,
                        ),
                        curve: Curves.easeOutCubic,
                        builder: (_, t, child) => CustomPaint(
                          size: Size(w, h),
                          painter: _ChatPlotPainter(
                            plot,
                            colors,
                            index,
                            t,
                            context.secondary,
                          ),
                          child: child,
                        ),
                        child: SizedBox(
                          width: w,
                          height: h,
                          child: pie
                              ? Center(
                                  child: Text(
                                    '${(100 * detail.value / total).toStringAsFixed(1)}%',
                                    style: type(16, weight: strong, color: ink),
                                  ),
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            if (!pie)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  children: [
                    Expanded(
                      flex: plot.kind == ChartKind.histogram ? 2 : 1,
                      child: fitText(
                        detail.label,
                        type(12, color: context.secondary),
                        alignment: Alignment.centerLeft,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: fitText(
                        plot.value(detail.value),
                        type(14, weight: strong, color: ink),
                        alignment: Alignment.centerRight,
                      ),
                    ),
                  ],
                ),
              ),
          ],
          if (pie || bars)
            for (var i = 0; i < pts.length; i++)
              GestureDetector(
                onTap: pie ? () => pick(i) : null,
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.only(top: 9, bottom: 5),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          if (pie) ...[
                            Container(
                              width: 9,
                              height: 9,
                              decoration: BoxDecoration(
                                color: colors[i],
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          Expanded(
                            child: Text(
                              pts[i].label,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: type(
                                13,
                                weight: i == index && pie ? strong : semibold,
                              ),
                            ),
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: fitText(
                              plot.value(pts[i].value),
                              type(13, color: ink),
                              alignment: Alignment.centerRight,
                            ),
                          ),
                        ],
                      ),
                      if (bars) ...[
                        const SizedBox(height: 4),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: pts[i].value.abs() / peak,
                            minHeight: 5,
                            color: pts[i].value < 0 ? colors[1] : colors[0],
                            backgroundColor: context.secondary.withValues(
                              alpha: .12,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

class _ChatPlotPainter extends CustomPainter {
  const _ChatPlotPainter(this.plot, this.colors, this.index, this.t, this.grid);
  final LedgerPlot plot;
  final List<Color> colors;
  final int index;
  final double t;
  final Color grid;
  @override
  void paint(Canvas c, Size s) {
    final points = plot.points;
    final brush = Paint()
      ..color = colors[0]
      ..isAntiAlias = true;
    if (plot.kind == ChartKind.pie) {
      final total = points.fold<double>(0, (v, p) => v + p.value);
      var a = -math.pi / 2;
      final rect = Rect.fromCircle(
        center: s.center(Offset.zero),
        radius: math.min(s.height, s.width) * .374,
      );
      for (var i = 0; i < points.length; i++) {
        final span = math.pi * 2 * t * points[i].value / total;
        final gap = points.length == 1 ? 0.0 : math.min(.033, span * .18);
        brush
          ..style = PaintingStyle.stroke
          ..strokeWidth = i == index ? 24 : 18
          ..color = colors[i];
        c.drawArc(rect, a + gap / 2, span - gap, false, brush);
        a += span;
      }
      return;
    }
    final max = points.fold(0.0, (n, p) => math.max(n, p.value.toDouble()));
    final min = points.fold(0.0, (n, p) => math.min(n, p.value.toDouble()));
    final width = s.width - 16, h = s.height - 18;
    double y(double v) =>
        s.height - 9 - h * (v - min) / math.max(1.0, max - min);
    final zero = y(0);
    final base = Paint()
      ..color = grid.withValues(alpha: .27)
      ..strokeWidth = 1;
    c.drawLine(Offset(8, zero), Offset(s.width - 8, zero), base);
    if (plot.kind == ChartKind.histogram) {
      final step = width / points.length;
      for (int i = 0; i < points.length; i++) {
        final r = Rect.fromLTRB(
          8 + i * step + 1,
          y(points[i].value * t),
          8 + (i + 1) * step - 1,
          zero,
        );
        if (!r.isEmpty) {
          c.drawRRect(
            RRect.fromRectAndRadius(r, const Radius.circular(3)),
            brush..color = colors[0].withValues(alpha: i == index ? 1 : .46),
          );
        }
      }
      return;
    }
    Offset point(int i) => Offset(
      8 + (points.length == 1 ? width / 2 : width * i / (points.length - 1)),
      y(points[i].value * t),
    );
    final path = Path()..moveTo(point(0).dx, point(0).dy);
    for (int i = 1; i < points.length; i++) {
      path.lineTo(point(i).dx, point(i).dy);
    }
    final shade = Path.from(path)
      ..lineTo(point(points.length - 1).dx, zero)
      ..lineTo(point(0).dx, zero)
      ..close();
    c.drawPath(
      shade,
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, Offset(0, s.height), [
          colors[0].withValues(alpha: .26),
          colors[0].withValues(alpha: .025),
        ]),
    );
    c.drawPath(
      path,
      brush
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeJoin = StrokeJoin.round,
    );
    final active = point(index);
    c.drawLine(Offset(active.dx, 7), Offset(active.dx, s.height - 7), base);
    c.drawCircle(
      active,
      7.5,
      Paint()..color = colors[0].withValues(alpha: .19),
    );
    c.drawCircle(active, 4, brush..style = PaintingStyle.fill);
  }

  @override
  bool shouldRepaint(_ChatPlotPainter old) =>
      old.index != index || old.plot != plot || old.t != t || old.grid != grid;
}
