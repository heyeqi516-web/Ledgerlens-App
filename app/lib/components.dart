part of 'main.dart';

// Opaque in dark mode so selection stays legible on sheets and on cards.
const _segmentHighlight = Color(0xffeeeef2);
const _segmentInk = Color(0xff19191d);
const _segmentTrack = Color(0xff2b2b30);

/// Expand the hit area inside a gesture detector without enlarging its ink.
class _TapArea extends StatelessWidget {
  const _TapArea(this.child);
  final Widget child;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
    child: Align(widthFactor: 1, heightFactor: 1, child: child),
  );
}

/// Single selection with a continuous, draggable indicator.
class _Segments extends StatelessWidget {
  const _Segments(
    this.names,
    this.index,
    this.pick, {
    this.reduce = false,
    this.flat = false,
    this.glass = false,
    this.height = 43,
    this.touchHeight,
    this.itemKey,
    super.key,
  });
  final List<String> names;
  final int index;
  final bool reduce, flat, glass;
  final double height;
  final double? touchHeight;
  final Key Function(int)? itemKey;
  final ValueChanged<int> pick;
  @override
  Widget build(BuildContext context) {
    final n = names.length;
    final style = _ControlStyle.of(context);
    final still =
        reduce ||
        style?.reduce == true ||
        MediaQuery.disableAnimationsOf(context);
    final lens = style?.glass ?? false;
    final duration = Duration(milliseconds: still ? 0 : 235);
    final high = MediaQuery.highContrastOf(context);
    final contrast = (glass || context.dark) && !flat;
    final curvature = height * (glass ? .5 : .43);
    // Let adjacent buttons use the full row as a touch target, with
    // independent insets for the track and thumb.
    return SizedBox(
      height: touchHeight ?? height,
      child: LayoutBuilder(
        builder: (ctx, box) {
          final w = box.maxWidth / n;
          final inset = math.max(0.0, (box.maxHeight - height) / 2);
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onHorizontalDragUpdate: (d) {
              final next = (d.localPosition.dx / w).floor().clamp(0, n - 1);
              if (index != next) pick(next);
            },
            // Drive the label ink and the thumb from one continuous value.
            // Reversing a drag starts at the current thumb, not the old index.
            child: TweenAnimationBuilder<double>(
              duration: duration,
              tween: Tween(end: index.toDouble()),
              curve: Curves.easeOutCubic,
              builder: (ctx, position, _) {
                final selected = contrast ? _segmentInk : context.text;
                Color ink(int i) {
                  final delta = (position - i).abs();
                  final t = contrast
                      ? unit((.62 - delta) * 5)
                      : unit(1 - delta);
                  return mix(
                    glass
                        ? Colors.white
                        : high
                        ? context.text
                        : context.secondary,
                    selected,
                    t,
                  );
                }

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    if (!flat)
                      Positioned(
                        top: inset,
                        bottom: inset,
                        left: 0,
                        right: 0,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: glass
                                ? (high
                                      ? _segmentTrack
                                      : const Color(0x52091221))
                                : context.dark
                                ? _segmentTrack
                                : context.text.withValues(alpha: .069),
                            borderRadius: BorderRadius.circular(curvature),
                          ),
                          child: glass && lens && !high
                              ? const CustomPaint(
                                  foregroundPainter: _GlassRim(true),
                                )
                              : null,
                        ),
                      ),
                    if (index >= 0)
                      Positioned(
                        top: inset + 3,
                        bottom: inset + 3,
                        left: 3,
                        width: math.max(0, w - 6),
                        child: Transform.translate(
                          offset: Offset(w * position, 0),
                          child: flat
                              ? DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: context.text.withValues(
                                      alpha: context.dark ? .12 : .075,
                                    ),
                                    borderRadius: BorderRadius.circular(
                                      height * .35,
                                    ),
                                  ),
                                )
                              : !lens
                              ? DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: context.dark && !glass
                                        ? _segmentHighlight
                                        : Colors.white,
                                    borderRadius: BorderRadius.circular(
                                      curvature - 3,
                                    ),
                                    boxShadow: const [
                                      BoxShadow(
                                        color: Color(0x15112747),
                                        offset: Offset(0, 1),
                                        blurRadius: 3,
                                      ),
                                    ],
                                  ),
                                )
                              : _GlassSelection(
                                  fill: context.dark && !glass
                                      ? _segmentHighlight
                                      : Colors.white,
                                  dark: false,
                                  radius: curvature - 3,
                                  direction: still
                                      ? 0
                                      : (index - position).clamp(-1.0, 1.0),
                                ),
                        ),
                      ),
                    Row(
                      children: [
                        for (int i = 0; i < n; i++)
                          Expanded(
                            child: Semantics(
                              container: true,
                              selected: index == i,
                              button: true,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                key: itemKey?.call(i),
                                onTap: () => pick(i),
                                child: Center(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    child: fitText(
                                      context.uiLabel(names[i]),
                                      type(
                                        flat
                                            ? 13
                                            : glass
                                            ? 15
                                            : 14,
                                        weight: glass ? strong : semibold,
                                        color: ink(i),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _Button extends StatefulWidget {
  const _Button(
    this.title,
    this.tap, {
    this.icon,
    this.primary = false,
    this.danger = false,
    this.fill = false,
    this.small = false,
    this.fg,
    super.key,
  });
  final String title;
  final VoidCallback? tap;
  final IconData? icon;
  final bool primary, danger, fill, small;
  final Color? fg;
  @override
  State<_Button> createState() => _ButtonState();
}

class _ButtonState extends State<_Button> {
  bool pressed = false;
  @override
  Widget build(BuildContext context) {
    final w = widget;
    final accent = context.dark
        ? const Color(0xffff8873)
        : const Color(0xffc63d2b);
    final fg =
        w.fg ??
        (w.primary
            ? context.sheet
            : w.danger
            ? accent
            : context.text);
    return Semantics(
      button: true,
      enabled: w.tap != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: w.tap,
        onTapDown: (_) => setState(() => pressed = true),
        onTapUp: (_) => setState(() => pressed = false),
        onTapCancel: () => setState(() => pressed = false),
        child: AnimatedScale(
          scale: pressed && w.tap != null ? .97 : 1.0,
          duration: const Duration(milliseconds: 95),
          child: Opacity(
            opacity: w.tap == null ? .4 : 1,
            child: Container(
              alignment: w.fill ? Alignment.center : null,
              constraints: BoxConstraints(
                minHeight: w.small ? 36 : 48,
                minWidth: 44,
              ),
              padding: EdgeInsets.symmetric(horizontal: w.small ? 13 : 18),
              decoration: BoxDecoration(
                color: w.primary
                    ? (w.danger ? accent : context.text)
                    : w.danger
                    ? accent.withValues(alpha: .09)
                    : context.text.withValues(
                        alpha: context.dark ? .083 : .057,
                      ),
                borderRadius: BorderRadius.circular(w.small ? 22 : 17),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (w.icon != null) ...[
                    Icon(w.icon, size: w.small ? 16 : 20, color: fg),
                    const SizedBox(width: 5),
                  ],
                  Flexible(
                    child: fitText(
                      context.uiLabel(w.title),
                      type(w.small ? 13.5 : 15.5, color: fg, weight: semibold),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Fold extends StatelessWidget {
  const _Fold({
    required this.open,
    required this.child,
    required this.reduce,
    this.onEnd,
  });
  final VoidCallback? onEnd;
  final bool open, reduce;
  final Widget child;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    duration: Duration(milliseconds: reduce ? 0 : 350),
    curve: Curves.easeInOutCubicEmphasized,
    tween: Tween(end: open ? 1 : 0),
    onEnd: onEnd,
    child: child,
    builder: (_, t, c) {
      if (t == 0) return const SizedBox.shrink();
      return ClipRect(
        child: Align(
          alignment: Alignment.topCenter,
          heightFactor: t,
          child: IgnorePointer(
            ignoring: !open,
            child: Opacity(opacity: unit(t * 1.35), child: c),
          ),
        ),
      );
    },
  );
}

Widget _rule(BuildContext context, {double indent = 0}) => Container(
  margin: EdgeInsets.symmetric(horizontal: indent),
  height: .65,
  color: context.text.withValues(alpha: .095),
);

// A command performs an action. A single selection marks only its current
// value. Neither should show the disclosure arrow used by navigation rows.
class _MenuItem extends StatelessWidget {
  const _MenuItem(
    this.label,
    this.pick, {
    super.key,
    this.selected,
    this.icon,
    this.danger = false,
  });
  final String label;
  final VoidCallback pick;
  final bool? selected;
  final IconData? icon;
  final bool danger;
  @override
  Widget build(BuildContext context) {
    final ink = danger
        ? (context.dark ? const Color(0xffff8682) : const Color(0xffbf3030))
        : context.text;
    return Semantics(
      selected: selected,
      button: true,
      inMutuallyExclusiveGroup: selected != null,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(15),
          onTap: pick,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            constraints: const BoxConstraints(minHeight: 52),
            child: Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 20, color: ink),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Text(
                    label,
                    style: type(
                      16,
                      color: ink,
                      weight: selected == true ? strong : FontWeight.w500,
                    ),
                  ),
                ),
                if (selected != null)
                  SizedBox(
                    width: 28,
                    child: selected == true
                        ? Icon(
                            Icons.check_rounded,
                            size: 22,
                            color: context.link,
                          )
                        : null,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option(
    this.name,
    this.tap, {
    this.icon,
    this.value = '',
    this.flag,
    this.danger = false,
    this.leading,
    super.key,
  });
  final String name, value;
  final VoidCallback? tap;
  final bool? flag;
  final IconData? icon;
  final bool danger;
  final Widget? leading;
  @override
  Widget build(BuildContext context) {
    final color = danger ? context.accent : context.text;
    return Semantics(
      button: true,
      toggled: flag,
      enabled: tap != null,
      child: GestureDetector(
        onTap: tap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          constraints: const BoxConstraints(minHeight: 54),
          padding: const EdgeInsets.fromLTRB(14, 9, 13, 9),
          child: Row(
            children: [
              if (leading != null || icon != null) ...[
                leading ?? Icon(icon, size: 21, color: color),
                const SizedBox(width: 11),
              ],
              Expanded(
                flex: value.isEmpty ? 1 : 5,
                child: fitText(
                  name,
                  type(15.5, color: color, weight: semibold),
                  alignment: Alignment.centerLeft,
                ),
              ),
              const SizedBox(width: 7),
              if (value.isNotEmpty)
                Flexible(
                  flex: 4,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: fitText(value, type(13.5, color: context.secondary)),
                  ),
                ),
              if (flag != null)
                _Toggle(flag!)
              else if (tap != null && !danger)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    size: 19,
                    color: context.secondary,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Toggle extends StatelessWidget {
  const _Toggle(this.on);
  final bool on;
  @override
  Widget build(BuildContext context) {
    final t = Duration(
      milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 195,
    );
    return AnimatedContainer(
      duration: t,
      width: context.classic ? 51 : 44,
      height: context.classic ? 30 : 27,
      padding: const EdgeInsets.all(2.4),
      decoration: BoxDecoration(
        color: on
            ? (context.classic ? context.link : context.positive)
            : context.secondary.withValues(alpha: context.classic ? .43 : .28),
        borderRadius: BorderRadius.circular(15),
      ),
      child: AnimatedAlign(
        duration: t,
        curve: Curves.easeOutCubic,
        alignment: on ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          width: context.classic ? 25 : 22,
          height: context.classic ? 25 : 22,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white,
            boxShadow: const [
              BoxShadow(
                color: Colors.black12,
                blurRadius: 4,
                offset: Offset(0, 1),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(
    this.items, {
    this.title,
    this.note,
    this.space = 15,
    this.lineInset,
  });
  const _Section.preferences(
    List<Widget> items, {
    String? title,
    String? note,
    double space = 15,
  }) : this(items, title: title, note: note, space: space, lineInset: 50);
  final List<Widget> items;
  final String? title, note;
  final double space;
  final double? lineInset;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: space),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(7, 5, 6, 9),
            child: Text(
              context.uiLabel(title!),
              style: type(13, weight: semibold, color: context.secondary),
            ),
          ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: context.surface,
            borderRadius: BorderRadius.circular(context.classic ? 23 : 19),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (int i = 0; i < items.length; i++) ...[
                if (!context.classic && i > 0) _rule(context, indent: 14),
                if (context.classic && i > 0 && lineInset != null)
                  Padding(
                    padding: EdgeInsets.only(left: lineInset!),
                    child: Divider(
                      height: 0.5,
                      thickness: 0.5,
                      color: context.text.withValues(alpha: .10),
                    ),
                  ),
                items[i],
              ],
            ],
          ),
        ),
        if (note != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(7, 8, 6, 0),
            child: Text(
              note!,
              style: type(12.5, height: 1.45, color: context.secondary),
            ),
          ),
      ],
    ),
  );
}

class _Input extends StatelessWidget {
  const _Input(
    this.hint,
    this.change, {
    this.initial = '',
    this.focus = false,
    this.numeric = false,
    this.hidden = false,
    this.max = 48,
    this.icon,
    super.key,
  });
  final String hint, initial;
  final IconData? icon;
  final ValueChanged<String> change;
  final bool focus, numeric, hidden;
  final int max;
  @override
  Widget build(BuildContext context) => TextFormField(
    initialValue: initial,
    autofocus: focus,
    onChanged: change,
    maxLength: max,
    obscureText: hidden,
    autocorrect: !hidden && !numeric,
    enableSuggestions: !hidden && !numeric,
    keyboardType: numeric
        ? const TextInputType.numberWithOptions(decimal: true, signed: true)
        : TextInputType.text,
    style: type(16, weight: semibold),
    textInputAction: TextInputAction.done,
    decoration: InputDecoration(
      hintText: hint,
      counterText: '',
      hintStyle: type(15, color: context.secondary),
      filled: true,
      fillColor: context.surface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      prefixIcon: icon == null
          ? null
          : Icon(icon, size: 20, color: context.secondary),
      contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 16),
    ),
  );
}

extension _Forms on _OverviewState {
  Future<bool> confirmAction(
    String title,
    String message, {
    String action = '确定',
    bool danger = false,
  }) async {
    final ok = await panel<bool>(
      title,
      (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (message.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 22),
              child: Text(
                message,
                style: type(15, color: ctx.secondary, height: 1.5),
              ),
            ),
          Row(
            children: [
              Expanded(
                child: _Button('取消', () => Navigator.pop(ctx), fill: true),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _Button(
                  action,
                  () => Navigator.pop(ctx, true),
                  fill: true,
                  primary: true,
                  danger: danger,
                ),
              ),
            ],
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<T?> choice<T>(
    String title,
    Iterable<(T, String)> options, {
    T? current,
  }) => panel<T>(
    title,
    (ctx) => _Section([
      for (final (value, label) in options)
        _MenuItem(
          label,
          () => Navigator.pop(ctx, value),
          selected: value == current,
        ),
    ]),
  );

  Future<T?> actions<T>(
    String title,
    List<(T, String, IconData)> commands, {
    T? destructive,
  }) => panel<T>(
    title,
    (ctx) => _Section([
      for (final (value, label, icon) in commands)
        _MenuItem(
          label,
          () => Navigator.pop(ctx, value),
          icon: icon,
          danger: value == destructive,
        ),
    ]),
  );

  Future<String?> input(
    String title, {
    String initial = '',
    String? hint,
    bool numeric = false,
    bool obscure = false,
    bool protectAmount = false,
    int max = 48,
    String confirmLabel = '保存',
    String? Function(String)? check,
    String? note,
  }) async {
    String value = initial;
    bool edited = false;
    String? error;
    return panel<String>(
      title,
      (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (protectAmount && hidden && !edited && value.isNotEmpty)
              _Button(
                '重新输入金额',
                () => refresh(() {
                  value = '';
                  edited = true;
                }),
                fill: true,
              )
            else
              _Input(
                hint ?? title,
                (s) {
                  value = s;
                  edited = true;
                },
                initial: value,
                focus: true,
                numeric: numeric,
                hidden: obscure,
                max: max,
              ),
            if (note != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(5, 10, 5, 3),
                child: Text(
                  note,
                  style: type(13, color: ctx.secondary, height: 1.45),
                ),
              ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(error!, style: type(14, color: ctx.accent)),
              ),
            const SizedBox(height: 15),
            _Button(
              confirmLabel,
              () {
                if (protectAmount && hidden && !edited) {
                  Navigator.pop(ctx);
                  return;
                }
                final err = check?.call(value.trim());
                if (err != null) {
                  refresh(() => error = err);
                  return;
                }
                Navigator.pop(ctx, value.trim());
              },
              primary: true,
              fill: true,
            ),
          ],
        ),
      ),
    );
  }
}
