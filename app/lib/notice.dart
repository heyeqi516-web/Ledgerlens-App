part of 'main.dart';

extension _MessageBubble on _OverviewState {
  void dismissMessage() {
    final entry = message;
    if (entry == null) return;
    message = null;
    entry.remove();
    entry.dispose();
  }

  void tell(
    String value, {
    VoidCallback? action,
    String label = '撤销',
    IconData? symbol,
  }) {
    if (!mounted) return;
    dismissMessage();
    // On the main G screen the lower edge is clear above the dock. Once
    // a sheet is open a bottom message could cover an entire voucher.
    final aboveDock = studio && ModalRoute.of(context)?.isCurrent == true;
    late final OverlayEntry node;
    node = OverlayEntry(
      builder: (context) {
        // Disk failure can also happen after the editor has closed. Keep
        // the original undo action and its expiry, but drop the success claim.
        final pending =
            diskIssue &&
            (widget.library?.failedStage ?? WriteStage.book) ==
                WriteStage.book &&
            (value.startsWith('已') || value.contains('成功'));
        final text = pending
            ? action == null
                  ? '尚未保存'
                  : '本次更改'
            : value;
        return _MessageChip(text, action, label, symbol, reduce, aboveDock, () {
          if (mounted && message == node) dismissMessage();
        });
      },
    );
    message = node;
    Overlay.of(context, rootOverlay: true).insert(node);
  }
}

class _MessageChip extends StatefulWidget {
  const _MessageChip(
    this.title,
    this.go,
    this.label,
    this.symbol,
    this.reduce,
    this.aboveDock,
    this.close,
  );
  final String title, label;
  final bool reduce, aboveDock;
  final IconData? symbol;
  final VoidCallback? go;
  final VoidCallback close;
  @override
  State<_MessageChip> createState() => _MessageChipState();
}

