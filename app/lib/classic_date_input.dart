part of 'main.dart';

extension _ClassicDateInput on _OverviewState {
  Future<String?> classicTime(String time, {String title = '几点提醒'}) async {
    final result = await receiptPanel<(int, String)>(
      (ctx) => _ReceiptDateInput(this, 0, time, title, timeOnly: true),
    );
    return result?.$2;
  }

  Future<(int, String)?> classicDay(
    int day,
    String time,
    String title, {
    _EntrySchedule? schedule,
    bool startSchedule = false,
  }) => receiptPanel<(int, String)>(
    (ctx) => _ReceiptDateInput(
      this,
      day,
      time,
      title,
      schedule: schedule,
      startSchedule: startSchedule,
    ),
  );
}

class _ReceiptDateInput extends StatefulWidget {
  const _ReceiptDateInput(
    this.owner,
    this.day,
    this.time,
    this.title, {
    this.timeOnly = false,
    this.schedule,
    this.startSchedule = false,
  });
  final _EntrySchedule? schedule;
  final bool startSchedule;
  final bool timeOnly;
  final _OverviewState owner;
  final int day;
  final String time, title;
  @override
  State<_ReceiptDateInput> createState() => _ReceiptDateInputState();
}

class _ReceiptDateInputState extends State<_ReceiptDateInput> {
  late int day = widget.day.clamp(firstDay, lastDay);
  late int hour = (int.tryParse(widget.time.split(':').first) ?? 12).clamp(
    0,
    23,
  );
  late int minute = (int.tryParse(widget.time.split(':').last) ?? 0).clamp(
    0,
    59,
  );
  late DateTime month = monthOf(day);
  bool year = false, keyboard = false;
  late bool clock = widget.timeOnly;
  late bool scheduling = widget.startSchedule;
  int wheelVersion = 0, field = 2;
  int direction = 1;
  int get start => widget.owner.book.weekStart;
  int get monthNumber => _monthNumber(month);
  Duration speed(int ms) =>
      Duration(milliseconds: widget.owner.reduce ? 0 : ms);
  Color get gray =>
      context.dark ? const Color(0xff2a2a2f) : const Color(0xfff0f0f3);
  static const red = Color(0xfff23726);
  String? error;
  String digits = '';
  List<String> values = [];
  void tick() => widget.owner.tick();
  void change(VoidCallback fn) {
    tick();
    setState(() {
      error = null;
      fn();
    });
  }

  void chooseDay(int d) => change(() {
    day = d;
    widget.schedule?.selectDay(d);
    direction = d < dayOffset(month) ? -1 : 1;
    month = monthOf(day);
    year = false;
  });
  void chooseTime(int h) => change(() {
    hour = h;
    minute = 0;
    wheelVersion++;
  });
  void turn(int delta) {
    if (year) {
      final result = DateTime(month.year + delta, month.month);
      if (result.year < 1900 || result.year > 2199) return;
      change(() {
        month = result;
        direction = delta;
      });
    } else {
      final result = monthNumber + delta;
      if (result < 0 || result >= 3600) return;
      change(() {
        month = _monthAt(result);
        direction = delta;
      });
    }
  }

  void enterField(int id) {
    change(() {
      field = id;
      clock = field >= 3;
      digits = '';
    });
  }

  void toggleKeyboard({int? selectedField}) {
    if (keyboard && !applyFields()) return;
    change(() {
      keyboard = !keyboard;
      if (keyboard) {
        scheduling = false;
        final date = dateAt(day);
        values = [
          '${date.year}',
          two(date.month),
          two(date.day),
          two(hour),
          two(minute),
        ];
        field = selectedField ?? (clock ? 3 : 2);
        digits = '';
        year = false;
      }
    });
  }

