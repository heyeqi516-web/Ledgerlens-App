part of 'main.dart';

extension _ClassicSettings on _OverviewState {
  Future<bool> _hasServiceKey() async {
    try {
      return online.root.isNotEmpty &&
          await accessKey<bool>(online.scope, 'exists') == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> classicSettings() async {
    var api = _hasServiceKey();
    await preferenceScreen('设置', (ctx, refresh) {
      VoidCallback open(Future<void> Function() go) => () async {
        await go();
        if (mounted && ctx.mounted) refresh();
      };
      final access = [
        if (online.enabled(Online.fiat) || online.enabled(Online.coins)) '汇率',
        if (online.enabled(Online.chat)) 'AI',
        if (online.enabled(Online.weather)) '天气',
        if (online.enabled(Online.updates)) '查更新',
        if (online.enabled(Online.icons) || brandStore?.enabled == true) '图标',
      ];
      return [
        _Section.preferences([
          _ServiceRow(
            '记账',
            open(bookSettings),
            value: weeklyFocus ? '周预算' : '月预算',
            icon: LucideIcons.book_open,
            key: const Key('book-settings'),
          ),
          _ServiceRow(
            '账单提醒',
            open(reminderPage),
            icon: LucideIcons.bell,
            value: reminderLabel,
          ),
          _ServiceRow('数据与备份', open(backupPage), icon: LucideIcons.hard_drive),
        ], title: '账本'),
        _Section.preferences([
          _ServiceRow(
            '外观',
            open(appearancePage),
            icon: LucideIcons.palette,
            value: _themeTitles[widget.mode.index],
            key: const Key('appearance'),
          ),
          _ServiceRow(
            '汇率',
            open(ratesPage),
            icon: LucideIcons.arrow_right_left,
            value: currencies[book.base] ?? book.base,
          ),
          _ServiceRow(
            '联网',
            open(onlinePage),
            value: access.isEmpty ? '关闭' : '已开启 ${access.length} 项',
            icon: LucideIcons.globe,
          ),
        ], title: '偏好'),
        _Section.preferences([
          FutureBuilder<bool>(
            future: api,
            builder: (context, key) => _ServiceRow(
              'AI 助手',
              open(() async {
                await assistantSettings();
                if (mounted) api = _hasServiceKey();
              }),
              icon: LucideIcons.sparkles,
              value:
                  key.data == true &&
                      online.enabled(Online.chat) &&
                      prefs['respondOnline'] == true
                  ? '在线'
                  : '本机',
            ),
          ),
          _ServiceRow(
            '电脑助手',
            open(phoneAgent),
            key: const Key('phone-agent'),
            icon: LucideIcons.laptop,
            value: '局域网',
          ),
        ], title: '助手'),
        _Section.preferences([
          if (!book.demo)
            _ServiceRow(
              '设置清单',
              open(setupPage),
              icon: LucideIcons.list_checks,
              value: setupStatus,
              key: const Key('setup-settings'),
            ),
          _ServiceRow(
            '关于',
            open(aboutPage),
            icon: LucideIcons.info,
            value: appVersion,
          ),
        ]),
      ];
    });
  }

  Future<void> _classicBudget({bool weekly = false, bool focus = false}) async {
    final title = weekly ? '每周预算' : '每月预算';
    final prior = weekly ? book.weekBudget : book.budget;
    final n = await budgetInput(
      title,
      initial: prior == 0 ? null : prior,
      clear: true,
    );
    if (n == null || !mounted) return;
    mutate(() {
      if (!book.demo) prefs[_Setup.budget.confirmed] = true;
      if (focus) prefs['budget.focus'] = weekly ? 'week' : 'month';
      if (weekly) {
        book.weekBudget = n;
      } else {
        book.budget = n;
      }
    });
    notice(
      n == 0 ? '已关闭$title' : '$title ${hidden ? '••••' : book.showTotal(n)}',
    );
  }

  List<Widget> classicBookOptions(BuildContext ctx, VoidCallback refresh) {
    VoidCallback open(Future<void> Function() go) => () async {
      await go();
      refresh();
    };
    String budgetValue(int n) => n == 0
        ? '未设置'
        : hidden
        ? '••••'
        : book.showTotal(n, compact: true);
    final count = book.categories
        .where((c) => !c.hidden && c.parent.isEmpty)
        .length;
    final d = parseDate(book.options['autoFrom'] ?? '') ?? 0;
    return [
      _Section.preferences([
        _ServiceRow(
          '分类',
          open(manageCategories),
          icon: LucideIcons.layout_grid,
          value: '$count 个',
        ),
        _ServiceRow(
          '常用商家',
          open(() => merchantShortcuts()),
          key: const Key('merchant-settings'),
          value: '${_shopMenus(book).values.expand((v) => v).toSet().length} 个',
          icon: LucideIcons.store,
        ),
        _ServiceRow(
          '随手记',
          open(templatesPage),
          icon: LucideIcons.zap,
          value: '${book.templates.length} 个',
        ),
        _ServiceRow(
          'Ledgerlens 自动更新',
          () => device.invokeMethod<void>('updateSettings'),
          icon: LucideIcons.repeat,
        ),
        _ServiceRow(
          '支付通知记账',
          open(paymentPage),
          icon: LucideIcons.bell_ring,
          key: const Key('payment-notices'),
          value: payments.rows.isNotEmpty
              ? '待确认 ${payments.rows.length}'
              : book.options['payment.auto'] == true
              ? '自动'
              : book.options['payment.wx'] == true ||
                    book.options['payment.ali'] == true
              ? '待确认'
              : '关闭',
        ),
      ], title: '快捷记账'),
      _Section.preferences([
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: fitText(
                  '概览显示',
                  type(16, weight: strong),
                  alignment: Alignment.centerLeft,
                ),
              ),
              SizedBox(
                width: 142,
                child: _Segments(
                  const ['周预算', '月预算'],
                  weeklyFocus ? 0 : 1,
                  (i) {
                    if ((i == 0) == weeklyFocus) return;
                    tick();
                    setPreference('budget.focus', i == 0 ? 'week' : 'month');
                    refresh();
                  },
                  key: const Key('settings-budget-focus'),
                  height: 36,
                  reduce: reduce,
                ),
              ),
            ],
          ),
        ),
        _ServiceRow(
          '每月预算',
          open(_classicBudget),
          icon: LucideIcons.target,
          value: budgetValue(book.budget),
          key: const Key('monthly-budget'),
        ),
        _ServiceRow(
          '每周预算',
          open(() => _classicBudget(weekly: true)),
          icon: LucideIcons.calendar_days,
          value: budgetValue(book.weekBudget),
          key: const Key('weekly-budget'),
        ),
        _ServiceRow(
          '分类预算',
          open(classicCategoryBudgets),
          icon: LucideIcons.chart_pie,
          value: book.caps.isEmpty ? '未设置' : '${book.caps.length} 个',
        ),
      ], title: '预算'),
      _Section.preferences([
        _ServiceRow(
          '每周起始日',
          open(() => setStart(week: true)),
          icon: LucideIcons.calendar_range,
          value: '周${'一二三四五六日'[book.weekStart - 1]}',
        ),
        _ServiceRow(
          '月报起始日',
          open(() => setStart(week: false)),
          icon: LucideIcons.calendar_days,
          value: '${book.statementDay} 号',
        ),
      ], title: '账期'),
      _Section.preferences([
        _ServiceRow(
          '周期账单',
          open(plansPage),
          icon: LucideIcons.files,
          value:
              '${book.nextBills.where((p) => p.intent == Flow.expense).length} 个',
        ),
        _ServiceRow(
          '到期自动记账',
          open(() => _changeBilling(!_billingEnabled)),
          icon: LucideIcons.repeat,
          on: _billingEnabled,
        ),
        if (_billingEnabled)
          _ServiceRow(
            '开始记账',
            book.demo ? null : open(_autoStart),
            icon: LucideIcons.calendar_check,
            value: _longDay(d),
            chevron: false,
          ),
      ], title: '周期与提醒'),
    ];
  }

  List<Widget> classicLooks(
    BuildContext ctx,
    VoidCallback refresh,
    ValueChanged<int> pick,
  ) {
    VoidCallback open(Future<void> Function() go) => () async {
      await go();
      refresh();
    };
    VoidCallback flip(VoidCallback go) => () {
      tick();
      change(go);
      refresh();
    };
    final weather = online.enabled(Online.weather);
    return [
      _Section([
        const SizedBox(height: 6),
        const _ServiceRow('深色模式', null, icon: LucideIcons.palette),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 5, 12, 17),
          child: Row(
            children: [
              for (int i = 0; i < 3; i++)
                Expanded(
                  child: _StyleChoice(
                    label: _themeTitles[i],
                    active: widget.mode.index == i,
                    onTap: () => pick(i),
                    preview: _Miniature(theme: i, tall: true),
                  ),
                ),
            ],
          ),
        ),
        _ServiceRow(
          '界面布置',
          open(layoutPage),
          icon: Icons.dashboard_outlined,
          key: const Key('layout'),
        ),
      ], title: '界面'),
      _Section([
        _ServiceRow(
          '隐藏金额',
          flip(() => hidden = !hidden),
          icon: Icons.visibility_off_outlined,
          on: hidden,
          key: const Key('amount-private'),
        ),
        _ServiceRow(
          '卡片保护膜',
          () {
            unveiled.clear();
            setPreference('film', !cardFilm);
            refresh();
          },
          icon: Icons.sticky_note_2_outlined,
          on: cardFilm,
          key: const Key('film-toggle'),
        ),
      ], title: '隐私'),
      _Section([
        _ServiceRow(
          '日历天气效果',
          () async {
            if (weather) {
              prefs.remove('skyPreview');
              change(() => online.setAllowed(Online.weather, false));
              await persist(settingsOnly: true);
            } else if (await allow(Online.weather) && mounted) {
              setPreference('skyEffects', true);
            }
            refresh();
          },
          icon: Icons.thunderstorm_outlined,
          detail: weather ? '' : '长按可离线预览',
          hold: weather ? null : open(weatherPage),
          on: weather,
          key: const Key('calendar-weather-switch'),
        ),
        if (weather)
          _ServiceRow(
            '天气城市与定位',
            open(weatherPage),
            icon: Icons.my_location_rounded,
            value: weatherData?['place']?['name'] ?? '未设置',
          ),
        _ServiceRow('桌面组件', open(widgetPage), icon: Icons.widgets_outlined),
      ], title: '天气与组件'),
      _Section([
        _ServiceRow(
          '震动反馈',
          flip(() => haptics = !haptics),
          icon: Icons.vibration_rounded,
          on: haptics,
        ),
        _ServiceRow(
          '减弱动效',
          flip(() => reduced = !reduced),
          on: reduced,
          icon: Icons.motion_photos_off_outlined,
        ),
      ], title: '操作反馈'),
    ];
  }
}
