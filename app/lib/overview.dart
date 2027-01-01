part of 'main.dart';

class Overview extends StatefulWidget {
  const Overview({
    super.key,
    this.library,
    this.writeStatus,
    this.brands,
    this.memoryBook,
    this.memoryPrefs,
    this.transport,
    required this.classic,
    this.studio = false,
    required this.restart,
    required this.mode,
    required this.changeMode,
    this.stock,
  });
  final Library? library;
  final BrandCache? brands;
  final LedgerBook? memoryBook;
  final Json? memoryPrefs;
  final SendJson? transport;
  final ValueNotifier<WriteStage?>? writeStatus;
  final bool classic, studio;
  final VoidCallback restart;
  final ThemeMode mode;
  final ValueChanged<ThemeMode> changeMode;
  final ui.Image? stock;
  @override
  State<Overview> createState() => _OverviewState();
}

class _OverviewState extends State<Overview>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  bool get classic => widget.classic;
  bool get studio => widget.studio;
  late LedgerBook book =
      widget.library?.book ??
      widget.memoryBook ??
      (classic
          ? LedgerBook.showcase(
            extended:
                const bool.fromEnvironment('LEDGER_LARGE_DEMO') ||
                const bool.fromEnvironment('LEDGER_PROBE'),
          )
          : SampleBook());
  final _widgetSync = _DesktopSync();
  void syncPlatform({bool afterSave = false}) {
    if (!mounted || widget.library == null) return;
    unawaited(syncWidgets(afterSave: afterSave));
    unawaited(syncReminders());
  }

  final payments = _Payments();
  int lockDelay = -1;
  bool get appLockedOnExit => lockDelay >= 0;
  Future<void> readLockDelay() async {
    try {
      final value = await device.invokeMethod<int>('lockDelay');
      if (mounted && value != null && value != lockDelay) {
        setState(() => lockDelay = value);
      }
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }

  OverlayEntry? message;
  double drawerDistance = 0;
  Future<void> externalAction({bool offerSetup = false}) async {
    if (!mounted || widget.library == null) return;
    final next = await device.invokeMethod<String>('consumeRoute');
    if (!mounted) return;
    if (next == null &&
        offerSetup &&
        ModalRoute.isCurrentOf(context) == true &&
        tab == 0) {
      await networkSetup(firstLaunch: true);
      if (mounted &&
          book.demo &&
          tab == 0 &&
          ModalRoute.isCurrentOf(context) == true) {
        setState(() => _tourOffered = true);
      }
      return;
    }
    if (next == null ||
        (!next.startsWith('bill:') &&
            !RegExp(r'^(view|edit|undo):').hasMatch(next) &&
            !const {
              'review',
              'saveFailure',
              'ledger',
              'home',
              'add',
              'plans',
              'report',
              'budget',
              'receiptImage',
            }.contains(next))) {
      return;
    }
    // Only discard read-only navigation. An unnamed form, confirmation or
    // picker is deliberately kept alive, including any partially typed input.
    const safe = {
      'preferences',
      'search',
      'receipt',
      'day-ledger',
      'calendar-year',
      'report-detail',
      'templates',
      'categories',
      'plans',
      'plan-details',
      'projection',
      'loans',
      'loan-details',
      'payment-details',
    };
    var root = false;
    var atPlans = false;
    Navigator.of(context).popUntil((route) {
      root = route.isFirst;
      atPlans = next == 'plans' && route.settings.name == 'plans';
      return root || atPlans || !safe.contains(route.settings.name);
    });
    if (atPlans) return;
    if (!root) {
      notice('请先完成当前操作');
      return;
    }
    if (next == 'receiptImage') {
      await scanReceipt(shared: true);
      return;
    }
    if (next == 'home') {
      if (tab != 0) navigate(0);
      settle(0);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && tab == 0 && scroll.hasClients) reveal(0);
      });
    } else if (next == 'add') {
      await edit(date: 0);
    } else if (next == 'saveFailure') {
      final ok = await persist();
      if (mounted) {
        notice(ok ? '账本已保存' : '仍未保存，请检查设备存储后重试');
        await plansPage();
      }
    } else if (next == 'review') {
      await paymentPage();
    } else if (RegExp(r'^(view|edit|undo):').hasMatch(next)) {
      await _openPosted(next);
    } else if (next == 'ledger') {
      navigate(1);
    } else if (next.startsWith('bill:')) {
      final key = next.substring(5);
      final split = key.lastIndexOf('@');
      final plan = split > 0 ? book.plans[key.substring(0, split)] : null;
      final due = split > 0 ? parseDate(key.substring(split + 1)) : null;
      final row =
          plan == null || due == null
              ? null
              : book.occurrences(plan, due, due).firstOrNull;
      if (row == null || row.occurrenceKey != key) {
        await plansPage();
      } else {
        await plannedDetail(row);
      }
    } else if (next == 'plans') {
      await plansPage();
    } else if (next == 'budget') {
      await inspectBudget();
    } else if (next == 'report') {
      month = presentMonth;
      report(Flow.expense);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && tab == 3) toTop(3);
      });
    }
  }

  late final Json prefs =
      widget.library?.preferences ?? widget.memoryPrefs ?? {};
  late final online = OnlineServices(
    prefs,
    token: (scope) => accessKey<String>(scope, 'read'),
    transport: widget.transport,
  );
  final updating = <Online>{};
  Timer? _midnight;
  bool _diskIssue = false;
  bool get diskIssue => _diskIssue;
  set diskIssue(bool failed) {
    _diskIssue = failed;
    message?.markNeedsBuild();
    widget.writeStatus?.value =
        failed ? widget.library?.failedStage ?? WriteStage.book : null;
  }

  int writeNumber = 0;
  Future<bool> persist({bool settingsOnly = false}) async {
    final lib = widget.library;
    if (lib == null) return true;
    final request = ++writeNumber;
    bool ok = false;
    try {
      ok = await lib.save(prefsOnly: settingsOnly && !diskIssue);
    } catch (_) {
      ok = false;
    }
    if (mounted && request == writeNumber && (diskIssue || !ok)) {
      diskIssue = !ok;
    }
    if (ok && request == writeNumber) {
      syncPlatform(afterSave: true);
      unawaited(_reminderCall('clearFailure'));
    }
    return ok;
  }

  // Drafts live beside the book, never in its journal. All removal paths
  // check the snapshot so a stale dialog cannot discard a later entry.
  Future<bool> discardDraft(Json draft, {bool swipe = false}) async {
    final ledger = book;
    if (!mounted || !identical(ledger.draft, draft)) return false;
    final en = context.english;
    if (!swipe &&
        !await confirmAction(
          en ? 'Discard draft?' : '丢弃草稿？',
          '',
          action: en ? 'Discard' : '丢弃',
          danger: true,
        )) {
      return false;
    }
    if (!mounted ||
        !identical(ledger, book) ||
        !identical(ledger.draft, draft)) {
      return false;
    }
    dismissMessage();
    change(() => ledger.draft = null);
    final saved = await persist();
    if (!mounted || !identical(book, ledger)) return saved;
    if (!saved && widget.library?.failedStage != WriteStage.backup) {
      if (ledger.draft == null) {
        change(() => ledger.draft = draft);
        unawaited(persist());
      }
      return false;
    }
    if (swipe && ledger.draft == null) {
      tell(
        en ? 'Draft discarded' : '草稿已删除',
        label: en ? 'Undo' : '撤销',
        symbol: Icons.delete_outline_rounded,
        action: () {
          if (!mounted || !identical(book, ledger) || ledger.draft != null) {
            return;
          }
          change(() => ledger.draft = draft);
          unawaited(persist());
        },
      );
    }
    return true;
  }

  void mutate(VoidCallback fn) => change(() {
    fn();
    book.touch();
  });
  // The page bucket is renewed with the active ledger. Search, drawer and
  // wallet offsets cannot bleed into a different book or a restored backup.
  final _pageStorage = PageStorageBucket();
  final scroll = ScrollController();
  // Pages above the ledger remain mounted when a transaction is changed from
  // the editor, undone in a snackbar, or posted by the clock.
  final ledgerRevision = ValueNotifier<int>(-1);
  // Privacy changes do not alter a book's revision. Modal routes retain
  // their state and must redact already painted content on the first frame.
  _PressToSpeakState? heldVoice;
  bool get holdVoice => prefs['holdVoice'] != false;
  final speechProgress = ValueNotifier<String?>(null);
  final speechPackProgress = ValueNotifier<double>(0);
  final _releaseSession = _ReleaseSession();
  final updateProgress = ValueNotifier<double>(0);
  final privacyEpoch = ValueNotifier<int>(0);
  final _chatRetention = _ChatRetention();
  late final _ledgerEvents = Listenable.merge([ledgerRevision, privacyEpoch]);
  Widget watchPrivacy(WidgetBuilder build) => ListenableBuilder(
    listenable: privacyEpoch,
    builder: (ctx, _) => build(ctx),
  );
  Widget watchLedger(WidgetBuilder build) => ListenableBuilder(
    listenable: _ledgerEvents,
    builder: (ctx, _) => build(ctx),
  );
  late final position = AnimationController.unbounded(vsync: this)
    ..addListener(onPosition);
  final currentDay = ValueNotifier(0);
  final detailDay = ValueNotifier(0);
  Timer? _settleRows;
  final tag = GlobalKey<_TagState>();
  final faces = <int, Widget>{};
  final labels = <int, TextPainter>{};
  int get day => currentDay.value;
  int origin = 0, committed = 0;
  ReceiptRoll? _roll;
  ReceiptRoll get roll {
    final cached = _roll;
    if (cached == null ||
        !identical(cached.book, book) ||
        cached.revision != book.revision) {
      return _roll = ReceiptRoll(book, calendarDays: studio);
    }
    return cached;
  }

  int stepTicket(int by) =>
      classic ? roll.step(day, by) : (day + by).clamp(first, last);
  void alignRoll() {
    if (!classic ||
        _roll == null ||
        (_roll!.revision == book.revision && identical(_roll!.book, book))) {
      return;
    }
    final previous = _roll!;
    final next = roll;
    final target = next.nearest(committed.toDouble());
    if (target == committed) {
      if (!position.isAnimating) return;
      // The spring holds the previous slot mapping. A budget or price
      // revision does not move the paper when that mapping is unchanged.
      if (identical(previous.book, book) &&
          previous.days.length == next.days.length &&
          previous.days.indexed.every((e) => next.days[e.$1] == e.$2)) {
        return;
      }
    }
    detents.stop();
    position.stop();
    committed = origin = target;
    _previousDayPosition = target.toDouble();
    position.value = _previousDayPosition;
  }

  final meter = MotionMeter();
  int tab = 0, previousPage = 0;
  final pages = {
    for (final i in [1, 3, 4]) i: ScrollController(),
  };
  void toTop(int i) {
    final c = pages[i];
    if (c == null || !c.hasClients) return;
    if (reduce) {
      c.jumpTo(0);
    } else {
      c.animateTo(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  final history = <int>[];
  final calendar = _CalendarSelection();
  int calendarTarget = 0;
  final window = _ReportSelection();
  // The guide may run directly on the first-launch demo. Keep its month
  // separate from the live selection, even when the user skips on this tab.
  _ReportSelection? _tourReport;
  _ReportSelection get _visibleReport =>
      book.demo ? _tourReport ?? window : window;
  SpendingIndex? _spending;
  SpendingIndex get stats {
    if (!identical(_spending?.source, book.all)) {
      _spending = SpendingIndex(book.all);
    }
    return _spending!;
  }

  String? account;
  void navigate(int target, {bool follow = false, bool fromDock = false}) {
    if (target == tab) {
      if (tab == 0) {
        if (scroll.hasClients && scroll.offset > 5) {
          reveal(0);
        } else if (!classic) {
          settle(0);
        }
      } else {
        toTop(target);
      }
      return;
    }
    meter.mark(switch (target) {
      1 => '切到日历',
      3 => '切到报告',
      4 => '切到钱包',
      _ => '切到概览',
    });
    if (!fromDock) tick();
    detents.stop();
    if (tab == 0) {
      position.stop();
      origin = committed;
      position.value = committed.toDouble();
      _settleRows?.cancel();
      detailDay.value = committed;
    }
    setState(() {
      if (follow) {
        history.add(tab);
      } else {
        history.clear();
      }
      previousPage = tab;
      tab = target;
    });
  }

  void pickDay() {
    if (classic || calendar.day != day) calendarTarget++;
    calendar.focus(day);
    navigate(1, follow: true);
  }

  void report(Flow flow) {
    final range = summarySpan;
    window.reset(
      range.start,
      range.end,
      flow,
      preset: studio && range == book.statement(0) ? Period.month : null,
    );
    if (tab == 3) setState(() {});
    navigate(3, follow: true);
  }

  void goBack() {
    if (classic && tab == 1 && (calendar.selecting || calendar.level != 1)) {
      change(() {
        if (calendar.selecting) {
          calendar.cancel();
        } else {
          calendar.level = 1;
        }
      });
      toTop(1);
      return;
    }
    if (tab == 3 && window.expanded) {
      change(() {
        window.expanded = false;
        window.pending = null;
      });
      return;
    }
    if (tab == 4 && account != null) {
      toggleAccount(null);
      return;
    }
    if (history.isNotEmpty) {
      setState(() {
        previousPage = tab;
        tab = history.removeLast();
      });
    } else if (tab != 0) {
      // Back changes pages, without a second selection pulse. Preserve the
      // selected wallet card so returning to the tab resumes on the same one.
      navigate(0, fromDock: classic);
    }
  }

  bool _choosingQuickAccount = false;
  bool _tourOffered = false;
  void _dismissTourOffer() {
    if (!_tourOffered || !mounted) return;
    setState(() {
      _tourOffered = false;
      _tourReport = null;
    });
  }

  bool _tourOpen = false;
  bool scrubbing = false;
  int viewEpoch = 0;
  final activePointers = <int>{};
  bool get interacting => activePointers.isNotEmpty;
  double _previousDayPosition = 0.0;
  DateTime get presentMonth =>
      studio ? monthOf(book.statement(0).start) : book.currentSummary;
  late DateTime month = presentMonth;
  bool hidden = false, reduced = false, haptics = true;
  final unveiled = <String>{};
  double hero = 0;
  bool interrupted = false;
  bool get reduce => reduced || MediaQuery.disableAnimationsOf(context);
  // The calendar and the glass controls share one power query per foreground
  // session. Stay on a static material until Android returns the first value.
  final powerSave = ValueNotifier<bool?>(Platform.isAndroid ? null : false);
  int _powerRequest = 0;
  Future<void> _refreshPower() async {
    final ticket = ++_powerRequest;
    bool enabled = false;
    try {
      enabled = await device.invokeMethod<bool>('powerSave') == true;
    } on MissingPluginException {
      // Desktop and widget tests have no Android lifecycle service.
    } on PlatformException {
      enabled = powerSave.value ?? false;
    }
    if (mounted && ticket == _powerRequest) powerSave.value = enabled;
  }

  int get first => firstDay;
  int get last => lastDay;
  void change(
    VoidCallback f, {
    bool local = false,
    void Function(Future<bool>)? onSave,
  }) {
    if (!mounted) return;
    final revision = book.revision;
    final old = (hidden, reduced, haptics);
    setState(f);
    if (!local) viewEpoch++;
    alignRoll();
    ledgerRevision.value = book.revision;
    final changed = old != (hidden, reduced, haptics);
    if (changed) {
      if (old.$1 != hidden) {
        unveiled.clear();
        dismissMessage();
        privacyEpoch.value++;
      }
      if (old.$1 != hidden && widget.library != null) unawaited(syncWidgets());
      // An untouched default is different from a deliberate preference.
      if (old.$1 != hidden) prefs['hidden'] = hidden;
      if (old.$2 != reduced) prefs['reduced'] = reduced;
      if (old.$3 != haptics) prefs['haptics'] = haptics;
      if (widget.library != null) device.invokeMethod<void>('privacy', hidden);
    }
    if (revision != book.revision || changed) {
      final write = persist(settingsOnly: revision == book.revision);
      onSave?.call(write);
      unawaited(write);
    }
  }

  final detents = TicketDetents();
  final _hapticClock = Stopwatch()..start();

  void tick() {
    if (haptics) unawaited(HapticFeedback.selectionClick());
  }

  void press() {
    if (haptics) unawaited(HapticFeedback.lightImpact());
  }

  void confirmHaptic() {
    if (haptics) unawaited(HapticFeedback.mediumImpact());
  }

  void _startDetents(bool ruler) {
    if (!haptics || !classic || tab != 0) {
      detents.stop();
      return;
    }
    detents.begin(
      ruler ? position.value : roll.slotAt(position.value),
      byDay: ruler,
    );
  }

  @override
  void initState() {
    super.initState();
    // Check before filling defaults. An upgrade, a widget launch or a book
    // switch must never be mistaken for a fresh installation.
    final offerSetup =
        classic &&
        widget.library != null &&
        brandStore != null &&
        book.demo &&
        prefs.isEmpty;
    if (widget.library != null) {
      unawaited(readLockDelay());
    }
    if (widget.library != null || prefs.containsKey('releaseRepo')) {
      if (prefs['releaseRepo'] != projectRepo) {
        _resetReleaseState();
        prefs['releaseRepo'] = projectRepo;
      }
    }
    brandStore?.includeShops(book);
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refreshPower());
    if (const bool.fromEnvironment('LEDGER_FRAME_LOG')) meter.start();
    window.reset(
      book.statement(0).start,
      book.statement(0).end,
      Flow.expense,
      preset: Period.month,
    );
    if (studio) restoreStudioStatement();
    hidden = prefs['hidden'] == true;
    reduced = prefs['reduced'] == true;
    haptics = prefs['haptics'] != false;
    ledgerRevision.value = book.revision;
    if (classic) {
      for (final key in const [
        'allow.weather',
        'weatherAuto',
        'weatherData',
        'skyEffects',
        'skyPreview',
        'attempt.weather',
        'success.weather',
      ]) {
        prefs.remove(key);
      }
      _addCommonChildren(book);
    }
    if (prefs['summaryFirst'] == true) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && scroll.hasClients && tab == 0) {
          final start =
              classic
                  ? drawerDistance
                  : hero - MediaQuery.paddingOf(context).top;
          scroll.jumpTo(start.clamp(0.0, scroll.position.maxScrollExtent));
        }
      });
    }
    if (widget.library != null) {
      device.invokeMethod<void>('privacy', hidden);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        // A stale civil day consults the current route before rebasing.
        // The inherited route is unavailable during initState.
        checkClock();
        syncPlatform();
        unawaited(refreshPayments());
        unawaited(externalAction(offerSetup: offerSetup));
        unawaited(brandStore?.start());
        final lib = widget.library;
        if (lib != null && lib.vault != null) {
          unawaited(
            lib.protectBackups().catchError((Object _) => false).then((ok) {
              if (mounted && !ok) notice('部分旧备份未加密，原件已保留');
            }),
          );
        }
      });
      unawaited(refreshOnline());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    meter.dispose();
    dismissMessage();
    online.close();
    _midnight?.cancel();
    _settleRows?.cancel();
    payments.dispose();
    powerSave.dispose();
    ledgerRevision.dispose();
    speechProgress.dispose();
    speechPackProgress.dispose();
    _releaseSession.delay?.cancel();
    updateProgress.dispose();
    privacyEpoch.dispose();
    _chatRetention.dispose();
    detailDay.dispose();
    currentDay.dispose();
    for (final label in labels.values) {
      label.dispose();
    }
    position.dispose();
    scroll.dispose();
    for (final c in pages.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  void didHaveMemoryPressure() {
    // Only derived paint surfaces. The live paper grain and user artwork
    // have separate owners and may still be referenced by mounted widgets.
    _Fabric.clearMeadows();
    _TagPaint.clear();
    _PaperShadows.clear();
    _CoupledPaper.clear();
    _WalletShell.clear();
    _StockPainter.clear();
    _FanBack.clear();
    _Stamp.clear();
    _DayLight.clear();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshPower());
      unawaited(refreshPayments(force: payments.open));
      if (brandStore?.enabled == true) unawaited(brandStore!.start());
      checkClock();
      syncPlatform();
      unawaited(refreshOnline());
    } else {
      _releaseSession.delay?.cancel();
      heldVoice?.abort();
      // Public icon downloads can finish while the activity is backgrounded.
      // Consent, transport changes and disposal still cancel active requests.
      dismissMessage();
      if (unveiled.isNotEmpty && mounted) {
        setState(unveiled.clear);
        privacyEpoch.value++;
      }
      if (meter.running) meter.stop();
      activePointers.clear();
      detents.stop();
      interrupted = true;
      origin = committed;
      position.value = committed.toDouble();
      _settleRows?.cancel();
      detailDay.value = committed;
    }
  }

  void onPosition() {
    if (detents.active) {
      if (interrupted || !haptics || tab != 0) {
        detents.stop();
      } else {
        final p = detents.ruler ? position.value : roll.slotAt(position.value);
        if (detents.moved(p, _hapticClock.elapsedMicroseconds)) tick();
      }
    }
    final travel = position.value - _previousDayPosition;
    _previousDayPosition = position.value;
    if (classic && tab == 0 && !interrupted && travel.abs() < 4.0) {
      tag.currentState?.nudge(travel.clamp(-1.65, 1.65));
    }
    final current = position.value.round().clamp(first, last);
    if (current != day) currentDay.value = current;
    if (classic) {
      if (detailDay.value != current) detailDay.value = current;
      return;
    }
    _settleRows?.cancel();
    if (detailDay.value == current) return;
    // Delay expensive detail layout while the pointer is still moving. A
    // pause is measured from the last movement, not from a date boundary.
    if (scrubbing &&
        !reduced &&
        !(position.isAnimating &&
            current == committed &&
            (position.value - current).abs() < .08)) {
      _settleRows = Timer(
        const Duration(milliseconds: 115),
        () => detailDay.value = day,
      );
    } else {
      detailDay.value = current;
    }
  }

  void begin({bool ruler = false}) {
    meter.mark(ruler ? '拖日期尺' : '翻票');
    scrubbing = classic || ruler;
    if (classic && !ruler) {
      // Interrupted turns pick up the nearest visible face. One drag never
      // moves more than one ticket, even with a high release velocity.
      origin = committed = roll.nearest(position.value);
    } else if (!position.isAnimating) {
      origin = day;
    }
    position.stop();
    _startDetents(ruler);
  }

  void drag(double px, double stride, {bool ruler = false}) {
    if (!classic) tag.currentState?.push(ruler ? px * .72 : px);
    var next = (position.value - px / stride).clamp(
      first.toDouble(),
      last.toDouble(),
    );
    if (classic) {
      final tickets = roll;
      next =
          ruler
              ? next.clamp(
                tickets.days.first.toDouble(),
                tickets.days.last.toDouble(),
              )
              : tickets.dragTicket(origin, position.value, -px / stride);
    } else if (!ruler) {
      next = next.clamp(committed - .999, committed + .999);
    }
    final old = day;
    position.value = next;
    if (!classic && old != day && ruler) tick();
  }

  void settle(
    int target, {
    double velocity = 0,
    bool tactile = false,
    bool byTicket = false,
    bool coast = false,
  }) {
    if (!coast) detents.stop();
    target =
        classic ? roll.nearest(target.toDouble()) : target.clamp(first, last);
    final start = byTicket ? roll.slotAt(position.value) : position.value;
    final end = byTicket ? roll.slotAt(target.toDouble()) : target.toDouble();
    final dist = end - start;
    if (classic || dist.abs() > 1.01) scrubbing = true;
    if (tactile && target != committed) {
      tick();
      if (!classic &&
          !position.isAnimating &&
          (position.value - committed).abs() < .01) {
        tag.currentState?.push((committed - target).sign * 42);
      }
    }
    if (reduce) tag.currentState?.rest();
    committed = target;
    if (reduce || dist.abs() > (classic ? 18 : 8) || dist.abs() < .001) {
      origin = target;
      position.value = target.toDouble();
      detents.stop();
      _settleRows?.cancel();
      detailDay.value = target;
      return;
    }

    final cap = scrubbing ? math.max(8.0, dist.abs() * 15) : 8.0;
    final v = velocity.clamp(-cap, cap);
    final spring = SpringSimulation(
      classic
          ? (dist.abs() > 1.5
              ? const SpringDescription(mass: 1, stiffness: 176, damping: 27)
              : const SpringDescription(mass: 1, stiffness: 267, damping: 32))
          : scrubbing
          ? const SpringDescription(mass: 1, stiffness: 240, damping: 31)
          : const SpringDescription(mass: 1, stiffness: 392, damping: 38),
      start,
      end,
      dist.sign == v.sign ? v : 0,
      snapToEnd: true,
      tolerance: const Tolerance(distance: .001, velocity: .025),
    );
    position
        .animateWith(byTicket ? _TicketSpring(roll, spring) : spring)
        .whenComplete(() {
          detents.stop();
          if (mounted) origin = target;
        });
  }

  void finish(double velocity, double stride, {bool ruler = false}) {
    if (interrupted) {
      settle(committed);
      return;
    }
    final v = -velocity / stride;
    if (classic) {
      final target =
          ruler
              ? roll.releaseRuler(position.value, reduce ? 0 : v)
              : roll.releaseTicket(origin, position.value, -velocity);
      settle(target, velocity: v, byTicket: !ruler, coast: true);
      return;
    }
    if (ruler) {
      settle(
        (position.value + (reduce ? 0.0 : (v * .106).clamp(-5.0, 5.0))).round(),
        velocity: v,
      );
      return;
    }
    final delta = position.value - committed;
    final flick = velocity.abs() > 530;
    final direction =
        flick
            ? v.sign
            : delta.abs() > .245
            ? delta.sign
            : 0.0;
    settle(committed + direction.toInt(), velocity: v, tactile: true);
  }

  void reveal(double dest) {
    if (!scroll.hasClients) return;
    final offset = dest.clamp(0.0, scroll.position.maxScrollExtent);
    if (reduce) {
      scroll.jumpTo(offset);
    } else {
      scroll.animateTo(
        offset,
        duration: const Duration(milliseconds: 395),
        curve: Curves.easeOutQuart,
      );
    }
  }

  void inspect() {
    meter.mark('查看日票');
    if (classic) press();
    _settleRows?.cancel();
    final selected = classic ? roll.nearest(position.value) : day;
    if (classic && (selected != committed || position.isAnimating)) {
      settle(selected, byTicket: true);
    }
    detailDay.value = selected;
    final rows = classic ? roll.items(selected) : book.on(selected);
    if (rows.isEmpty) {
      edit(date: selected);
    } else if (rows.length == 1) {
      detail(rows.first);
    } else if (classic) {
      dayLedger(selected);
    } else {
      reveal(hero - MediaQuery.paddingOf(context).top);
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (e) {
      activePointers.add(e.pointer);
      interrupted = false;
    },
    onPointerUp: (e) => activePointers.remove(e.pointer),
    onPointerCancel: (e) {
      detents.stop();
      activePointers.remove(e.pointer);
      interrupted = true;
    },
    child: PopScope(
      canPop: !_tourOffered && tab == 0 && history.isEmpty,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) {
          if (_tourOffered) {
            _dismissTourOffer();
          } else {
            goBack();
          }
        }
      },
      child: _ControlStyle(
        glass: dockStyle == _Finish.glass && !_referenceSurface,
        reduce: reduce,
        power: powerSave,
        child: PageStorage(bucket: _pageStorage, child: body(context)),
      ),
    ),
  );
  Widget body(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final dark = context.dark;
    if (!classic) faces.clear();
    final monthRows =
        classic
            ? const <Entry>[]
            : stats.rows(Period.month.at(dayOffset(month)));
    final due = classic ? const <Entry>[] : book.nextBills.reversed.take(3);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarIconBrightness:
                dark ? Brightness.light : Brightness.dark,
          ),
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        backgroundColor: context.sheet,
        body: Stack(
          children: [
            Positioned.fill(
              child:
                  classic
                      ? _ClassicPages(this, tab, reduce)
                      : TweenAnimationBuilder<double>(
                        key: ValueKey(tab),
                        duration: Duration(milliseconds: reduce ? 0 : 295),
                        curve: Curves.easeOutQuart,
                        tween: Tween(
                          begin: previousPage == tab || reduce ? 1.0 : 0.0,
                          end: 1.0,
                        ),
                        builder:
                            (_, t, page) => Transform.translate(
                              offset: Offset(
                                (1 - t) * (tab - previousPage).sign * 22,
                                0,
                              ),
                              child: Opacity(
                                opacity: .72 + .28 * t,
                                child: page,
                              ),
                            ),
                        child: LayoutBuilder(
                          builder: (context, box) {
                            if (tab != 0) {
                              return SafeArea(
                                bottom: false,
                                child: switch (tab) {
                                  1 => calendarPage(),
                                  3 => reportPage(),
                                  _ => walletPage(),
                                },
                              );
                            }
                            final w = box.maxWidth,
                                usable = box.maxHeight - top - bottom;
                            final faceHeight = math
                                .min(
                                  w * 0.664,
                                  (usable * .318).clamp(208.0, 274.0),
                                )
                                .clamp(194.0, 274.0);
                            final header = usable < 710 ? 69.0 : 80.0;
                            hero = top + header + faceHeight + 117;
                            return Stack(
                              children: [
                                Positioned.fill(
                                  child: SingleChildScrollView(
                                    key: const PageStorageKey('overview'),
                                    controller: scroll,
                                    physics: const ClampingScrollPhysics(),
                                    child: Column(
                                      children: [
                                        SizedBox(
                                          height: hero,
                                          child: RepaintBoundary(
                                            child: Stack(
                                              clipBehavior: Clip.none,
                                              children: [
                                                Positioned.fill(
                                                  bottom: -36,
                                                  child: AnimatedBuilder(
                                                    animation: Listenable.merge(
                                                      [position, detailDay],
                                                    ),
                                                    builder:
                                                        (
                                                          context,
                                                          _,
                                                        ) => RepaintBoundary(
                                                          child: _Backdrop(
                                                            scrubbing
                                                                ? detailDay
                                                                    .value
                                                                    .toDouble()
                                                                : position
                                                                    .value,
                                                            book,
                                                            fade:
                                                                scrubbing &&
                                                                !reduce,
                                                          ),
                                                        ),
                                                  ),
                                                ),
                                                Positioned(
                                                  top: top + header,
                                                  left: 0,
                                                  right: 0,
                                                  height: faceHeight,
                                                  child: Semantics(
                                                    button: true,
                                                    label: '日票',
                                                    onTap: inspect,
                                                    onIncrease:
                                                        () => settle(day + 1),
                                                    onDecrease:
                                                        () => settle(day - 1),
                                                    child: GestureDetector(
                                                      key: const Key('deck'),
                                                      behavior:
                                                          HitTestBehavior
                                                              .opaque,
                                                      onTap: inspect,
                                                      dragStartBehavior:
                                                          DragStartBehavior
                                                              .down,
                                                      onHorizontalDragStart:
                                                          (_) => begin(),
                                                      onHorizontalDragUpdate:
                                                          (d) => drag(
                                                            d.delta.dx,
                                                            faceHeight * .69,
                                                          ),
                                                      onHorizontalDragCancel:
                                                          () =>
                                                              settle(committed),
                                                      onHorizontalDragEnd:
                                                          (d) => finish(
                                                            d
                                                                .velocity
                                                                .pixelsPerSecond
                                                                .dx,
                                                            faceHeight * .69,
                                                          ),
                                                      child: AnimatedBuilder(
                                                        animation: position,
                                                        builder:
                                                            (
                                                              context,
                                                              _,
                                                            ) => _Fan(
                                                              cache: faces,
                                                              scrubbing:
                                                                  scrubbing,
                                                              position:
                                                                  position
                                                                      .value,
                                                              origin: origin,
                                                              book: book,
                                                              hidden: hidden,
                                                              reduce: reduce,
                                                            ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                if (prefs['tag'] != false)
                                                  Positioned(
                                                    top: top + header - 14,
                                                    left: w < 350 ? 13 : 22,
                                                    width: 66,
                                                    height: 105,
                                                    child: _Tag(
                                                      key: tag,
                                                      daily:
                                                          prefs['tagDaily'] ==
                                                          true,
                                                      book: book,
                                                      hidden: hidden,
                                                      reduce: reduce,
                                                      edit: budget,
                                                      limit: book.budget,
                                                      spent: stats.sum(
                                                        Period.month.at(0),
                                                        0,
                                                      ),
                                                    ),
                                                  ),
                                                Positioned(
                                                  top: top,
                                                  left: 21,
                                                  right: 16,
                                                  height: header - 14,
                                                  child: ValueListenableBuilder(
                                                    valueListenable: currentDay,
                                                    builder:
                                                        (context, _, _) =>
                                                            RepaintBoundary(
                                                              child: heading(),
                                                            ),
                                                  ),
                                                ),
                                                Positioned(
                                                  bottom: 0,
                                                  left: 0,
                                                  right: 0,
                                                  height: 78,
                                                  child: ValueListenableBuilder(
                                                    valueListenable: currentDay,
                                                    builder:
                                                        (context, _, _) =>
                                                            ruler(w),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        Stack(
                                          children: [
                                            Positioned(
                                              top: 0,
                                              left: 0,
                                              right: 0,
                                              height: 36,
                                              child: AnimatedBuilder(
                                                animation: scroll,
                                                builder:
                                                    (context, _) => ColoredBox(
                                                      color:
                                                          scroll.hasClients &&
                                                                  scroll.offset >=
                                                                      hero -
                                                                          top -
                                                                          2
                                                              ? context.sheet
                                                              : Colors
                                                                  .transparent,
                                                    ),
                                              ),
                                            ),
                                            Container(
                                              width: double.infinity,
                                              decoration: BoxDecoration(
                                                color: context.sheet,
                                                borderRadius:
                                                    const BorderRadius.vertical(
                                                      top: Radius.circular(32),
                                                    ),
                                              ),
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.stretch,
                                                children: [
                                                  GestureDetector(
                                                    behavior:
                                                        HitTestBehavior.opaque,
                                                    onTap:
                                                        () => reveal(
                                                          scroll.offset >
                                                                  hero * .6
                                                              ? 0
                                                              : hero - top,
                                                        ),
                                                    child: const SizedBox(
                                                      height: 25,
                                                      child: Center(
                                                        child: _Grip(),
                                                      ),
                                                    ),
                                                  ),
                                                  summary(monthRows),
                                                  if (book.demo)
                                                    Padding(
                                                      padding:
                                                          const EdgeInsets.fromLTRB(
                                                            19,
                                                            7,
                                                            19,
                                                            0,
                                                          ),
                                                      child: GestureDetector(
                                                        behavior:
                                                            HitTestBehavior
                                                                .opaque,
                                                        onTap: switchBook,
                                                        child: Row(
                                                          children: [
                                                            Icon(
                                                              Icons
                                                                  .auto_stories_outlined,
                                                              size: 16,
                                                              color:
                                                                  context
                                                                      .secondary,
                                                            ),
                                                            const SizedBox(
                                                              width: 7,
                                                            ),
                                                            Text(
                                                              '示例账本',
                                                              style: type(
                                                                13,
                                                                color:
                                                                    context
                                                                        .secondary,
                                                              ),
                                                            ),
                                                            const Spacer(),
                                                            Text(
                                                              '开始记账',
                                                              style: type(
                                                                13,
                                                                weight: strong,
                                                                color:
                                                                    context
                                                                        .accent,
                                                              ),
                                                            ),
                                                            Icon(
                                                              Icons
                                                                  .chevron_right_rounded,
                                                              color:
                                                                  context
                                                                      .accent,
                                                              size: 17,
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                    ),
                                                  if (prefs['summaryFirst'] ==
                                                      true)
                                                    indicators(),
                                                  if (book.draft != null)
                                                    Padding(
                                                      padding:
                                                          const EdgeInsets.fromLTRB(
                                                            18,
                                                            9,
                                                            18,
                                                            2,
                                                          ),
                                                      child: Row(
                                                        children: [
                                                          Expanded(
                                                            child: _Button(
                                                              '继续填写草稿',
                                                              () => edit(
                                                                resume: true,
                                                              ),
                                                              small: true,
                                                              fill: true,
                                                              icon:
                                                                  Icons
                                                                      .edit_note_rounded,
                                                            ),
                                                          ),
                                                          ActionIcon(
                                                            Icons.close_rounded,
                                                            '丢弃草稿',
                                                            () {
                                                              if (book.draft
                                                                  case final draft?) {
                                                                discardDraft(
                                                                  draft,
                                                                );
                                                              }
                                                            },
                                                            size: 18,
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  const SizedBox(height: 10),
                                                  ValueListenableBuilder(
                                                    valueListenable: detailDay,
                                                    builder: (
                                                      context,
                                                      index,
                                                      _,
                                                    ) {
                                                      final rows = book.on(
                                                        index,
                                                      );
                                                      return RepaintBoundary(
                                                        child: Column(
                                                          crossAxisAlignment:
                                                              CrossAxisAlignment
                                                                  .stretch,
                                                          children: [
                                                            group(
                                                              index.abs() < 2
                                                                  ? '${dayName(index)}流水'
                                                                  : dayName(
                                                                    index,
                                                                  ),
                                                              '全部流水',
                                                              () => browse(
                                                                '全部流水',
                                                                book.all,
                                                              ),
                                                            ),
                                                            if (rows.isEmpty)
                                                              Center(
                                                                child: TextButton.icon(
                                                                  onPressed:
                                                                      () =>
                                                                          edit(),
                                                                  icon:
                                                                      const Icon(
                                                                        Icons
                                                                            .add,
                                                                      ),
                                                                  label:
                                                                      const Text(
                                                                        '记一笔',
                                                                      ),
                                                                ),
                                                              )
                                                            else
                                                              for (final item
                                                                  in rows)
                                                                voucher(item),
                                                          ],
                                                        ),
                                                      );
                                                    },
                                                  ),
                                                  const SizedBox(height: 21),
                                                  if (prefs['summaryFirst'] !=
                                                      true)
                                                    indicators(),
                                                  group(
                                                    '随手记',
                                                    '管理',
                                                    templatesPage,
                                                  ),
                                                  shortcuts(),
                                                  if (due.isNotEmpty) ...[
                                                    const SizedBox(height: 18),
                                                    group(
                                                      '近期计划',
                                                      '周期账单',
                                                      plansPage,
                                                    ),
                                                    for (final e in due)
                                                      row(e, () => detail(e)),
                                                  ],
                                                  const SizedBox(height: 18),
                                                  group('最近流水', '', null),
                                                  ValueListenableBuilder(
                                                    valueListenable: detailDay,
                                                    builder:
                                                        (
                                                          context,
                                                          index,
                                                          _,
                                                        ) => Column(
                                                          children: [
                                                            for (final e in book
                                                                .all
                                                                .where(
                                                                  (e) =>
                                                                      !e.planned &&
                                                                      e.day !=
                                                                          index,
                                                                )
                                                                .take(4))
                                                              row(
                                                                e,
                                                                () => detail(e),
                                                              ),
                                                          ],
                                                        ),
                                                  ),
                                                  const SizedBox(height: 24),
                                                  Center(
                                                    child: Text(
                                                      book.demo
                                                          ? '示例账本   ·   2026 年 12 月 29 日'
                                                          : '本机账本',
                                                      style: type(
                                                        12,
                                                        color:
                                                            context.secondary,
                                                      ),
                                                    ),
                                                  ),
                                                  SizedBox(
                                                    height: bottom + 106,
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                // Mask the scrolling scale under the system clock. At rest
                                // the background still extends behind the status icons.
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  top: 0,
                                  height: top,
                                  child: IgnorePointer(
                                    child: AnimatedBuilder(
                                      animation: scroll,
                                      builder: (context, _) {
                                        final y =
                                            scroll.hasClients
                                                ? scroll.offset
                                                : 0.0;
                                        return ColoredBox(
                                          color: context.sheet.withValues(
                                            alpha: unit(y / 12),
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
            ),
            if (diskIssue && widget.writeStatus == null)
              Positioned(
                left: 18,
                right: 18,
                bottom: bottom + 90,
                child: Material(
                  color: context.surface,
                  borderRadius: BorderRadius.circular(18),
                  child: _Button(
                    '尚未保存，点此重试',
                    () => persist(),
                    danger: true,
                    fill: true,
                  ),
                ),
              ),
            if (studio)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: bottom + 103,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          context.sheet.withValues(alpha: 0),
                          context.sheet.withValues(alpha: .85),
                          context.sheet,
                        ],
                        stops: const [0, .54, .99],
                      ),
                    ),
                  ),
                ),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: RepaintBoundary(
                child: ValueListenableBuilder<bool?>(
                  valueListenable: powerSave,
                  builder:
                      (context, saving, _) => _Dock(
                        style: dockStyle,
                        centered: classic && !_referenceSurface,
                        labels: dockLabels,
                        onSearch: searchPage,
                        voice:
                            classic && !_referenceSurface && holdVoice
                                ? this
                                : null,
                        onHold:
                            classic && !_referenceSurface
                                ? _classicHandPanel
                                : favorite,
                        index: tab,
                        reduce: reduce || saving != false,
                        tick: tick,
                        press: press,
                        choose: (i) {
                          if (i == 2) {
                            edit(
                              date:
                                  tab == 1
                                      ? calendar.day
                                      : tab == 0
                                      ? day
                                      : 0,
                            );
                          } else {
                            navigate(i, fromDock: true);
                          }
                        },
                      ),
                ),
              ),
            ),
            if (_tourOffered && book.demo)
              Positioned.fill(
                child: _PracticeTour(owner: this, close: _dismissTourOffer),
              ),
          ],
        ),
      ),
    );
  }

  Widget heading() {
    final date = dateAt(day);
    return Row(
      children: [
        Expanded(
          child: GestureDetector(
            onTap: pickDay,
            behavior: HitTestBehavior.opaque,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Flexible(
                  flex: 2,
                  child: fitText(
                    dayName(day),
                    type(32, weight: FontWeight.w800, spacing: -.75),
                    alignment: Alignment.centerLeft,
                  ),
                ),
                const SizedBox(height: 3),
                Flexible(
                  child: fitText(
                    day.abs() < 2
                        ? '${week(date)}  ·  ${shortDate(date)}'
                        : '${date.year} 年  ·  ${week(date)}',
                    type(13.5, color: context.text.withValues(alpha: .78)),
                    alignment: Alignment.centerLeft,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (day != 0)
          ActionIcon(
            Icons.today_outlined,
            '回到今天',
            () => settle(0),
            raised: true,
            fill: context.surface.withValues(alpha: .87),
            size: 20,
          ),
        if (dockStyle != _Finish.plain && day == 0)
          ActionIcon(
            Icons.smart_toy_outlined,
            '问助手',
            assistantPage,
            raised: true,
            fill: context.surface.withValues(alpha: .87),
            size: 21,
          ),
        ActionIcon(
          Icons.event_repeat_rounded,
          '周期账单',
          plansPage,
          key: const Key('home-recurring'),
          raised: true,
          fill: context.surface.withValues(alpha: .87),
          size: 21,
        ),
        const SizedBox(width: 5),
        ActionIcon(
          dockStyle == _Finish.plain ? Icons.search_rounded : Icons.add_rounded,
          dockStyle == _Finish.plain ? '搜索' : '记一笔',
          dockStyle == _Finish.plain ? searchPage : () => edit(),
          hold: dockStyle == _Finish.plain ? favorite : templatesPage,
          raised: true,
          fill: context.surface.withValues(alpha: .87),
        ),
        const SizedBox(width: 5),
        ActionIcon(
          Icons.tune_rounded,
          '设置',
          settings,
          raised: true,
          fill: context.surface.withValues(alpha: .87),
          size: 21,
        ),
      ],
    );
  }

  // The studio fixture has its own heading control. Keep the production
  // shortcut off the scale itself, including while it animates away.
  Widget todayShortcut() {
    if (studio || _referenceSurface) return const SizedBox.shrink();
    return ValueListenableBuilder<int>(
      valueListenable: currentDay,
      child: ActionIcon(
        Icons.today_rounded,
        context.english ? 'Back to today' : '回到今天',
        () => settle(0, tactile: true, byTicket: true),
        key: const Key('today-ticket'),
        extent: 48,
        fill: context.surface.withValues(alpha: .95),
        fg: context.link,
        raised: true,
      ),
      builder: (_, value, action) {
        final onToday = value == 0;
        return IgnorePointer(
          ignoring: onToday,
          child: AnimatedSwitcher(
            duration:
                reduce ? Duration.zero : const Duration(milliseconds: 155),
            switchInCurve: Curves.easeOutCubic,
            transitionBuilder:
                (child, t) => FadeTransition(
                  opacity: t,
                  child: ScaleTransition(
                    scale: Tween(begin: .90, end: 1.0).animate(t),
                    child: child,
                  ),
                ),
            child: onToday ? const SizedBox.square(dimension: 48) : action,
          ),
        );
      },
    );
  }

  Widget ruler(double width, {double? needleStart}) {
    final gap = (width / (classic ? 8.22 : 8)).clamp(42.0, 56.0);
    final scale = RepaintBoundary(
      child: CustomPaint(
        painter: _Scale(
          position,
          gap,
          book,
          hidden,
          const Color(0xffff5a42),
          labels,
          classic: classic,
          roll: classic ? roll : null,
          needleStart: needleStart,
        ),
      ),
    );
    return Semantics(
      label: '日期尺',
      value: shortDate(dateAt(day)),
      increasedValue: shortDate(dateAt(stepTicket(1))),
      decreasedValue: shortDate(dateAt(stepTicket(-1))),
      onIncrease: () => settle(stepTicket(1), byTicket: classic),
      onDecrease: () => settle(stepTicket(-1), byTicket: classic),
      child: GestureDetector(
        key: const Key('ruler'),
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) {
          final diff = ((d.localPosition.dx - width / 2) / gap).round();
          scrubbing = true;
          if (classic) {
            if (diff == 0) {
              if (studio) {
                tick();
                pickDay();
              }
            } else {
              final target = roll.nearest((day + diff).toDouble());
              if (target == day && !position.isAnimating) return;
              // A running spring ticks on each crossed day. A direct jump
              // in reduced motion has no intermediate frames to tick.
              if (!reduce) _startDetents(true);
              settle(target, coast: !reduce, tactile: reduce);
            }
          } else if (diff == 0) {
            pickDay();
          } else {
            settle(day + diff, tactile: true);
          }
        },
        dragStartBehavior: DragStartBehavior.down,
        onHorizontalDragStart: (_) => begin(ruler: true),
        onHorizontalDragCancel: () => settle(committed),
        onHorizontalDragUpdate: (d) => drag(d.delta.dx, gap, ruler: true),
        onHorizontalDragEnd:
            (d) => finish(d.velocity.pixelsPerSecond.dx, gap, ruler: true),
        child:
            classic
                ? Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: 0,
                      right: 0,
                      top: -7,
                      height: 84,
                      child: scale,
                    ),
                  ],
                )
                : scale,
      ),
    );
  }

  Widget summary(Entries rows) {
    final label =
        month.year == today.year
            ? '${month.month}月'
            : '${month.year % 100}/${two(month.month)}';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 21),
      child: Row(
        children: [
          Expanded(
            flex: 57,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: GestureDetector(
                        onTap: pickMonth,
                        behavior: HitTestBehavior.opaque,
                        child: SizedBox(
                          height: 29,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              children: [
                                Text(
                                  '$label支出',
                                  style: type(14, color: context.secondary),
                                ),
                                Icon(
                                  Icons.expand_more_rounded,
                                  size: 17,
                                  color: context.secondary,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    Semantics(
                      label: hidden ? '显示金额' : '隐藏金额',
                      button: true,
                      child: GestureDetector(
                        onTap: () => change(() => hidden = !hidden),
                        behavior: HitTestBehavior.opaque,
                        child: SizedBox(
                          width: 40,
                          height: 32,
                          child: Icon(
                            hidden
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                            size: 19,
                            color: context.secondary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                GestureDetector(
                  onTap: () => report(Flow.expense),
                  child: SizedBox(
                    height: 44,
                    child: Amount(
                      book.inBase(rows.sum(Flow.expense)),
                      unit: book.base,
                      size: 36,
                      hidden: hidden,
                      align: Alignment.centerLeft,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 43,
            child: GestureDetector(
              onTap: () => report(Flow.income),
              behavior: HitTestBehavior.opaque,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  SizedBox(
                    height: 22,
                    child: fitText('收入', type(13, color: context.secondary)),
                  ),
                  SizedBox(
                    height: 26,
                    child: Amount(
                      book.inBase(rows.sum(Flow.income)),
                      unit: book.base,
                      size: 20,
                      sign: '+',
                      color: context.positive,
                      hidden: hidden,
                      align: Alignment.centerRight,
                    ),
                  ),
                  const SizedBox(height: 3),
                  SizedBox(
                    height: 18,
                    child: fitText(
                      '${rows.length} 笔',
                      type(12.5, color: context.secondary),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget group(String title, String more, VoidCallback? tap) {
    final scaled = MediaQuery.textScalerOf(context).scale(13);
    final stack = tap != null && scaled > 17 && more.length > 8;
    final heading = fitText(
      context.uiLabel(title),
      type(19, weight: strong),
      alignment: Alignment.centerLeft,
    );
    final link = GestureDetector(
      onTap: tap,
      behavior: HitTestBehavior.opaque,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Flexible(
              child:
                  stack
                      ? Text(
                        context.uiLabel(more),
                        style: type(13, color: context.secondary),
                      )
                      : fitText(
                        context.uiLabel(more),
                        type(13, color: context.secondary),
                        alignment: Alignment.centerRight,
                      ),
            ),
            Icon(Icons.chevron_right, size: 17, color: context.secondary),
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 21),
      child:
          stack
              ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [heading, link],
              )
              : SizedBox(
                height: 48,
                child: Row(
                  children: [
                    Expanded(flex: 2, child: heading),
                    if (tap != null) ...[
                      const SizedBox(width: 6),
                      Flexible(
                        flex: 5,
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: link,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
    );
  }

  Widget voucher(Entry item, {int? page, String? subtitle}) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 17),
    child: _Voucher(
      key: ObjectKey(item),
      page: page ?? tab,
      subtitle: subtitle,
      owner: book,
      item: item,
      hide: hidden,
      reduce: reduce,
      open: () => detail(item),
      tick: tick,
    ),
  );
  Widget row(Entry item, VoidCallback open) =>
      classic
          ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _Voucher(
              item: item,
              page: tab == 1 ? 1 : 5,
              owner: book,
              hide: hidden,
              reduce: reduce,
              open: () async => open(),
              tick: tick,
            ),
          )
          : Material(
            type: MaterialType.transparency,
            child: ListTile(
              onTap: open,
              contentPadding: const EdgeInsets.symmetric(horizontal: 21),
              leading: _EntryIcon(book, item, medallion: true, size: 39),
              title: Text(
                item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type(15, weight: semibold),
              ),
              subtitle: Text(
                '${shortDate(dateAt(item.day))}  ·  ${item.time}',
                style: type(12, color: context.secondary),
                overflow: TextOverflow.ellipsis,
              ),
              trailing: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * .36,
                ),
                child: fitText(
                  item.amount(hidden),
                  type(
                    16,
                    color: item.income ? context.positive : context.text,
                    weight: semibold,
                  ),
                ),
              ),
            ),
          );
}

class _Grip extends StatelessWidget {
  const _Grip();
  @override
  Widget build(BuildContext context) => Container(
    width: 38,
    height: 4.5,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(6),
      color: context.text.withValues(alpha: .21),
    ),
  );
}
