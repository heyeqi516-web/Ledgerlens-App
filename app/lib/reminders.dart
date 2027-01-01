part of 'main.dart';

final _earlyRuleCache =
    Expando<({int revision, int anchor, List<Json> rules})>();

/// A compact union of reminder days, with one bit per civil date. The Android
/// receiver needs no access to accounts, titles, amounts or identifiers. The
/// last supported civil date takes fewer than 14 KiB even at the 1900 boundary.
/// Indexing against UTC midnights here avoids losing a day at a DST change.
/// The receiver always schedules the selected time in the device's local zone.
class BillReminderDates {
  const BillReminderDates._(this.anchor, this.encoded);
  final int anchor;
  final String encoded;

  static int ordinal(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day).millisecondsSinceEpoch ~/
      Duration.millisecondsPerDay;

  static DateTime civil(int day) => DateTime.fromMillisecondsSinceEpoch(
    day * Duration.millisecondsPerDay,
    isUtc: true,
  );

  // Leave enough civil dates to rebase a westbound trip without opening
  // the app. Android will only arm the local present or a future day.
  static DateTime projectionStart(DateTime now) {
    final first = ordinal(DateTime.utc(1900));
    final last = ordinal(DateTime.utc(2199, 12, 31));
    return civil((ordinal(now) - 2).clamp(first, last));
  }

  static BillReminderDates collect(LedgerBook book, {required DateTime now}) {
    final anchor = ordinal(now);
    final first = dayOffset(now), last = lastDay;
    final active =
        book.plans.values.where((p) => p.remind && !p.paused).toList();
    if (book.demo || first > last || active.isEmpty) {
      return BillReminderDates._(anchor, '');
    }
    final bits = List<int>.filled(((last - first) >> 3) + 1, 0);
    int used = 0, count = 0;
    void mark(int day) {
      final index = day - first;
      if (index < 0 || day > last) return;
      final byte = index >> 3, mask = 1 << (index & 7);
      if (bits[byte] & mask != 0) return;
      bits[byte] |= mask;
      if (byte >= used) used = byte + 1;
      count++;
    }

    // Keep exceptions per source until after they are applied. Removing one
    // occurrence must not suppress another bill on the same notification day.
    final excluded = <String, Set<int>>{};
    void skip(String key) {
      final split = key.lastIndexOf('@');
      if (split < 1) return;
      final day = parseDate(key.substring(split + 1));
      if (day == null || day < first) return;
      (excluded[key.substring(0, split)] ??= <int>{}).add(day);
    }

    book.linked.keys.forEach(skip);
    book.pausedAuto.forEach(skip);

    for (final p in active) {
      if (count == last - first + 1) break;
      final lead = p.reminderLead, earliest = first + lead;
      if (earliest > last) continue;
      if (p.settlementId != null) {
        // The account model owns irregular final instalments and early payoff.
        for (final bill in book.occurrences(p, earliest, last)) {
          mark(bill.day - lead);
        }
        continue;
      }
      final skipDays = excluded[p.id];
      final begin = p.occurrenceCount(earliest - 1);
      final possible = p.occurrenceCount(last);
      final end = p.limit > 0 ? math.min(possible, p.limit) : possible;
      if (begin >= end) continue;
      if (p.repeatInterval <= 0) {
        for (int n = begin; n < end; n++) {
          final due = p.occurrenceDay(n);
          if (skipDays == null || !skipDays.contains(due)) mark(due - lead);
        }
      } else {
        // Only integer arithmetic in the long monthly tail. Keeping the
        // original civil day restores the 31st after a short month.
        final start = dateAt(p.day);
        final epoch = ordinal(today);
        for (int n = begin; n < end; n++) {
          final month = start.month - 1 + n * p.repeatInterval;
          final y = start.year + month ~/ 12, m = month % 12;
          final due =
              _monthStart(y, m) +
              math.min<int>(
                start.day,
                _monthStart(y, m + 1) - _monthStart(y, m),
              ) -
              1 -
              epoch;
          if (skipDays == null || !skipDays.contains(due)) mark(due - lead);
        }
      }
    }
    return BillReminderDates._(anchor, base64Encode(bits.sublist(0, used)));
  }

