part of 'main.dart';

/// A tab owns its scroll position and rendered content. Moving between tabs
/// keeps that work alive. Offstage tabs never receive input or tickers.
class _ClassicPages extends StatefulWidget {
  const _ClassicPages(this.host, this.index, this.reduced);
  final _OverviewState host;
  final int index;
  final bool reduced;

  @override
  State<_ClassicPages> createState() => _ClassicPagesState();
}

class _ClassicPagesState extends State<_ClassicPages>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  _OverviewState get owner => widget.host;
  late final progress = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 296),
    value: 1,
  )..addStatusListener(endSwitch);

  final cache = <int, ({Object stamp, Widget child})>{};
  final leaving = <int, Animation<Offset>>{};
  Animation<Offset> arrival = const AlwaysStoppedAnimation(Offset.zero);
  // Only prime the first viewport of a tab. Never run a whole series of
  // layouts on launch or schedule a prime pass while the user is swiping.
  // Use the installed scheduling path for the isolated device benchmark.
  bool get primeEnabled =>
      owner.widget.library != null ||
      const bool.fromEnvironment('LEDGER_PROBE');
  int? warming;
  bool trimmed = false;
  final prepared = <int>{};
  Timer? idle;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !primeEnabled) return;
      schedulePrime();
    });
  }

  bool get canPrime =>
      mounted &&
      !trimmed &&
      widget.index == 0 &&
      leaving.isEmpty &&
      !owner.position.isAnimating &&
      !owner.interacting &&
      !(owner.scroll.hasClients &&
          owner.scroll.position.isScrollingNotifier.value) &&
      ModalRoute.isCurrentOf(context) != false &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  void schedulePrime() {
    if (!primeEnabled ||
        trimmed ||
        widget.index != 0 ||
        warming != null ||
        idle != null) {
      return;
    }
    final i = const [
      1,
      3,
      4,
    ].where((i) => !prepared.contains(i) && !cache.containsKey(i)).firstOrNull;
    if (i == null) return;
    idle = Timer(const Duration(milliseconds: 155), () {
      idle = null;
      if (!canPrime || cache.containsKey(i)) {
        // A first-touch scroll may outlast the idle timeout. Retry only once
        // the next rendered frame finds the home page idle.
        if (mounted && widget.index == 0 && !trimmed) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted &&
                widget.index == 0 &&
                !trimmed &&
                !owner.interrupted) {
              schedulePrime();
            }
          });
        }
        return;
      }
      prepared.add(i);
      setState(() {
        cache[i] = makePage(i);
        warming = i;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || warming != i) return;
        setState(() => warming = null);
        schedulePrime();
      });
    });
  }

  @override
  void didHaveMemoryPressure() {
    if (!mounted) return;
    setState(() {
      idle?.cancel();
      idle = null;
      trimmed = true;
      warming = null;
      leaving.clear();
      progress.value = 1;
      cache.removeWhere((key, _) => key != widget.index);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    idle?.cancel();
    progress.dispose();
    super.dispose();
  }

  void endSwitch(AnimationStatus status) {
    if (status != AnimationStatus.completed || leaving.isEmpty || !mounted) {
      return;
    }
    setState(leaving.clear);
    schedulePrime();
  }

  @override
  void didUpdateWidget(_ClassicPages oldWidget) {
    super.didUpdateWidget(oldWidget);
    warming = null;
    if (oldWidget.index != widget.index) {
      idle?.cancel();
      idle = null;
      if (!widget.reduced && cache.containsKey(oldWidget.index)) {
        // Retarget the strip from its actual painted coordinates. Even a
        // third tap can leave both partially visible pages in motion.
        final offsets = <int, double>{
          oldWidget.index: arrival.value.dx,
          for (final e in leaving.entries)
            if (e.value.value.dx.abs() < 1 && cache.containsKey(e.key))
              e.key: e.value.value.dx,
        };
        final side = (widget.index - oldWidget.index).sign;
        final distance =
            offsets.remove(widget.index) ??
            (side > 0
                ? offsets.values.reduce(math.max) + 1
                : offsets.values.reduce(math.min) - 1);
        final curve = CurveTween(curve: const Cubic(.26, .07, .22, 1));
        Animation<Offset> slide(double dx) => Tween<Offset>(
          begin: Offset(dx, 0),
          end: Offset(dx - distance, 0),
        ).chain(curve).animate(progress);
        leaving.clear();
        for (final e in offsets.entries) {
          leaving[e.key] = slide(e.value);
        }
        arrival = slide(distance);
        progress.duration = Duration(
          milliseconds: (296 * distance.abs()).round().clamp(100, 350),
        );
        progress.forward(from: 0);
      } else {
        leaving.clear();
        progress.value = 1;
      }
    } else {
      // A state change at the active page may include a sheet selection,
      // text size, theme or inline edit. Let Flutter update that subtree.
      cache.remove(widget.index);
      if (widget.reduced) {
        leaving.clear();
        progress.value = 1;
      }
    }
  }

  Object stamp(int index) {
    final window = owner._visibleReport;
    return (
      owner.book,
      owner.book.revision,
      owner.hidden,
      owner.prefs['insights'],
      owner.reduced,
      index == 0 ? owner.widget.stock : null,
      owner.widget.mode,
      owner.viewEpoch,
      switch (index) {
        0 => (owner.month, Object.hashAll(owner.unveiled)),
        1 => owner.calendarTarget,
        3 => (
          window,
          window.revision,
          window.flow,
          window.net,
          window.dimension,
        ),
        _ => (owner.account, Object.hashAll(owner.unveiled)),
      },
    );
  }

  ({Object stamp, Widget child}) makePage(int i) {
    final content = LayoutBuilder(
      builder: (ctx, box) {
        if (i == 1) {
          return KeyedSubtree(
            key: ValueKey(owner.calendarTarget),
            child: owner.classicCalendar(progress),
          );
        }
        if (i == 3) return owner.classicReport();
        if (i == 4) return owner.classicWallet();
        owner.faces.clear();
        final padding = MediaQuery.paddingOf(ctx);
        return owner.classicOverview(
          box,
          padding.top,
          padding.bottom,
          owner.studio ? const <Entry>[] : owner.stats.rows(owner.summarySpan),
        );
      },
    );
    return (stamp: stamp(i), child: RepaintBoundary(child: content));
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.index;
    if (_revealAdvice[owner] == true) cache.remove(3);
    cache.removeWhere((i, page) => page.stamp != stamp(i));
    cache.putIfAbsent(current, () => makePage(current));
    // Never resurrect a stale page after a mask, book or account change.
    if (leaving.keys.any((i) => !cache.containsKey(i))) {
      leaving.clear();
      arrival = const AlwaysStoppedAnimation(Offset.zero);
    }
    final prime =
        warming != null &&
        current == 0 &&
        cache.containsKey(warming) &&
        leaving.isEmpty;
    // Translate two cached layers together. Neither page fades through
    // the background and the dock stays in screen coordinates.
    return Stack(
      fit: StackFit.expand,
      children: [
        for (final i in [
          ...cache.keys.where((i) => i != current),
          current,
        ]) ...[
          if (prime && i == current) ColoredBox(color: context.sheet),
          Offstage(
            key: ValueKey('classic-tab-$i'),
            offstage:
                i != current &&
                !leaving.containsKey(i) &&
                !(prime && i == warming),
            child: TickerMode(
              enabled: i == current,
              child: ExcludeFocus(
                excluding: i != current,
                child: ExcludeSemantics(
                  excluding: i != current,
                  child: IgnorePointer(
                    ignoring: i != current,
                    child: SlideTransition(
                      position: i == current
                          ? arrival
                          : leaving[i] ??
                                const AlwaysStoppedAnimation(Offset.zero),
                      child: cache[i]!.child,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
