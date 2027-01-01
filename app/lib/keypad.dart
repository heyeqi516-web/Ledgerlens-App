part of 'main.dart';

String enterKey(String current, String key, int digits) {
  if (key == '⌫') {
    return current.isEmpty ? '' : current.substring(0, current.length - 1);
  }
  if (key == 'clear') return '';
  if (current.length >= 84) return current;
  final term = current.split(RegExp('[+−]')).last;
  if (key == '+' || key == '−') {
    if (current.isEmpty) return '';
    if (term.isEmpty) return current.substring(0, current.length - 1) + key;
    return (current.endsWith('.')
            ? current.substring(0, current.length - 1)
            : current) +
        key;
  }
  if (key == '.') {
    if (digits == 0 || term.contains('.')) return current;
    return '$current${term.isEmpty ? "0" : ""}.';
  }
  if (term == '0') return current.substring(0, current.length - 1) + key;
  if (term.contains('.') && term.split('.').last.length >= digits) {
    return current;
  }
  final plain = term.replaceAll('.', '');
  if (plain.length >= 14 ||
      (!term.contains('.') && plain.length + digits >= 14)) {
    return current;
  }
  return current + key;
}

class _MoneyKeys extends StatelessWidget {
  const _MoneyKeys({
    required this.press,
    required this.accept,
    this.again,
    this.height = 225,
    this.label = '完成',
    this.reduce = false,
    this.wideFinish = false,
  });
  final ValueChanged<String> press;
  final VoidCallback? accept, again;
  final String label;
  final double height;
  final bool reduce, wideFinish;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: Column(
      children: [
        for (final row in [
          ['1', '2', '3', '⌫'],
          ['4', '5', '6', '+'],
          ['7', '8', '9', '−'],
          ['.', '0', if (!wideFinish) again == null ? '清空' : '再记', label],
        ])
          Expanded(
            child: Row(
              children: [
                for (final key in row)
                  Expanded(
                    flex: key == label && wideFinish ? 2 : 1,
                    child: Padding(
                      padding: const EdgeInsets.all(3.5),
                      child: _Keycap(
                        value: key,
                        action: key == label
                            ? accept
                            : key == '再记'
                            ? again
                            : () => press(key == '清空' ? 'clear' : key),
                        longPress: key == '⌫' ? () => press('clear') : null,
                        primary: key == label,
                        reduce: reduce,
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    ),
  );
}

class _Keycap extends StatefulWidget {
  const _Keycap({
    required this.value,
    required this.action,
    this.longPress,
    required this.primary,
    required this.reduce,
  });
  final String value;
  final VoidCallback? action, longPress;
  final bool primary, reduce;
  @override
  State<_Keycap> createState() => _KeycapState();
}

class _KeycapState extends State<_Keycap> {
  bool down = false;
  @override
  Widget build(BuildContext context) {
    final text = widget.value, number = '1234567890.'.contains(text);
    final color = widget.primary
        ? context.text
        : number
        ? context.surface
        : context.classic
        ? (context.dark ? const Color(0xff2e2e34) : const Color(0xffeaeaf0))
        : mix(context.sheet, context.text, .075);
    final fg = widget.primary ? context.surface : context.text;
    return Semantics(
      button: true,
      label: switch (text) {
        '⌫' => '退格',
        '+' => '加',
        '−' => '减',
        '.' => '小数点',
        _ => text,
      },
      hint: widget.longPress == null ? null : '长按清空',
      excludeSemantics: true,
      onTap: widget.action,
      onLongPress: widget.longPress,
      enabled: widget.action != null,
      child: GestureDetector(
        key: Key('key-$text'),
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => down = true),
        onTapCancel: () => setState(() => down = false),
        onTapUp: (_) => setState(() => down = false),
        onLongPress: widget.longPress,
        onTap: widget.action,
        child: AnimatedScale(
          duration: Duration(milliseconds: widget.reduce ? 0 : 85),
          scale: down ? .955 : 1,
          child: AnimatedContainer(
            duration: Duration(milliseconds: widget.reduce ? 0 : 80),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              color: down ? mix(color, fg, .16) : color,
              boxShadow: [
                if (!context.classic && !context.dark && !widget.primary)
                  const BoxShadow(
                    color: Color(0x09000000),
                    offset: Offset(0, 1),
                    blurRadius: 1.8,
                  ),
              ],
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: number ? 5 : 9,
                vertical: 6,
              ),
              child: text == '⌫'
                  ? Icon(Icons.backspace_outlined, color: fg, size: 21)
                  : text == '+' || text == '−'
                  ? Icon(
                      text == '+' ? Icons.add_rounded : Icons.remove_rounded,
                      size: 25,
                      color: fg,
                    )
                  : fitText(
                      text,
                      type(
                        number ? 24 : 16.5,
                        weight: number ? semibold : strong,
                        color: fg,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

extension _DateFields on _OverviewState {
  Future<(int, String)?> chooseDay(
    int day,
    String time, {
    String title = '日期与时间',
  }) async {
    if (classic) return classicDay(day, time, title);
    DateTime month = monthOf(day);
    int hour = int.tryParse(time.split(':').first) ?? 12,
        minute = int.tryParse(time.split(':').last) ?? 0;
    bool clock = false;
    return panel<(int, String)>(
      title,
      (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          void step(int n) => refresh(() {
            final next = DateTime(month.year, month.month + n);
            if (next.year >= 1900 && next.year <= 2199) month = next;
          });
          final d = dateAt(day);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Segments(
                [
                  '${d.year}.${two(d.month)}.${two(d.day)}   ${week(d)}',
                  '${two(hour)}:${two(minute)}',
                ],
                clock ? 1 : 0,
                (i) => refresh(() => clock = i == 1),
                reduce: reduce,
              ),
              const SizedBox(height: 8),
              AnimatedSize(
                duration: Duration(milliseconds: reduce ? 0 : 210),
                curve: Curves.easeOutCubic,
                child: clock
                    ? SizedBox(
                        height: 238,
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
                                  child: _Wheel(
                                    max: 24,
                                    initial: hour,
                                    change: (i) => refresh(() => hour = i),
                                  ),
                                ),
                                Text(':', style: type(23, weight: strong)),
                                Expanded(
                                  child: _Wheel(
                                    max: 60,
                                    initial: minute,
                                    change: (i) => refresh(() => minute = i),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      )
                    : _MonthBrowser(
                        month: month,
                        reduce: reduce,
                        visit: (m) => refresh(() => month = m),
                        content: _Month(
                          month: month,
                          focus: day,
                          small: true,
                          hidden: true,
                          prefix: 'input',
                          tick: tick,
                          turn: step,
                          startOfWeek: book.weekStart,
                          pick: (i) {
                            tick();
                            refresh(() {
                              day = i;
                              month = monthOf(i);
                            });
                          },
                        ),
                      ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  _Button(
                    '现在',
                    () => refresh(() {
                      day = 0;
                      month = monthOf(0);
                      final n = DateTime.now();
                      hour = n.hour;
                      minute = n.minute;
                      clock = false;
                    }),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _Button(
                      '确定',
                      () => Navigator.pop(ctx, (
                        day,
                        '${two(hour)}:${two(minute)}',
                      )),
                      primary: true,
                      fill: true,
                      key: const Key('date-confirm'),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Future<int?> amountPanel(
    String title, {
    int? initial,
    String unit = 'CNY',
    String? note,
    bool clear = false,
    String clearText = '关闭预算',
    bool signed = false,
  }) async {
    String value = initial == null || hidden
        ? ''
        : rawUnits(initial, places(unit));
    String? error;
    bool replace = value.isNotEmpty;
    return panel<int>(title, (ctx) {
      // Keep the keypad mounted unchanged while the amount and validation
      // text update. Actions read the current draft even between frames.
      _MoneyKeys? keys;
      return StatefulBuilder(
        builder: (ctx, refresh) {
          final masked = hidden && replace;
          final n = calculate(value, digits: places(unit));
          return Column(
            children: [
              SizedBox(
                height: 53,
                child: fitText(
                  masked ? '••••' : cash(n ?? 0, unit),
                  type(34, weight: strong),
                ),
              ),
              SizedBox(
                height: 27,
                child: fitText(
                  error ?? (masked || value.isEmpty ? note ?? '' : value),
                  type(14, color: error != null ? ctx.accent : ctx.secondary),
                ),
              ),
              if (clear || signed)
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (clear)
                      _Button(
                        clearText,
                        () => Navigator.pop(ctx, 0),
                        danger: true,
                        small: true,
                      ),
                    if (signed && !masked)
                      _Button(
                        '切换正负',
                        () => refresh(() {
                          replace = false;
                          value = value.startsWith('-')
                              ? value.substring(1)
                              : '-$value';
                        }),
                        small: true,
                      ),
                  ],
                ),
              const SizedBox(height: 9),
              keys ??= _MoneyKeys(
                label: '保存',
                reduce: reduce,
                press: (k) {
                  tick();
                  refresh(() {
                    if (replace && (hidden || !['+', '−', '⌫'].contains(k))) {
                      value = '';
                    }
                    replace = false;
                    value = enterKey(value, k, places(unit));
                    error = null;
                  });
                },
                accept: () {
                  // Returning an untouched hidden initial value would mark
                  // it as a fresh, visible edit in the calling form.
                  if (hidden && replace) {
                    Navigator.pop(ctx);
                    return;
                  }
                  final current = calculate(value, digits: places(unit));
                  if (current == null || !signed && current <= 0) {
                    refresh(() => error = '请检查金额或算式');
                    return;
                  }
                  Navigator.pop(ctx, current);
                },
              ),
            ],
          );
        },
      );
    });
  }
}

class _Wheel extends StatefulWidget {
  const _Wheel({
    required this.max,
    required this.initial,
    required this.change,
  });
  final int max, initial;
  final ValueChanged<int> change;
  @override
  State<_Wheel> createState() => _WheelState();
}

class _WheelState extends State<_Wheel> {
  late final controller = FixedExtentScrollController(
    initialItem: widget.max * 100 + widget.initial,
  );
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListWheelScrollView.useDelegate(
    controller: controller,
    itemExtent: 46,
    diameterRatio: 1.75,
    physics: const FixedExtentScrollPhysics(),
    overAndUnderCenterOpacity: .4,
    useMagnifier: true,
    magnification: 1.12,
    onSelectedItemChanged: (i) => widget.change(i % widget.max),
    childDelegate: ListWheelChildLoopingListDelegate(
      children: [
        for (int n = 0; n < widget.max; n++)
          Center(
            child: Text(two(n), style: type(23, weight: semibold)),
          ),
      ],
    ),
  );
}