  static const _daysBefore = [
    0,
    31,
    59,
    90,
    120,
    151,
    181,
    212,
    243,
    273,
    304,
    334,
    365,
  ];
  static int _monthStart(int year, int zeroBasedMonth) {
    final y = year - 1;
    final leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0);
    return 365 * y +
        y ~/ 4 -
        y ~/ 100 +
        y ~/ 400 -
        719162 +
        _daysBefore[zeroBasedMonth] +
        (leap && zeroBasedMonth >= 2 ? 1 : 0);
  }
}

/// Retain only a projection of the latest book version. Foreground resumes,
/// permission changes, theme updates and draft edits reuse the same payload.
final _projectedDates = Expando<({int revision, BillReminderDates dates})>();

String _reminderClock(int minute) => '${two(minute ~/ 60)}:${two(minute % 60)}';
String _leadName(int lead) => switch (lead) {
  -1 => '不提醒',
  0 => '当天',
  _ => '提前 $lead 天',
};

extension _Reminders on _OverviewState {
  bool get remindersEnabled => prefs['bill.enabled'] == true;
  int get reminderMinute {
    final n = prefs['bill.minute'];
    return n is int && n >= 0 && n < 1440 ? n : 540;
  }

  String get reminderLabel =>
      remindersEnabled ? _reminderClock(reminderMinute) : '关闭';
  int get _leadPreference {
    final n = prefs['bill.lead'];
    return n is int && const [-1, 0, 1, 3, 7].contains(n) ? n : 1;
  }

  bool get defaultPlanReminder => _leadPreference >= 0;
  int get defaultLead => defaultPlanReminder ? _leadPreference : 1;

