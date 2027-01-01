part of 'main.dart';

/// Only presets follow the clock. A range imported from the calendar
/// stays on the dates the user chose, even when the pay cycle changes.
typedef _StudioPeriod = ({DaySpan days, Period? preset});
const _flowNames = ['支出', '收入', '结余'];

extension _DatesInReport on _ReportSelection {
  _StudioPeriod get currentRange => (days: span, preset: chosenPeriod);
  _StudioPeriod get openingRange => (days: initial, preset: initialPeriod);
  void chooseRange(_StudioPeriod next) {
    chosenPeriod = next.preset;
    select(next.days);
    edge = 0;
  }

  void selectFlow(int i) {
    if (view == i) return;
    net = i == 2;
    flow = i == 1 ? Flow.income : Flow.expense;
    selected = selectionLabel = null;
  }
}

extension _StudioPreferences on _OverviewState {
  String get reportPrefKey =>
      book.demo ? 'studio.report.demo' : 'studio.report.local';
  void rememberStatement() {
    // No money, category labels, merchant names or account IDs go into
    // preferences. A drag writes only once, when the user lifts the finger.
    final w = window;
    prefs[reportPrefKey] = {
      'section': w.section,
      'graph': w.graph,
      'by': w.dimension,
      'pie': w.pie,
      'view': w.view,
      'compare': w.comparison,
      if (w.chosenPeriod case final Period period)
        'preset': period.name
      else ...{
        'first': stamp(dateAt(w.start)),
        'last': stamp(dateAt(w.end)),
      },
    };
    if (widget.library != null) unawaited(persist(settingsOnly: true));
  }

  void restoreStudioStatement() {
    final map = prefs[reportPrefKey];
    if (map is! Map) return;
    int choice(String key, int count) {
      final i = map[key];
      return i is int && i >= 0 && i < count ? i : 0;
    }

    final p = Period.values.where((p) => p.name == map['preset']).firstOrNull;
    DaySpan? d;
    if (p != null) {
      d = book.rangeFor(p).within(firstDay, lastDay);
    } else if (map['first'] is String && map['last'] is String) {
      final start = parseDate(map['first'] as String),
          end = parseDate(map['last'] as String);
      if (start != null && end != null && start <= end) d = DaySpan(start, end);
    }
    if (d != null) window.reset(d.start, d.end, Flow.expense, preset: p);
    window
      ..section = choice('section', 4)
      ..graph = choice('graph', 4)
      ..dimension = choice('by', 3)
      ..comparison = choice('compare', 3)
      ..pie = map['pie'] == true
      ..selectFlow(choice('view', 3));
  }
}

extension _StudioStatement on _StatementPageState {
  void configure(VoidCallback change, {bool save = true, bool pulse = true}) {
    if (!mounted || !host.mounted) return;
    if (pulse) host.tick();
    updateStatement(change);
    if (save) host.rememberStatement();
  }

  void commitRange(_StudioPeriod next) {
    if (next == window.currentRange) return;
    configure(() => window.chooseRange(next), pulse: false);
  }