  bool applyFields() {
    final dayValue = parseDate(
      '${values[0]}-${values[1].padLeft(2, '0')}-${values[2].padLeft(2, '0')}',
    );
    final h = int.tryParse(values[3]) ?? 24, m = int.tryParse(values[4]) ?? 60;
    void invalid(int id, String message) {
      setState(() {
        field = id;
        clock = field >= 3;
        digits = '';
        error = message;
      });
    }

    if (dayValue == null) {
      final y = int.tryParse(values[0]) ?? 0, mo = int.tryParse(values[1]) ?? 0;
      if (y < 1900 || y > 2199) {
        invalid(0, '年份范围为 1900 至 2199');
      } else if (mo < 1 || mo > 12) {
        invalid(1, '月份应为 1 至 12');
      } else {
        invalid(2, '请检查这一天是否存在');
      }
      return false;
    }
    if (h > 23 || m > 59) {
      invalid(h > 23 ? 3 : 4, '请检查时间');
      return false;
    }
    day = dayValue;
    widget.schedule?.selectDay(day);
    month = monthOf(day);
    hour = h;
    minute = m;
    return true;
  }

  void press(String key) {
    if (key == '下一格') {
      enterField(field == 4 && widget.timeOnly ? 3 : (field + 1) % 5);
      return;
    }
    change(() {
      if (key == '⌫') {
        if (digits.isEmpty) {
          digits = values[field];
        }
        if (digits.isNotEmpty) digits = digits.substring(0, digits.length - 1);
        values[field] = digits;
        return;
      }
      final width = field == 0 ? 4 : 2;
      if (digits.length >= width) digits = '';
      digits += key;
      values[field] = digits;
      if (digits.length == width) {
        if (field < 4) {
          field++;
          clock = field >= 3;
          digits = '';
        }
      }
    });
  }

  void submit() {
    if (ModalRoute.of(context)?.isCurrent != true ||
        (keyboard && !applyFields())) {
      return;
    }
    tick();
    Navigator.pop(context, (day, '${two(hour)}:${two(minute)}'));
  }

  String get relation => switch (day) {
    0 => '今天',
    1 => '明天',
    -1 => '昨天',
    -2 => '前天',
    _ => '${day.abs()} 天${day < 0 ? "前" : "后"}',
  };
  String get period => switch (hour) {
    0 when minute == 0 => '零点',
    < 6 => '凌晨',
    < 11 => '早上',
    < 14 => '中午',
    < 18 => '下午',
    _ => '晚上',
  };