class _MessageChipState extends State<_MessageChip>
    with SingleTickerProviderStateMixin {
  late final show = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.reduce ? 0 : 285),
    reverseDuration: Duration(milliseconds: widget.reduce ? 0 : 190),
  );
  Timer? timer;
  @override
  void initState() {
    super.initState();
    show.forward();
    timer = Timer(
      Duration(
        milliseconds: widget.go == null
            ? 2400
            : widget.label == '接着填'
            ? 6000
            : 4700,
      ),
      () => show.reverse().whenComplete(widget.close),
    );
  }

  @override
  void dispose() {
    timer?.cancel();
    show.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ok = widget.title.startsWith('已') || widget.title.contains('成功');
    final below =
        widget.aboveDock &&
        widget.go != null &&
        MediaQuery.sizeOf(context).height >= 520 &&
        MediaQuery.viewInsetsOf(context).bottom == 0;
    return Positioned(
      left: 12,
      right: 12,
      top: below ? null : MediaQuery.viewPaddingOf(context).top + 7,
      bottom: below ? MediaQuery.viewPaddingOf(context).bottom + 104 : null,
      child: Center(
        child: AnimatedBuilder(
          animation: show,
          builder: (context, child) {
            final t = Curves.easeOutCubic.transform(show.value);
            return Transform.translate(
              offset: Offset(0, (below ? 20.0 : -24.0) * (1 - t)),
              child: Opacity(
                opacity: t,
                child: Transform.scale(scale: .913 + .087 * t, child: child),
              ),
            );
          },
          child: Semantics(
            liveRegion: true,
            child: Material(
              type: MaterialType.transparency,
              child: GestureDetector(
                onTap: widget.close,
                onVerticalDragEnd: (_) => widget.close(),
                onHorizontalDragEnd: context.studio
                    ? (_) => widget.close()
                    : null,
                child: Container(
                  constraints: const BoxConstraints(
                    minHeight: 48,
                    maxWidth: 444,
                  ),
                  padding: EdgeInsets.fromLTRB(
                    16,
                    widget.go == null ? 11 : 4,
                    widget.go == null ? 17 : 12,
                    widget.go == null ? 11 : 4,
                  ),
                  decoration: BoxDecoration(
                    color: context.surface.withValues(alpha: .985),
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(
                      width: 1.1,
                      color: Colors.white.withValues(
                        alpha: context.dark ? .19 : .85,
                      ),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: context.dark ? .36 : .145,
                        ),
                        offset: const Offset(0, 6),
                        blurRadius: 25,
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        widget.symbol ??
                            (ok
                                ? Icons.check_circle_outline_rounded
                                : Icons.info_outline_rounded),
                        color: ok ? context.positive : context.secondary,
                        size: 21,
                      ),
                      const SizedBox(width: 9),
                      Flexible(
                        child: Text(
                          context.uiLabel(widget.title),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: type(
                            14.7,
                            weight: semibold,
                            color: context.text,
                            height: 1.3,
                          ),
                        ),
                      ),
                      if (widget.go != null) ...[
                        const SizedBox(width: 5),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            widget.close();
                            widget.go?.call();
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 11,
                              horizontal: 8,
                            ),
                            child: Text(
                              context.uiLabel(widget.label),
                              style: type(
                                14,
                                color: context.link,
                                weight: strong,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Above the navigator, including edit sheets and their undo messages.
/// Reserve space for the action instead of obscuring the input or closing
/// the current route. Retrying flushes current state, never posts again.
class _WriteStatus extends StatefulWidget {
  const _WriteStatus({
    required this.status,
    required this.retry,
    required this.child,
  });
  final ValueNotifier<WriteStage?> status;
  final Future<void> Function() retry;
  final Widget child;
  @override
  State<_WriteStatus> createState() => _WriteStatusState();
}

class _WriteStatusState extends State<_WriteStatus> {
  bool busy = false;
  Future<void> _retry() async {
    if (busy || widget.status.value == null) return;
    setState(() => busy = true);
    try {
      await widget.retry();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<WriteStage?>(
    valueListenable: widget.status,
    child: widget.child,
    builder: (ctx, state, child) {
      final media = MediaQuery.of(ctx);
      final height = state == null ? 0.0 : media.viewPadding.top + 46;
      final inside = state == null
          ? media
          : media
                .removeViewPadding(removeTop: true)
                .copyWith(
                  size: Size(
                    media.size.width,
                    math.max(0.0, media.size.height - height),
                  ),
                );
      final label = switch (state) {
        WriteStage.book => '账本还没存好，先别退出',
        WriteStage.settings => '设置未保存',
        WriteStage.backup => '账本已存，自动备份失败',
        null => '',
      };
      final color = ctx.dark
          ? const Color(0xff502d20)
          : const Color(0xffffead8);
      final ink = ctx.dark ? const Color(0xffffd2aa) : const Color(0xff883719);
      return Stack(
        fit: StackFit.expand,
        children: [
          Padding(
            padding: EdgeInsets.only(top: height),
            child: MediaQuery(data: inside, child: child!),
          ),
          if (state != null)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: height,
              child: Material(
                color: color,
                child: Padding(
                  padding: EdgeInsets.only(
                    top: media.viewPadding.top,
                    left: media.viewPadding.left + 14,
                    right: media.viewPadding.right + 14,
                  ),
                  child: Semantics(
                    button: true,
                    liveRegion: true,
                    child: GestureDetector(
                      key: const Key('save-retry'),
                      behavior: HitTestBehavior.opaque,
                      onTap: busy ? null : _retry,
                      child: Row(
                        children: [
                          Icon(
                            Icons.error_outline_rounded,
                            color: ink,
                            size: 19,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: fitText(
                              label,
                              type(14, color: ink, weight: semibold),
                              alignment: Alignment.centerLeft,
                            ),
                          ),
                          const SizedBox(width: 10),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 78),
                            child: fitText(
                              busy ? '正在重试' : '重试',
                              type(14, color: ink, weight: strong),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}
