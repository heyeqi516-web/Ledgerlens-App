part of 'main.dart';

extension _SetupChecklist on _OverviewState {
  Widget setupHint() {
    if (_setupReminders.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          key: const Key('setup-list'),
          onPressed: setupPage,
          style: TextButton.styleFrom(
            foregroundColor: context.text,
            backgroundColor: context.link.withValues(
              alpha: context.dark ? .13 : .075,
            ),
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(17),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  context.uiLabel('待设置项'),
                  style: type(15, weight: semibold),
                ),
              ),
              const SizedBox(width: 8),
              const DecoratedBox(
                key: Key('setup-dot'),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0xffee394b),
                ),
                child: SizedBox.square(dimension: 8),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> setupPage() async {
    // An existing key can also have been saved with online replies disabled.
    // Check only its presence, never fetch a secret or start a request.
    if (!_configured(_Setup.api) && prefs.containsKey('provider')) {
      final root = online.root;
      final exists = await savedKey(root);
      if (!mounted) return;
      if (exists && root == online.root) {
        setPreference(_Setup.api.confirmed, true);
      }
    }
    // A single page can complete several tasks, e.g. network and rates.
    // Keep all of them available to revisit until the checklist is closed.
    final session = _pending.toSet();
    await preferenceScreen('待设置项', (ctx, refresh) {
      final paused = _pauseLabel;
      final pending = _pending.toSet();
      final groups = <_SetupGroup, List<_Setup>>{};
      final dismissed = <_Setup>[];
      for (final task in _available) {
        if (pending.contains(task) || session.contains(task)) {
          (groups[task.group] ??= []).add(task);
        } else if (prefs[task.skip] == true && !_configured(task)) {
          dismissed.add(task);
        }
      }

      void pause(int days) {
        tick();
        _pauseSetup(days);
        refresh();
      }

      Widget item(_Setup task) {
        final checked = !pending.contains(task);
        final icon = checked ? Icons.check_rounded : task.icon;
        final iconKey = checked ? Key('setup-checked-${task.name}') : null;
        final control = task.control;
        void complete() {
          if (!mounted || !ctx.mounted) return;
          session.add(task);
          if (!_configured(task)) _setSetupSkipped([task], true);
          refresh();
        }

        return Semantics(
          key: Key('setup-${task.name}'),
          hint: checked ? (ctx.english ? 'Reviewed' : '已查看') : null,
          child: control != null
              ? _lookRow(control, complete, icon: icon, iconKey: iconKey)
              : _ServiceRow(
                  task.label,
                  () async {
                    await _openSetup(task);
                    complete();
                  },
                  icon: icon,
                  iconKey: iconKey,
                  value: _value(ctx, task),
                ),
        );
      }

      return [
        Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: paused != null
              ? _Button(
                  '恢复提醒',
                  () => pause(0),
                  fill: true,
                  icon: LucideIcons.bell,
                  key: const Key('setup-resume'),
                )
              : pending.isEmpty
              ? Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(LucideIcons.circle_check, color: ctx.link, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      ctx.uiLabel('清单已完成'),
                      style: type(16, color: ctx.text, weight: semibold),
                    ),
                  ],
                )
              : LayoutBuilder(
                  builder: (ctx, box) {
                    final stacked =
                        box.maxWidth <
                        (ctx.english ? 420 : 312) *
                            MediaQuery.textScalerOf(ctx).scale(15.5) /
                            15.5;
                    final buttons = [
                      _Button(
                        '7 天后提醒',
                        () => pause(7),
                        icon: Icons.schedule_rounded,
                        fill: true,
                        fg: ctx.link,
                        key: const Key('setup-snooze'),
                      ),
                      _Button(
                        '不再提醒',
                        () => pause(-1),
                        icon: Icons.notifications_off_outlined,
                        fill: true,
                        key: const Key('setup-dismiss'),
                      ),
                    ];
                    return stacked
                        ? Column(
                            children: [
                              buttons.first,
                              const SizedBox(height: 8),
                              buttons.last,
                            ],
                          )
                        : Row(
                            children: [
                              Expanded(child: buttons.first),
                              const SizedBox(width: 10),
                              Expanded(child: buttons.last),
                            ],
                          );
                  },
                ),
        ),
        for (final section in groups.entries)
          _SetupPanel(
            key: ValueKey(section.key),
            group: section.key,
            tasks: section.value,
            remaining: section.value.where(pending.contains).length,
            initiallyOpen: groups.keys.first == section.key,
            ignore: () {
              tick();
              final tasks = section.value.where(pending.contains).toList();
              session.removeAll(tasks);
              _setSetupSkipped(tasks, true);
              refresh();
            },
            item: item,
            tick: tick,
            reduce: reduce,
          ),
        if (dismissed.isNotEmpty)
          _SetupPanel(
            key: const Key('setup-dismissed'),
            tasks: dismissed,
            initiallyOpen: false,
            tick: tick,
            reduce: reduce,
            item: (task) => _ServiceRow(
              task.label,
              () {
                tick();
                session.add(task);
                _setSetupSkipped([task], false);
                refresh();
              },
              icon: task.icon,
              key: Key('setup-restore-${task.name}'),
              chevron: false,
              trailing: Text(
                ctx.uiLabel('恢复'),
                style: type(14, color: ctx.link, weight: semibold),
              ),
            ),
          ),
      ];
    });
  }
}