  Widget titleBar() {
    final title = widget.timeOnly
        ? widget.title
        : scheduling
        ? '周期与计划'
        : clock
        ? '几点'
        : widget.title == '日期与时间'
        ? '记到哪天'
        : widget.title;
    return SizedBox(
      height: 78,
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          const Positioned(top: 0, child: _ReceiptGrip(dismissible: true)),
          Positioned(
            left: 43,
            right: 43,
            bottom: 7,
            height: 19,
            child: fitText(
              error ?? title,
              type(14, color: error != null ? red : context.secondary),
            ),
          ),
          Positioned(
            top: 6,
            right: 0,
            child: ActionIcon(
              key: const Key('date-keypad'),
              keyboard
                  ? (clock
                        ? Icons.access_time_rounded
                        : Icons.calendar_today_outlined)
                  : Icons.dialpad_rounded,
              keyboard ? '切换选择模式' : '用数字键打',
              toggleKeyboard,
              fill: gray,
              size: 20,
            ),
          ),
        ],
      ),
    );
  }

  Widget tag() {
    final date = dateAt(day);
    final time = '${two(hour)}:${two(minute)}';
    final schedule = keyboard ? null : widget.schedule;
    Widget fieldBox(int id) {
      final on = id == field;
      final value = values[id];
      return Semantics(
        button: true,
        selected: on,
        label: const ['年', '月', '日', '小时', '分钟'][id],
        value: value.isEmpty ? '未填写' : value,
        excludeSemantics: true,
        onTap: () => enterField(id),
        child: GestureDetector(
          key: Key('date-field-$id'),
          behavior: HitTestBehavior.opaque,
          onTap: () => enterField(id),
          child: AnimatedContainer(
            duration: speed(128),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.fromLTRB(3, 2, 3, 2),
            decoration: BoxDecoration(
              color: on ? context.surface : null,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Stack(
              alignment: Alignment.bottomCenter,
              children: [
                Text(
                  value.isEmpty
                      ? id == 0
                            ? '----'
                            : '--'
                      : value,
                  style: type(
                    id >= 3 ? 28 : 23,
                    weight: strong,
                    color: context.text,
                  ),
                ),
                if (on)
                  Positioned(
                    bottom: 0,
                    child: Container(width: 16, height: 2, color: red),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    Widget datePart() {
      final style = type(27, weight: strong, color: context.text),
          unitStyle = type(13.5, weight: strong, color: context.text);
      if (!keyboard) {
        return Text.rich(
          TextSpan(
            style: style,
            children: [
              TextSpan(text: '${date.month}'),
              TextSpan(text: '月', style: unitStyle),
              TextSpan(text: '${date.day}'),
              TextSpan(text: '日', style: unitStyle),
            ],
          ),
        );
      }
      return Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          for (int i = 0; i < 3; i++) ...[
            fieldBox(i),
            Text('年月日'[i], style: unitStyle),
          ],
        ],
      );
    }

    Widget timePart() {
      final style = type(28, weight: strong, color: context.text);
      if (!keyboard) return Text(time, style: style);
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          fieldBox(3),
          Text(':', style: style),
          fieldBox(4),
        ],
      );
    }

    Widget side({bool isClock = false, bool isPlan = false}) {
      final active = isPlan ? scheduling : !scheduling && clock == isClock;
      void chooseSide() {
        if (keyboard) {
          enterField(isClock ? 3 : 2);
        } else if (!active) {
          change(() {
            scheduling = isPlan;
            clock = isClock;
          });
        }
      }

      return Expanded(
        flex: schedule == null
            ? (isClock ? 37 : 63)
            : isPlan
            ? 24
            : isClock
            ? 32
            : 44,
        child: Semantics(
          button: !keyboard,
          selected: active,
          label: keyboard
              ? null
              : isPlan
              ? '周期与计划，${schedule!.plan ? schedule.cycleCaption : "未开启"}'
              : isClock
              ? '时间，$time，$period'
              : '日期，${date.year}年${shortDate(date)} ${week(date)}，$relation',
          excludeSemantics: !keyboard,
          onTap: keyboard ? null : chooseSide,
          child: GestureDetector(
            key: Key(
              isPlan
                  ? 'entry-plan'
                  : isClock
                  ? 'date-clock'
                  : 'date-day',
            ),
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: chooseSide,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Column(
                children: [
                  const SizedBox(height: 13),
                  SizedBox(
                    height: 36,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: isPlan
                          ? Icon(
                              Icons.event_repeat_rounded,
                              size: 25,
                              color: schedule!.plan
                                  ? context.link
                                  : context.text,
                            )
                          : isClock
                          ? timePart()
                          : datePart(),
                    ),
                  ),
                  const SizedBox(height: 5),
                  SizedBox(
                    height: 17,
                    child: fitText(
                      isPlan
                          ? (schedule!.plan && !scheduling
                                ? schedule.cycleCaption
                                : '周期')
                          : isClock
                          ? period
                          : '${week(date)} · $relation',
                      type(13, color: context.secondary),
                    ),
                  ),
                  const SizedBox(height: 8),
                  AnimatedContainer(
                    duration: speed(168),
                    curve: Curves.easeOutCubic,
                    width: active && !keyboard ? 24 : 0,
                    height: 3.5,
                    decoration: BoxDecoration(
                      color: red,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    if (widget.timeOnly) {
      return Container(
        height: 66,
        decoration: BoxDecoration(
          color: gray,
          borderRadius: BorderRadius.circular(20),
        ),
        alignment: Alignment.center,
        child: FittedBox(fit: BoxFit.scaleDown, child: timePart()),
      );
    }
    return SizedBox(
      height: 90,
      child: CustomPaint(
        painter: _InputTicketFill(gray, context.secondary, schedule != null),
        child: Row(
          children: [
            side(),
            side(isClock: true),
            if (schedule != null) side(isPlan: true),
          ],
        ),
      ),
    );
  }

  Widget planOptions() {
    final s = widget.schedule!, owner = widget.owner;
    void apply(VoidCallback edit) {
      if (mounted) setState(edit);
    }

    return SingleChildScrollView(
      key: const Key('date-schedule'),
      child: Column(
        children: [
          _Section([
            _Option(
              '记为计划',
              () => apply(s.toggle),
              flag: s.plan,
              icon: Icons.event_repeat_rounded,
            ),
          ]),
          if (!s.plan)
            _Section([
              for (final cycle in const [
                Repeat.daily,
                Repeat.weekly,
                Repeat.monthly,
                Repeat.yearly,
              ])
                _Option(
                  cycle.label,
                  () => apply(() {
                    s.toggle();
                    s.cycle = cycle;
                    s.everyDays = 0;
                  }),
                  key: Key('date-repeat-${cycle.name}'),
                ),
            ], title: '常用周期')
          else
            _Section(
              [
                _Option('重复', () async {
                  final c = await owner.choice<String>('重复周期', [
                    for (final r in Repeat.values) (r.name, r.label),
                    ('customDays', '按天重复'),
                  ], current: s.everyDays > 0 ? 'customDays' : s.cycle.name);
                  if (c == null || !mounted) return;
                  if (c == 'customDays') {
                    final initial = s.everyDays > 0
                        ? s.everyDays
                        : s.cycle == Repeat.daily
                        ? 1
                        : 30;
                    final days = await owner._billInterval(initial, day);
                    if (days == null || !mounted) return;
                    apply(() {
                      s.cycle = days == 30 ? Repeat.every30Days : Repeat.daily;
                      s.everyDays = days == 1 || days == 30 ? 0 : days;
                    });
                  } else {
                    apply(() {
                      s.cycle = Repeat.values.byName(c);
                      s.everyDays = 0;
                    });
                  }
                }, value: s.cycleCaption),
                if (s.cycle != Repeat.once)
                  _Option('期数', () async {
                    final text = await owner.input(
                      '期数',
                      initial: s.limit == 0 ? '' : '${s.limit}',
                      hint: '留空表示持续',
                      numeric: true,
                      max: 4,
                      check: (s) => s.isEmpty || (int.tryParse(s) ?? 0) > 0
                          ? null
                          : '请输入正整数',
                    );
                    if (mounted && text != null) {
                      apply(() => s.limit = int.tryParse(text) ?? 0);
                    }
                  }, value: s.limit == 0 ? '持续' : '${s.limit} 期'),
                _Option(
                  '到期自动记账',
                  () => apply(() => s.auto = !s.auto),
                  flag: s.auto,
                ),
                _Option(
                  '提醒',
                  () => apply(() => s.remind = !s.remind),
                  flag: s.remind,
                ),
                if (s.remind)
                  _Option('提前', () async {
                    final n = await owner.choice('提前提醒', [
                      for (int i in [0, 1, 3, 7]) (i, i == 0 ? '当天' : '$i 天'),
                    ], current: s.lead);
                    if (mounted && n != null) apply(() => s.lead = n);
                  }, value: s.lead == 0 ? '当天' : '${s.lead} 天'),
                if (s.remind && !owner.remindersEnabled)
                  _Option(
                    '账单提醒',
                    () async {
                      await owner.reminderPage();
                      if (mounted) apply(() {});
                    },
                    value: '未开启',
                    icon: Icons.notifications_none_rounded,
                  ),
              ],
              note: s.auto && owner.book.options['postDue'] != true
                  ? '请在计划设置中开启自动记账'
                  : null,
            ),
        ],
      ),
    );
  }

  Widget calendar() {
    final canBack = year ? month.year > 1900 : monthNumber > 0;
    final canAdvance = year ? month.year < 2199 : monthNumber < 3599;
    Widget arrow(bool next) {
      final enabled = next ? canAdvance : canBack;
      return Semantics(
        button: true,
        label: year ? (next ? '下一年' : '上一年') : (next ? '下个月' : '上个月'),
        enabled: enabled,
        child: GestureDetector(
          key: Key(next ? 'date-next' : 'date-prev'),
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? () => turn(next ? 1 : -1) : null,
          child: SizedBox(
            height: 44,
            width: 46,
            child: Icon(
              next
                  ? Icons.arrow_forward_ios_rounded
                  : Icons.arrow_back_ios_new_rounded,
              color: enabled
                  ? context.text
                  : context.secondary.withValues(alpha: .3),
              size: 17,
            ),
          ),
        ),
      );
    }

    final label = year ? '${month.year}年' : '${month.year}年${month.month}月';
    return Column(
      children: [
        SizedBox(
          height: 44,
          child: Row(
            children: [
              arrow(false),
              Expanded(
                child: Semantics(
                  button: true,
                  label: year ? '$label，返回日期选择' : '$label，换年份和月份',
                  onTap: () => change(() => year = !year),
                  excludeSemantics: true,
                  child: GestureDetector(
                    key: const Key('date-year'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => change(() => year = !year),
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              label,
                              style: type(
                                18,
                                weight: strong,
                                color: context.text,
                              ),
                            ),
                            const SizedBox(width: 4),
                            AnimatedRotation(
                              turns: year ? .5 : 0,
                              duration: speed(226),
                              curve: Curves.easeOutCubic,
                              child: Icon(
                                Icons.expand_more_rounded,
                                size: 18,
                                color: context.secondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              arrow(true),
            ],
          ),
        ),
        Expanded(
          child: AnimatedSwitcher(
            duration: speed(210),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, a) => FadeTransition(
              opacity: a,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: Offset(.09 * direction, 0),
                  end: Offset.zero,
                ).animate(a),
                child: child,
              ),
            ),
            child: year ? years() : days(),
          ),
        ),
      ],
    );
  }

  Widget days() {
    final skip = (month.weekday - start) % 7;
    final count = DateTime(month.year, month.month + 1, 0).day;
    final rows = _monthRows(month, start);
    final offset = dayOffset(month);
    int? anchor;
    return GestureDetector(
      key: ValueKey(month),
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (d) => anchor = d.globalPosition.dx.round(),
      onHorizontalDragEnd: (d) {
        final delta = d.globalPosition.dx - (anchor ?? 0);
        if (delta.abs() > 38 || d.velocity.pixelsPerSecond.dx.abs() > 275) {
          turn(delta < 0 ? 1 : -1);
        }
      },
      child: Column(
        children: [
          SizedBox(
            height: 26,
            child: Row(
              children: [
                for (int i = 0; i < 7; i++)
                  Expanded(
                    child: Center(
                      child: fitText(
                        '一二三四五六日'[(start - 1 + i) % 7],
                        type(13, color: context.secondary),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (ctx, box) {
                final diameter = math.min(
                  40.0,
                  math.min(box.maxWidth / 7 - 3, box.maxHeight / rows - 3),
                );
                return GridView.builder(
                  padding: EdgeInsets.zero,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: skip + count,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 7,
                    mainAxisExtent: box.maxHeight / rows,
                  ),
                  itemBuilder: (ctx, index) {
                    if (index < skip) return const SizedBox.shrink();
                    final n = index - skip, d = offset + n, on = day == d;
                    final date = dateAt(d);
                    return Semantics(
                      button: true,
                      selected: on,
                      label:
                          '${shortDate(date)} ${week(date)}${d == 0 ? '，今天' : ''}',
                      onTap: () => chooseDay(d),
                      excludeSemantics: true,
                      child: GestureDetector(
                        key: Key('input-$d'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => chooseDay(d),
                        child: Center(
                          child: AnimatedContainer(
                            duration: speed(140),
                            width: diameter,
                            height: diameter,
                            decoration: BoxDecoration(
                              color: on ? ctx.text : null,
                              shape: BoxShape.circle,
                            ),
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 3,
                                  ),
                                  child: fitText(
                                    '${n + 1}',
                                    type(
                                      17,
                                      color: on
                                          ? ctx.surface
                                          : d == 0
                                          ? red
                                          : ctx.text,
                                      weight: semibold,
                                    ),
                                  ),
                                ),
                                if (d == 0)
                                  Positioned(
                                    bottom: 5,
                                    child: Container(
                                      width: 13,
                                      height: 3.2,
                                      decoration: BoxDecoration(
                                        color: red,
                                        borderRadius: BorderRadius.circular(3),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget years() => Column(
    key: const Key('date-years'),
    children: [
      SizedBox(
        height: 66,
        child: _YearRuler(month.year, (y) {
          if (y != month.year) change(() => month = DateTime(y, month.month));
        }, widget.owner.reduce),
      ),
      const SizedBox(height: 8),
      Expanded(
        child: LayoutBuilder(
          builder: (ctx, box) => GridView.builder(
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            itemCount: 12,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
              mainAxisExtent: (box.maxHeight - 20) / 3,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
            ),
            itemBuilder: (ctx, i) {
              final active = month.month == i + 1,
                  now = month.year == today.year && today.month == i + 1;
              final fg = active
                  ? ctx.surface
                  : now
                  ? red
                  : ctx.text;
              return Semantics(
                button: true,
                selected: active,
                child: GestureDetector(
                  key: Key('date-month-${i + 1}'),
                  onTap: () => change(() {
                    month = DateTime(month.year, i + 1);
                    year = false;
                  }),
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: active ? ctx.text : gray,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text.rich(
                        TextSpan(
                          style: type(20, color: fg, weight: strong),
                          text: '${i + 1}',
                          children: [
                            TextSpan(
                              text: '月',
                              style: type(13, color: fg, weight: strong),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    ],
  );

  Widget wheels() => ClipRRect(
    borderRadius: BorderRadius.circular(24),
    child: ColoredBox(
      color: gray,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: CustomPaint(painter: _TimeTicks(context.secondary)),
          ),
          Container(
            height: 66,
            margin: const EdgeInsets.symmetric(horizontal: 38),
            decoration: BoxDecoration(
              color: context.surface,
              borderRadius: BorderRadius.circular(20),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x15000000),
                  blurRadius: 12,
                  offset: Offset(0, 5),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 46),
            child: Row(
              children: [
                Expanded(
                  child: _ReceiptWheel(
                    24,
                    hour,
                    (n) => change(() => hour = n),
                    () => toggleKeyboard(selectedField: 3),
                    key: ValueKey('hour-$wheelVersion'),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Text(
                    ':',
                    style: type(36, weight: strong, color: context.text),
                  ),
                ),
                Expanded(
                  child: _ReceiptWheel(
                    60,
                    minute,
                    (n) => change(() => minute = n),
                    () => toggleKeyboard(selectedField: 4),
                    key: ValueKey('minute-$wheelVersion'),
                  ),
                ),
              ],
            ),
          ),
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    gray,
                    gray.withValues(alpha: 0),
                    gray.withValues(alpha: 0),
                    gray,
                  ],
                  stops: const [0, .355, .645, 1],
                ),
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ],
      ),
    ),
  );

  Widget shortcuts() {
    final labels = clock ? ['零点', '早上', '中午', '晚上'] : ['今天', '昨天', '前天'];
    const hours = [0, 8, 12, 20];
    return Row(
      children: [
        for (int i = 0; i < labels.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: _ReceiptAction(
              labels[i],
              () => clock ? chooseTime(hours[i]) : chooseDay(-i),
              height: 44,
              active: clock ? minute == 0 && hour == hours[i] : day == -i,
              key: Key('date-shortcut-$i'),
            ),
          ),
        ],
      ],
    );
  }

  Widget keypad() => GridView.count(
    padding: EdgeInsets.zero,
    physics: const NeverScrollableScrollPhysics(),
    crossAxisCount: 3,
    crossAxisSpacing: 10,
    mainAxisSpacing: 10,
    mainAxisExtent: 58,
    children: [
      for (final key in [
        '1',
        '2',
        '3',
        '4',
        '5',
        '6',
        '7',
        '8',
        '9',
        '下一格',
        '0',
        '⌫',
      ])
        Semantics(
          button: true,
          label: key == '⌫' ? '退格' : null,
          child: GestureDetector(
            key: Key('date-key-$key'),
            onTap: () => press(key),
            child: Container(
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                color: gray,
              ),
              child: key == '⌫'
                  ? Icon(
                      Icons.backspace_outlined,
                      size: 19,
                      color: context.text,
                    )
                  : fitText(
                      key,
                      type(
                        key == '下一格' ? 15 : 25,
                        weight: semibold,
                        color: context.text,
                      ),
                    ),
            ),
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (ctx, box) {
        final h = widget.timeOnly
            ? (keyboard ? 510.0 : 494.0)
            : keyboard
            ? 555.0
            : box.maxHeight.clamp(548.0, 652.0);
        return AnimatedSize(
          duration: speed(245),
          curve: Curves.easeOutCubic,
          alignment: Alignment.bottomCenter,
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SizedBox(
              height: h,
              child: Column(
                children: [
                  titleBar(),
                  if (!widget.timeOnly || keyboard) tag(),
                  if (keyboard) ...[
                    const Spacer(),
                    SizedBox(height: 262, child: keypad()),
                  ] else ...[
                    const SizedBox(height: 9),
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: speed(198),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        child: scheduling
                            ? planOptions()
                            : Column(
                                key: ValueKey(clock),
                                children: [
                                  Expanded(
                                    child: clock ? wheels() : calendar(),
                                  ),
                                  const SizedBox(height: 12),
                                  shortcuts(),
                                ],
                              ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  _ReceiptAction('完成', submit, key: const Key('date-confirm')),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ReceiptWheel extends StatefulWidget {
  const _ReceiptWheel(
    this.count,
    this.value,
    this.select,
    this.typeValue, {
    super.key,
  });
  final VoidCallback typeValue;
  final int count, value;
  final ValueChanged<int> select;
  @override
  State<_ReceiptWheel> createState() => _ReceiptWheelState();
}

class _ReceiptWheelState extends State<_ReceiptWheel> {
  late final controller = FixedExtentScrollController(
    initialItem: widget.count * 100 + widget.value,
  );
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void step(int delta) {
    if (!controller.hasClients) return;
    controller.jumpToItem(controller.selectedItem + delta);
  }

  @override
  Widget build(BuildContext context) {
    final hours = widget.count == 24;
    String read(int delta) =>
        '${(widget.value + delta) % widget.count} ${hours ? "点" : "分"}';
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: hours ? '小时' : '分钟',
      value: read(0),
      increasedValue: read(1),
      decreasedValue: read(-1),
      onIncrease: () => step(1),
      onDecrease: () => step(-1),
      onTap: widget.typeValue,
      hint: '点按用数字键输入',
      child: ListWheelScrollView.useDelegate(
        controller: controller,
        physics: const FixedExtentScrollPhysics(),
        itemExtent: 51,
        diameterRatio: 1.65,
        perspective: .002,
        useMagnifier: true,
        magnification: 1.6,
        overAndUnderCenterOpacity: .63,
        onSelectedItemChanged: (n) => widget.select(n % widget.count),
        childDelegate: ListWheelChildBuilderDelegate(
          builder: (ctx, index) {
            final n = index % widget.count;
            return Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: fitText(
                  two(n),
                  type(25, weight: strong, color: context.text),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _YearRuler extends StatefulWidget {
  const _YearRuler(this.year, this.select, this.reduce);
  final int year;
  final bool reduce;
  final ValueChanged<int> select;
  @override
  State<_YearRuler> createState() => _YearRulerState();
}

class _YearRulerState extends State<_YearRuler> {
  late final controller = PageController(
    initialPage: widget.year - 1900,
    viewportFraction: .2,
  );
  @override
  void didUpdateWidget(_YearRuler old) {
    super.didUpdateWidget(old);
    if (!controller.hasClients ||
        old.year == widget.year ||
        controller.page?.round() == widget.year - 1900) {
      return;
    }
    final page = widget.year - 1900;
    if (widget.reduce) {
      controller.jumpToPage(page);
    } else {
      controller.animateToPage(
        page,
        duration: const Duration(milliseconds: 215),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.topCenter,
    children: [
      PageView.builder(
        key: const Key('year-ruler'),
        controller: controller,
        itemCount: 300,
        onPageChanged: (n) => widget.select(1900 + n),
        itemBuilder: (ctx, n) {
          final y = n + 1900, on = y == widget.year;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.select(y),
            child: Column(
              children: [
                SizedBox(
                  height: 22,
                  child: Stack(
                    alignment: Alignment.topCenter,
                    children: [
                      for (int i = 0; i < 6; i++)
                        Align(
                          alignment: Alignment((i - 3) / 3, -1),
                          child: Container(
                            width: i == 3 ? 1.65 : 1,
                            height: i == 3 ? 18 : 9,
                            color: ctx.secondary.withValues(
                              alpha: i == 3 ? .59 : .23,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                SizedBox(
                  height: 22,
                  child: fitText(
                    '$y',
                    type(
                      17,
                      color: on ? ctx.text : ctx.secondary,
                      weight: strong,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
      IgnorePointer(
        child: Container(
          width: 2.5,
          height: 24,
          color: _ReceiptDateInputState.red,
        ),
      ),
    ],
  );
}

class _InputTicketFill extends CustomPainter {
  const _InputTicketFill(this.color, this.rule, this.withSchedule);
  final Color color, rule;
  final bool withSchedule;
  @override
  void paint(Canvas c, Size s) {
    final splits = withSchedule ? const [.44, .76] : const [.63];
    final p = Path()
      ..fillType = PathFillType.evenOdd
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(20)),
      );
    for (final split in splits) {
      final x = s.width * split;
      p
        ..addOval(Rect.fromCircle(center: Offset(x, 0), radius: 7))
        ..addOval(Rect.fromCircle(center: Offset(x, s.height), radius: 7));
    }
    c.save();
    c.clipRect(Offset.zero & s);
    c.drawPath(p, Paint()..color = color);
    c.restore();
    final pen = Paint()
      ..color = rule.withValues(alpha: .36)
      ..strokeWidth = 1.25;
    for (final split in splits) {
      final x = s.width * split;
      for (double y = 13; y < s.height - 13; y += 9) {
        c.drawLine(Offset(x, y), Offset(x, y + 5), pen);
      }
    }
  }

  @override
  bool shouldRepaint(_InputTicketFill old) =>
      old.color != color ||
      old.rule != rule ||
      old.withSchedule != withSchedule;
}

class _TimeTicks extends CustomPainter {
  const _TimeTicks(this.color);
  final Color color;
  @override
  void paint(Canvas c, Size s) {
    final p = Paint()..strokeCap = StrokeCap.round;
    for (int i = -16; i <= 16; i++) {
      final y = s.height / 2 + i * 10.5;
      final big = i % 5 == 0;
      final width = i == 0
          ? 30.0
          : big
          ? 17.0
          : 8.0;
      p
        ..strokeWidth = i == 0 ? 2.4 : 1.2
        ..color = i == 0
            ? _ReceiptDateInputState.red
            : color.withValues(alpha: big ? .76 : .36);
      for (final start in [
        i == 0 ? 8.0 : 13.0,
        i == 0 ? s.width - 38 : s.width - 13 - width,
      ]) {
        c.drawLine(Offset(start, y), Offset(start + width, y), p);
      }
    }
  }

  @override
  bool shouldRepaint(_TimeTicks old) => old.color != color;
}