  Future<void> chooseStudioPeriod() async {
    if (!mounted) return;
    host.press();
    final value = await showModalBottomSheet<_StudioPeriod>(
      context: context,
      backgroundColor: context.surface,
      enableDrag: false,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 620),
      sheetAnimationStyle: still ? AnimationStyle.noAnimation : null,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
      clipBehavior: Clip.antiAlias,
      builder: (ctx) => _StudioPicker(
        host: host,
        entry: window.currentRange,
        reset: window.openingRange,
      ),
    );
    if (value != null && mounted) commitRange(value);
  }

  void quickPeriod(Period p) {
    final next = book.rangeFor(p).within(firstDay, lastDay);
    host.tick();
    commitRange((days: next, preset: p));
  }

  Future<void> recentStudio() async {
    final p = await sheet<Period>(
      (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final p in [Period.seven, Period.thirty, Period.ninety])
            action(
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 6, 24, 10),
                child: SizedBox(
                  height: 50,
                  child: Row(
                    children: [
                      Expanded(
                        child: fitText(
                          '最近 ${p.label}',
                          type(17, weight: strong),
                          alignment: Alignment.centerLeft,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: fitText(
                          p.at(0).label,
                          type(14, color: ctx.secondary),
                          alignment: Alignment.centerRight,
                        ),
                      ),
                      if (p == window.chosenPeriod) ...[
                        const SizedBox(width: 8),
                        Icon(Icons.check_rounded, size: 18, color: ctx.link),
                      ],
                    ],
                  ),
                ),
              ),
              () => Navigator.pop(ctx, p),
              key: 'recent-${p.name}',
            ),
          const SizedBox(height: 16),
        ],
      ),
    );
    if (p != null && mounted) quickPeriod(p);
  }

  Widget studioReportTitle() {
    final d = window.chosenPeriod;
    final recent =
        d == Period.seven || d == Period.thirty || d == Period.ninety;
    final back = host.history.isNotEmpty;
    final changed = window.currentRange != window.openingRange;
    return Padding(
      padding: EdgeInsets.fromLTRB(back ? 6 : 20, 9, 16, 7),
      child: Row(
        children: [
          if (back)
            ActionIcon(
              Icons.arrow_back_ios_new_rounded,
              '回到来源',
              host.goBack,
              size: 19,
              extent: 40,
              key: const Key('g-report-back'),
            ),
          Expanded(
            child: fitText(
              '报告',
              type(31, weight: strong, spacing: -.65, color: context.text),
              alignment: Alignment.centerLeft,
            ),
          ),
          if (changed)
            ActionIcon(
              Icons.restart_alt_rounded,
              '重置区间',
              () {
                host.tick();
                commitRange(window.openingRange);
              },
              fg: context.link,
              size: 21,
              extent: 40,
              key: const Key('g-report-reset'),
            ),
          const SizedBox(width: 9),
          Expanded(
            flex: 2,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                for (final isRecent in [true, false]) ...[
                  if (!isRecent) const SizedBox(width: 6),
                  Flexible(
                    child: _SoftAction(
                      isRecent
                          ? recent
                                ? '近 ${d!.label}'
                                : '最近'
                          : '自选',
                      isRecent ? recentStudio : chooseStudioPeriod,
                      icon: isRecent
                          ? Icons.history_rounded
                          : Icons.calendar_today_outlined,
                      primary: isRecent ? recent : d == null,
                      key: Key(isRecent ? 'g-recent' : 'g-custom'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget studioCover() {
    final active = window.chosenPeriod;
    const picks = [Period.week, Period.month, Period.quarter, Period.year];
    return Column(
      children: [
        studioReportTitle(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: _Segments(
            const ['本周', '本月', '本季', '今年'],
            active == null ? -1 : picks.indexOf(active),
            (i) => quickPeriod(picks[i]),
            reduce: still,
            height: 39,
            key: const Key('g-presets'),
          ),
        ),
        this.paper(
          _StudioWindow(
            key: const Key('g-window'),
            host: host,
            choice: window.currentRange,
            reset: window.openingRange,
            revision: window.revision,
            changed: commitRange,
            open: chooseStudioPeriod,
            view: window.view,
            showFlow: (i) {
              if (i != window.view) {
                configure(() => window.selectFlow(i));
              } else {
                final label = _flowNames[i];
                detailSheet(
                  '${window.span.label} · $label',
                  () => host.stats.rows(
                    window.span,
                    flow: window.net ? null : window.flow,
                  ),
                  net: window.net,
                );
              }
            },
            comparison: studioCompareLink(),
          ),
          key: 'studio-overview',
          pad: const EdgeInsets.fromLTRB(10, 5, 10, 5),
          gap: 12,
        ),
      ],
    );
  }

  Widget studioReport(List<ClassicInsight> ideas, bool seeking) {
    final r = report;
    final layout = <Widget Function()>[
      studioCover,
      studioReportTabs,
      studioReportContent,
      if (!window.net &&
          (r.units.length > 1 ||
              r.units.any((e) => e.code != book.base || e.notQuoted > 0)))
        currenciesCard,
      if (r.transfers.isNotEmpty) transfers,
      if (!r.incoming && r.fixed.isNotEmpty) fixed,
      ..._adviceSections(ideas),
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            night ? const Color(0xff162238) : const Color(0xffedf4fc),
            context.sheet,
            context.sheet,
          ],
          stops: const [0, .61, 1],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: ListView.builder(
          key: const PageStorageKey('studio-report'),
          controller: host.pages[3],
          padding: EdgeInsets.only(
            bottom: 110 + MediaQuery.paddingOf(context).bottom,
          ),
          scrollCacheExtent: seeking
              ? const ScrollCacheExtent.pixels(5500)
              : const ScrollCacheExtent.pixels(105),
          itemCount: layout.length,
          itemBuilder: (ctx, i) => layout[i](),
        ),
      ),
    );
  }

  Widget studioReportTabs() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
    child: _Segments(
      const ['趋势', '构成', '排名', '预算'],
      window.section,
      (i) {
        if (i != window.section) configure(() => window.section = i);
      },
      reduce: still,
      height: 41,
      key: const Key('g-sections'),
    ),
  );

  Widget studioReportContent() => switch (window.section) {
    0 => studioTrend(),
    3 => studioBudget(),
    _ => studioComposition(ranking: window.section == 2),
  };
}