// Keep expansion local so an interaction does not rebuild the other groups.
class _SetupPanel extends StatefulWidget {
  const _SetupPanel({
    required this.tasks,
    this.group,
    this.remaining = 0,
    this.ignore,
    required this.item,
    required this.initiallyOpen,
    required this.tick,
    required this.reduce,
    super.key,
  });
  final List<_Setup> tasks;
  final _SetupGroup? group;
  final int remaining;
  final VoidCallback? ignore;
  final Widget Function(_Setup) item;
  final VoidCallback tick;
  final bool initiallyOpen, reduce;

  @override
  State<_SetupPanel> createState() => _SetupPanelState();
}

class _SetupPanelState extends State<_SetupPanel> {
  late bool open = widget.initiallyOpen;
  bool scrollAfterOpening = false;
  void toggle() {
    widget.tick();
    setState(() {
      open = !open;
      scrollAfterOpening = open;
    });
  }

  // A group at the bottom can expand entirely below the viewport. Reveal it
  // only for a direct tap, never on first paint or a return from settings.
  void reveal() {
    if (!scrollAfterOpening) return;
    scrollAfterOpening = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !open || ModalRoute.isCurrentOf(context) != true) return;
      final scroll = Scrollable.of(context).position;
      if (scroll.isScrollingNotifier.value) return;
      final height = context.size?.height ?? 0;
      Scrollable.ensureVisible(
        context,
        alignmentPolicy: height > scroll.viewportDimension
            ? ScrollPositionAlignmentPolicy.explicit
            : ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration: widget.reduce
            ? Duration.zero
            : const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext ctx) {
    final section = widget.group;
    final reduce = widget.reduce;
    final count = widget.remaining;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: ctx.surface,
          borderRadius: BorderRadius.circular(21),
        ),
        child: Column(
          children: [
            Semantics(
              expanded: open,
              child: _ServiceRow(
                section?.title ?? '恢复单项提醒',
                toggle,
                key: Key('setup-group-${section?.name ?? 'dismissed'}'),
                icon: section?.icon ?? Icons.history_rounded,
                chevron: false,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (section != null && count > 0) ...[
                      TextButton(
                        key: Key('setup-ignore-${section.name}'),
                        style: TextButton.styleFrom(
                          foregroundColor: ctx.text,
                          backgroundColor: ctx.text.withValues(
                            alpha: ctx.dark ? .10 : .065,
                          ),
                          minimumSize: const Size(48, 30),
                          tapTargetSize: MaterialTapTargetSize.padded,
                          shape: const StadiumBorder(),
                          maximumSize: Size(
                            (MediaQuery.sizeOf(ctx).width / 2 - 96).clamp(
                              48.0,
                              96.0,
                            ),
                            double.infinity,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                        ),
                        onPressed: widget.ignore,
                        child: Semantics(
                          label: ctx.uiLabel(section.title),
                          child: fitText(
                            ctx.uiLabel('忽略'),
                            type(13.5, weight: semibold),
                          ),
                        ),
                      ),
                      const SizedBox(width: 9),
                      Semantics(
                        key: Key('setup-remaining-${section.name}'),
                        label: ctx.english ? '$count remaining' : '剩余 $count 项',
                        excludeSemantics: true,
                        child: Text(
                          '$count',
                          style: type(
                            15,
                            color: ctx.secondary,
                            weight: semibold,
                          ),
                        ),
                      ),
                    ] else if (section != null)
                      SizedBox(
                        height: 48,
                        child: Icon(
                          Icons.check_rounded,
                          key: Key('setup-done-${section.name}'),
                          color: ctx.positive,
                          size: 20,
                        ),
                      ),
                    const SizedBox(width: 4),
                    AnimatedRotation(
                      turns: open ? .25 : 0,
                      duration: Duration(milliseconds: reduce ? 0 : 220),
                      curve: Curves.easeOutCubic,
                      child: Icon(
                        Icons.chevron_right_rounded,
                        color: ctx.secondary,
                        size: 19,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            _Fold(
              open: open,
              reduce: reduce,
              onEnd: reveal,
              child: Builder(
                builder: (context) => Column(
                  children: [
                    for (final task in widget.tasks) ...[
                      Divider(
                        indent: 50,
                        height: .5,
                        thickness: .5,
                        color: ctx.text.withValues(alpha: .09),
                      ),
                      widget.item(task),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PendingCount extends StatelessWidget {
  const _PendingCount(this.count) : assert(count > 0);
  final int count;

  @override
  Widget build(BuildContext context) => Semantics(
    label: context.english ? '$count remaining' : '剩余 $count 项',
    excludeSemantics: true,
    child: Container(
      key: const Key('setup-count'),
      constraints: BoxConstraints(
        minWidth: math.max(
          20,
          MediaQuery.textScalerOf(context).scale(12.5) * 1.18 + 4,
        ),
        minHeight: 20,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: const ShapeDecoration(
        color: Color(0xffd32d40),
        shape: StadiumBorder(),
      ),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          '$count',
          style: type(12.5, color: Colors.white, weight: strong),
        ),
      ),
    ),
  );
}