  Future<Json?> _reminderCall(String op, [Json? args]) async {
    try {
      return await device.invokeMapMethod<String, dynamic>('reminders', {
        'operation': op,
        ...?args,
      });
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Json _earlyRule(Entry p, int anchor, int first) {
    final bits = List<int>.filled(((lastDay - first) >> 3) + 1, 0);
    for (final e in book.occurrences(p, first, lastDay)) {
      final n = e.day - first;
      bits[n >> 3] |= 1 << (n & 7);
    }
    return {
      'id': p.id,
      'time': p.time,
      'anchor': anchor,
      'bits': base64Encode(bits),
    };
  }

  Future<Json?> _synchronizeBills() async {
    final clock = DateTime.now();
    final now = BillReminderDates.projectionStart(clock);
    final anchor = BillReminderDates.ordinal(now);
    final active =
        remindersEnabled &&
        !book.demo &&
        clock.year >= 1900 &&
        clock.year <= 2199;
    var dates = BillReminderDates._(anchor, '');
    if (active) {
      final old = _projectedDates[book];
      if (old != null &&
          old.revision == book.revision &&
          old.dates.anchor == anchor) {
        dates = old.dates;
      } else {
        dates = BillReminderDates.collect(book, now: now);
        _projectedDates[book] = (revision: book.revision, dates: dates);
      }
    }
    if (!mounted) return null;
    var cached = _earlyRuleCache[book];
    if (active &&
        (cached == null ||
            cached.revision != book.revision ||
            cached.anchor != anchor)) {
      cached = (
        revision: book.revision,
        anchor: anchor,
        rules: [
          for (final p in book.plans.values.where((e) => e.remind && !e.paused))
            _earlyRule(p, anchor, dayOffset(now)),
        ],
      );
      _earlyRuleCache[book] = cached;
    }
    return _reminderCall('sync', {
      'enabled': active,
      'minute': reminderMinute,
      'anchor': dates.anchor,
      'days': dates.encoded,
      'earlyRules': active ? cached!.rules : <Json>[],
      'creditKeys': [
        if (active)
          for (final p in book.plans.values.where(
            (e) =>
                e.remind &&
                !e.paused &&
                e.intent == Flow.transfer &&
                book.card(e.to)?.type.debtLike == true,
          ))
            for (final e in book.occurrences(
              p,
              dayOffset(clock),
              dayOffset(clock) + 52,
            ))
              e.occurrenceKey,
      ],
      'targets': [
        if (active)
          for (final p in book.plans.values.where((e) => e.remind && !e.paused))
            for (final e in book.occurrences(
              p,
              dayOffset(clock) + p.reminderLead - 1,
              dayOffset(clock) + p.reminderLead + 45,
            ))
              '${BillReminderDates.ordinal(dateAt(e.day - p.reminderLead))}|${e.occurrenceKey}',
      ],
    });
  }

  Future<void> syncReminders() async {
    if (!mounted) return;
    await _synchronizeBills();
  }

  Future<void> reminderPage() => preferenceScreen(
    '消息通知',
    (ctx, refresh) => [_ReminderControls(this), _NoticeTools(this, '消息通知')],
    help: const [
      ('默认提前时间', '只用于新账单。已有账单可在编辑时单独调整。'),
      ('收不到提醒', '先发一条测试通知。若未收到，请检查系统通知、后台运行和省电限制。'),
    ],
  );

  Future<int?> _chooseReminderTime() async {
    if (classic) {
      final value = await classicTime(_reminderClock(reminderMinute));
      if (value == null ||
          !RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d$').hasMatch(value)) {
        return null;
      }
      return int.parse(value.substring(0, 2)) * 60 +
          int.parse(value.substring(3));
    }
    int hour = reminderMinute ~/ 60, minute = reminderMinute % 60;
    return panel<int>(
      '提醒时间',
      (ctx) => Column(
        children: [
          SizedBox(
            height: 210,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  height: 46,
                  decoration: BoxDecoration(
                    color: ctx.surface,
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        label: '小时',
                        child: _Wheel(
                          max: 24,
                          initial: hour,
                          change: (i) {
                            if (hour != i) tick();
                            hour = i;
                          },
                        ),
                      ),
                    ),
                    Text(':', style: type(23, weight: strong)),
                    Expanded(
                      child: Semantics(
                        label: '分钟',
                        child: _Wheel(
                          max: 60,
                          initial: minute,
                          change: (i) {
                            if (minute != i) tick();
                            minute = i;
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _Button(
            '完成',
            () => Navigator.pop(ctx, hour * 60 + minute),
            key: const Key('reminder-time-save'),
            fill: true,
            primary: true,
          ),
        ],
      ),
    );
  }
}

class _ReminderControls extends StatefulWidget {
  const _ReminderControls(this.owner);
  final _OverviewState owner;
  @override
  State<_ReminderControls> createState() => _ReminderControlsState();
}

class _ReminderControlsState extends State<_ReminderControls>
    with WidgetsBindingObserver {
  _OverviewState get owner => widget.owner;
  Json? status;
  String? message;
  bool busy = false, resumePending = false, checked = false;
  int revision = 0;
  bool get granted => status?['granted'] == true;
  bool get canRequest => status?['requestable'] == true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (busy) {
      resumePending = true;
    } else {
      unawaited(refresh());
    }
  }

  Future<void> refresh({bool keepMessage = false}) async {
    final token = ++revision;
    final data = await owner._synchronizeBills();
    if (!mounted || revision != token) return;
    setState(() {
      status = data;
      checked = true;
      if (!keepMessage) message = null;
      if (data == null) message = '暂时无法读取系统设置';
    });
  }

  Future<void> operate(Future<void> Function() action) async {
    if (busy) return;
    revision++;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await action();
    } finally {
      if (mounted) {
        setState(() => busy = false);
        if (resumePending) {
          resumePending = false;
          await refresh(keepMessage: true);
        }
      }
    }
  }

  Future<void> save(String key, Object value) async {
    final old = owner.prefs[key];
    owner.change(() => owner.prefs[key] = value);
    final ok = await owner.persist(settingsOnly: true);
    if (!owner.mounted) return;
    if (!ok) {
      owner.change(
        () => old == null ? owner.prefs.remove(key) : owner.prefs[key] = old,
      );
      message = '保存失败，请重试';
      return;
    }
    if (!mounted) {
      await owner.syncReminders();
      return;
    }
    await refresh();
  }

  Future<void> openSystem(String action) async {
    final data = await owner._reminderCall(action);
    if (!mounted) return;
    if (data?['opened'] != true) message = '请从系统设置打开 Ledger 的应用信息';
  }

  Future<bool> request() async {
    if (granted) return true;
    if (status == null) {
      await refresh();
      if (!mounted || status == null) return false;
      if (granted) return true;
    }
    if (canRequest) {
      final data = await owner._reminderCall('request');
      if (!mounted) return false;
      status = data;
      await refresh();
    }
    if (!granted) message = '通知未开启，可在系统设置中允许';
    return granted;
  }

  Future<void> sendTest() async {
    if (!await request() || !mounted) return;
    final result = await owner._reminderCall('test');
    if (!mounted) return;
    message = result?['sent'] == true ? '测试通知已安排，约 3 秒后显示' : '发送失败，请检查系统通知设置';
    await refresh(keepMessage: true);
  }

  Future<void> chooseDefault() async {
    const values = [-1, 0, 1, 3, 7];
    final lead =
        owner.classic
            ? await owner.serviceSheet<int>(
              (ctx) => Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  owner.serviceTitle('默认提前时间'),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Text(
                      '只影响新账单，可单独调整。',
                      style: type(13.5, color: ctx.secondary, height: 1.45),
                    ),
                  ),
                  for (final n in values)
                    Semantics(
                      button: true,
                      selected: n == owner._leadPreference,
                      child: GestureDetector(
                        key: Key('reminder-lead-$n'),
                        onTap: () => Navigator.pop(ctx, n),
                        behavior: HitTestBehavior.opaque,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          constraints: const BoxConstraints(minHeight: 56),
                          decoration: BoxDecoration(
                            color:
                                n == owner._leadPreference
                                    ? ctx.text.withValues(
                                      alpha: ctx.dark ? .09 : .065,
                                    )
                                    : null,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _leadName(n),
                                  style: type(16.1, weight: strong),
                                ),
                              ),
                              if (n == owner._leadPreference) ...[
                                Icon(
                                  Icons.check_rounded,
                                  color: ctx.link,
                                  size: 24,
                                ),
                                const SizedBox(width: 8),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            )
            : await owner.choice<int>('默认提前时间', [
              for (final n in values) (n, _leadName(n)),
            ], current: owner._leadPreference);
    if (lead != null && mounted) await save('bill.lead', lead);
  }

  Future<void> enableMaster() async {
    final enable = !owner.remindersEnabled;
    await save('bill.enabled', enable);
    if (mounted && enable && owner.remindersEnabled && canRequest && !granted) {
      await request();
    }
  }

  Future<void> chooseTime() async {
    final n = await owner._chooseReminderTime();
    if (n != null && mounted) await save('bill.minute', n);
  }

  Future<void> access() async {
    if (!granted && canRequest) {
      await request();
    } else {
      await openSystem('permissions');
    }
  }

  Future<void> refreshSchedule() async {
    await refresh();
    if (status != null && status?['error'] != true) {
      message = '已按最新账单刷新';
    }
  }

  Future<void> showPending() async {
    await owner.plansPage();
    if (mounted) await refresh();
  }

  String get upcoming {
    if (owner.book.demo) return '示例账本仅测试通知';
    if (!owner.remindersEnabled) return '定时提醒已关闭';
    if (status == null) return checked ? '暂时无法读取' : '正在检查';
    if (!granted) return '等待通知权限';
    if (status?['error'] == true) return '排程失败，请重试';
    final n = status?['next'];
    if (n is! int) return '暂无待提醒的账单';
    final d = BillReminderDates.civil(n);
    final prefix = d.year == DateTime.now().year ? '' : '${d.year} 年 ';
    return '$prefix${shortDate(d)}  ${owner.reminderLabel}';
  }

  Widget classicReminder(BuildContext context) {
    final limited = status?['restricted'] == true;
    final time = _reminderClock(owner.reminderMinute);
    final enabled = owner.remindersEnabled;
    final personal = !owner.book.demo;
    final detail = personal && enabled;
    final failed = status?['error'] == true;
    final note = message ?? (failed && detail ? '未能登记提醒，请刷新后再试。' : null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Section.preferences(
          [
            _ServiceRow(
              '到期提醒',
              () => operate(enableMaster),
              key: const Key('reminder-master'),
              icon: Icons.notifications_active_outlined,
              on: enabled,
            ),
            _ServiceRow(
              '提醒时间',
              () => operate(chooseTime),
              key: const Key('reminder-time'),
              icon: Icons.schedule_rounded,
              value: time,
            ),
            _ServiceRow(
              '默认提前时间',
              () => operate(chooseDefault),
              key: const Key('reminder-default'),
              icon: Icons.today_outlined,
              value: _leadName(owner._leadPreference),
            ),
          ],
          note:
              note ??
              (!personal
                  ? '示例账本仅支持测试通知'
                  : enabled
                  ? '同日合并提醒，隐藏账单名和金额'
                  : null),
        ),
        if (detail)
          _Section.preferences([
            _ServiceRow(
              '下次提醒',
              null,
              icon: Icons.alarm_outlined,
              key: const Key('reminder-next'),
              value: upcoming,
            ),
            _ServiceRow(
              '查看待办',
              () => operate(showPending),
              key: const Key('reminder-pending'),
              icon: Icons.event_note_outlined,
              value: status?['missed'] == true ? '有未送达的提醒' : '',
            ),
            _ServiceRow(
              '刷新提醒',
              () => operate(refreshSchedule),
              key: const Key('reminder-refresh'),
              icon: Icons.refresh_rounded,
            ),
          ]),
        _Section.preferences([
          if (!granted || detail)
            _ServiceRow(
              '系统通知',
              () => operate(access),
              key: const Key('reminder-access'),
              icon: Icons.notifications_none_rounded,
              value:
                  granted
                      ? '已开启'
                      : !checked
                      ? '检查中'
                      : canRequest
                      ? '允许通知'
                      : '未开启',
            ),
          _ServiceRow(
            limited ? '后台运行受限' : '后台运行',
            () => operate(() => openSystem('background')),
            key: const Key('reminder-background'),
            icon:
                limited
                    ? Icons.warning_amber_rounded
                    : Icons.battery_4_bar_outlined,
            detail: limited ? '省电限制可能延迟提醒' : '',
          ),
          _ServiceRow(
            '发送测试通知',
            () => operate(sendTest),
            key: const Key('reminder-test'),
            icon: Icons.send_outlined,
          ),
        ]),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (owner.classic) return classicReminder(context);
    final denied = !granted && status != null;
    final limited = status?['restricted'] == true;
    final time = _reminderClock(owner.reminderMinute);
    final next = status?['next'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Section([
          _BillSetting(
            key: const Key('reminder-master'),
            icon: Icons.notifications_active_outlined,
            title: '账单到期提醒',
            subtitle: '在 $time 合并提醒，系统可能延后送达。',
            flag: owner.remindersEnabled,
            tap: () => operate(enableMaster),
          ),
          _BillSetting(
            key: const Key('reminder-access'),
            icon:
                granted
                    ? Icons.notifications_none_rounded
                    : Icons.notifications_off_outlined,
            title:
                granted
                    ? '系统通知已开启'
                    : canRequest
                    ? '允许 Ledger 发送通知'
                    : '系统通知设置',
            subtitle: granted ? '点此查看系统通知设置' : '关闭时，仍可在周期账单中查看待办',
            warning: denied && owner.remindersEnabled,
            tap: () => operate(access),
          ),
          _BillSetting(
            key: const Key('reminder-background'),
            icon:
                limited
                    ? Icons.warning_amber_rounded
                    : Icons.battery_saver_outlined,
            title: limited ? '后台运行受限' : '后台与电池设置',
            subtitle: '省电限制可能推迟提醒，点此打开应用详情',
            warning: limited,
            tap: () => operate(() => openSystem('background')),
          ),
          _BillSetting(
            key: const Key('reminder-time'),
            title: '提醒时间',
            icon: Icons.schedule_rounded,
            value: time,
            tap: () => operate(chooseTime),
          ),
          _BillSetting(
            key: const Key('reminder-default'),
            title: '新加的账单默认',
            subtitle: '每笔账单可单独修改',
            value: _leadName(owner._leadPreference),
            icon: Icons.event_outlined,
            tap: () => operate(chooseDefault),
          ),
          _BillSetting(
            key: const Key('reminder-test'),
            title: '发一条试试',
            icon: Icons.send_outlined,
            subtitle: '约 3 秒后发送，不记账',
            tap: () => operate(sendTest),
          ),
        ]),
        _Section([
          _Option('下次提醒', null, icon: Icons.alarm_rounded, value: upcoming),
          if (!owner.book.demo && owner.remindersEnabled)
            _Option(
              '查看待办',
              showPending,
              icon: Icons.event_note_outlined,
              value: status?['missed'] == true ? '有未送达的提醒' : '',
            ),
          _Option(
            '刷新提醒',
            () => operate(refreshSchedule),
            icon: Icons.refresh_rounded,
            key: const Key('reminder-refresh'),
          ),
        ], note: message ?? (next == null ? null : '同一天合并提醒，通知中不显示金额和账单名。')),
      ],
    );
  }
}

class _BillSetting extends StatelessWidget {
  const _BillSetting({
    required this.title,
    required this.icon,
    required this.tap,
    this.subtitle,
    this.value,
    this.flag,
    this.warning = false,
    super.key,
  });
  final String title;
  final IconData icon;
  final VoidCallback tap;
  final String? subtitle, value;
  final bool? flag;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final classic = context.classic;
    final ink =
        warning
            ? (classic
                ? (context.dark
                    ? const Color(0xffff8a62)
                    : const Color(0xffbd410b))
                : context.accent)
            : context.text;
    return Semantics(
      button: true,
      toggled: flag,
      child: GestureDetector(
        onTap: tap,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding:
              classic
                  ? const EdgeInsets.fromLTRB(16, 10, 16, 10)
                  : const EdgeInsets.fromLTRB(15, 15, 13, 15),
          child: Row(
            children: [
              Icon(icon, size: classic ? 23 : 22, color: ink),
              SizedBox(width: classic ? 17 : 13),
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: type(
                        classic ? 16.1 : 15.5,
                        color: ink,
                        weight: classic ? FontWeight.w500 : semibold,
                      ),
                    ),
                    if (subtitle != null) ...[
                      SizedBox(height: classic ? 2.5 : 4),
                      Text(
                        subtitle!,
                        style: type(
                          classic ? 13 : 12.5,
                          height: 1.385,
                          color: context.secondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (flag != null)
                _Toggle(flag!)
              else ...[
                if (value != null)
                  Flexible(
                    flex: 2,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: fitText(value!, type(15, weight: strong)),
                    ),
                  ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 19,
                  color: context.secondary,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
