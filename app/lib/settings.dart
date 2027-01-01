part of 'main.dart';

extension _ClassicSettings on _OverviewState {
  Future<bool> _hasServiceKey() => savedKey(online.root);

  Future<void> classicSettings() async {
    var api = _hasServiceKey();
    await preferenceScreen('设置', (ctx, refresh) {
      VoidCallback open(Future<void> Function() go) => () async {
        await go();
        if (mounted && ctx.mounted) refresh();
      };
      final access = [
        for (final service in Online.values)
          if (online.enabled(service)) service.label,
        if (brandStore?.enabled == true) '品牌图标',
      ];
      final pending = _setupReminders.length;
      return [
        if (pending > 0)
          _Section.preferences([
            _ServiceRow(
              '待设置项',
              open(setupPage),
              icon: LucideIcons.list_checks,
              trailing: _PendingCount(pending),
              key: const Key('setup-settings'),
            ),
          ]),
        _Section.preferences([
          _ServiceRow(
            '记账',
            open(bookSettings),
            value: weeklyFocus ? '周预算' : '月预算',
            icon: LucideIcons.book_open,
            key: const Key('book-settings'),
          ),
          _ServiceRow(
            '语音整理',
            open(() async {
              await openSpeechSettings();
              if (mounted) api = _hasServiceKey();
            }),
            value: speechModeLabel,
            icon: LucideIcons.mic,
            key: const Key('speech-settings'),
          ),
          _ServiceRow(
            '图片整理',
            open(() async {
              await receiptSettings();
              if (mounted) api = _hasServiceKey();
            }),
            value: receiptModeLabel,
            icon: LucideIcons.image,
            key: const Key('receipt-settings'),
          ),
          _ServiceRow(
            '消息通知',
            open(reminderPage),
            icon: LucideIcons.bell,
            value: reminderLabel,
          ),
          _ServiceRow(
            '汇率',
            open(ratesPage),
            icon: LucideIcons.arrow_right_left,
            value: ctx.english ? book.base : currencies[book.base] ?? book.base,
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
            '语言',
            open(chooseLanguage),
            icon: LucideIcons.languages,
            value: prefs['language'] == 'en' ? 'English' : '简体中文',
            key: const Key('language'),
          ),
        ], title: '偏好'),
        _Section.preferences([
          _ServiceRow(
            '应用锁',
            open(gateSettings),
            icon: LucideIcons.lock_keyhole,
            key: const Key('app-lock'),
            value: gateLabel(lockDelay),
          ),
          _ServiceRow(
            '联网',
            open(onlinePage),
            value: access.isEmpty
                ? '关闭'
                : ctx.english
                ? '${access.length} enabled'
                : '已开启 ${access.length} 项',
            icon: LucideIcons.globe,
          ),
        ], title: '隐私'),
        _Section.preferences([
          FutureBuilder<bool>(
            future: api,
            builder: (context, key) => _ServiceRow(
              'AI 助手',
              open(() async {
                await assistantSettings();
                if (mounted) api = _hasServiceKey();
              }),
              key: const Key('settings-chat'),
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
          _ServiceRow(
            '使用引导',
            open(startTour),
            icon: LucideIcons.circle_play,
            key: const Key('replay-tour'),
          ),
          _ServiceRow(
            '关于',
            open(aboutPage),
            icon: LucideIcons.info,
            value: switch (_pendingRelease) {
              final release? when _canRemind(release) =>
                ctx.english
                    ? 'Update ${release.version}'
                    : '更新 · ${release.version}',
              _ => appVersion,
            },
          ),
        ]),
      ];
    });
  }

  Future<void> _classicBudget({bool weekly = false, bool focus = false}) async {
    final ledger = book;
    final period = weekly ? BudgetCycle.week : BudgetCycle.month;
    final prior = period.limit(book);
    final n = await budgetInput(
      weekly ? '每周预算' : '每月预算',
      initial: prior == 0 ? null : prior,
      clear: true,
      cycle: focus ? period : null,
      onCycle: (next) => weekly = next == BudgetCycle.week,
    );
    if (n == null || !mounted || !identical(book, ledger)) return;
    final title = weekly ? '每周预算' : '每月预算';
    final selected = weekly ? BudgetCycle.week : BudgetCycle.month;
    final other = weekly ? BudgetCycle.month : BudgetCycle.week;
    final previous = selected.limit(book);
    final previousFocus = budgetCycle;
    mutate(() {
      if (!book.demo) prefs[_Setup.budget.confirmed] = true;
      if (n > 0 && (focus || focusLimit == 0)) {
        prefs[BudgetCycle.preference] = selected.name;
      } else if (n == 0 && budgetCycle == selected && other.limit(book) > 0) {
        prefs[BudgetCycle.preference] = other.name;
      }
      if (weekly) {
        book.weekBudget = n;
      } else {
        book.budget = n;
      }
    });
    notice(
      n == 0 ? '已关闭$title' : '$title ${hidden ? '••••' : book.showTotal(n)}',
      undo: n == 0 && previous > 0
          ? () {
              if (!mounted ||
                  !identical(book, ledger) ||
                  selected.limit(book) != 0) {
                return;
              }
              mutate(() {
                if (weekly) {
                  book.weekBudget = previous;
                } else {
                  book.budget = previous;
                }
                prefs[BudgetCycle.preference] = previousFocus.name;
              });
            }
          : null,
    );
  }

  Future<void> choosePlusAction() async {
    final voice = await serviceSheet<bool>(
      (ctx) => _Section([
        for (final voice in [false, true])
          _ChoiceItem(
            ctx.uiLabel(voice ? '语音记账' : '随手记'),
            '',
            holdVoice == voice,
            () => Navigator.pop(ctx, voice),
            mark: _SettingsGlyph(
              voice ? LucideIcons.mic : LucideIcons.zap,
              ctx.text,
            ),
          ),
      ]),
    );
    if (mounted && voice != null) {
      setPreference('holdVoice', voice);
    }
  }

  List<Widget> classicBookOptions(BuildContext ctx, VoidCallback refresh) {
    VoidCallback open(Future<void> Function() go) => () async {
      await go();
      refresh();
    };
    final favorite = prefs['favorite'] as String? ?? '';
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
          value: ctx.itemCount(count),
        ),
        _ServiceRow(
          '常用商家',
          open(() => merchantShortcuts()),
          key: const Key('merchant-settings'),
          value: ctx.itemCount(
            _shopMenus(book).values.expand((v) => v).toSet().length,
          ),
          icon: LucideIcons.store,
        ),
        _ServiceRow(
          '随手记',
          open(templatesPage),
          icon: LucideIcons.zap,
          value: ctx.itemCount(book.templates.length),
        ),
        _ServiceRow(
          '长按加号',
          open(choosePlusAction),
          value: holdVoice ? '语音记账' : '随手记',
          icon: Icons.touch_app_outlined,
        ),
        _ServiceRow(
          '长按搜索',
          open(chooseFavorite),
          icon: Icons.search_rounded,
          key: const Key('search-hold-action'),
          value: favorite.isEmpty ? '未设置' : _pressLabel(favorite),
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
              ? '${ctx.uiLabel('待确认')} ${payments.rows.length}'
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
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
          child: OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            overflowAlignment: OverflowBarAlignment.start,
            spacing: 12,
            overflowSpacing: 4,
            children: [
              Text(ctx.uiLabel('概览显示'), style: type(16, weight: strong)),
              SizedBox(
                width: math.max(
                  142,
                  MediaQuery.textScalerOf(ctx).scale(14) *
                          (ctx.english ? 9 : 6) +
                      34,
                ),
                child: _Segments(
                  const ['周预算', '月预算'],
                  weeklyFocus ? 0 : 1,
                  (i) {
                    if ((i == 0) == weeklyFocus) return;
                    tick();
                    setPreference(
                      BudgetCycle.preference,
                      i == 0 ? 'week' : 'month',
                    );
                    refresh();
                  },
                  key: const Key('settings-budget-focus'),
                  touchHeight: 48,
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
          value: book.caps.isEmpty ? '未设置' : ctx.itemCount(book.caps.length),
        ),
      ], title: '预算'),
      _Section.preferences([
        _ServiceRow(
          '每周起始日',
          open(() => setStart(week: true)),
          icon: LucideIcons.calendar_range,
          value: ctx.shortWeekday(book.weekStart),
        ),
        _ServiceRow(
          '月报起始日',
          open(() => setStart(week: false)),
          icon: LucideIcons.calendar_days,
          value: ctx.dayNumber(book.statementDay),
        ),
      ], title: '账期'),
      _Section.preferences([
        _ServiceRow(
          '周期账单',
          open(plansPage),
          icon: LucideIcons.files,
          value: ctx.itemCount(
            book.nextBills.where((p) => p.intent == Flow.expense).length,
          ),
        ),
        _ServiceRow(
          '到期自动记账',
          open(() => _changeBilling(!_billingEnabled)),
          icon: LucideIcons.repeat,
          on: _billingEnabled,
        ),
        if (_billingEnabled)
          _ServiceRow(
            '起始日期',
            book.demo ? null : open(_autoStart),
            icon: LucideIcons.calendar_check,
            value: _longDay(d),
          ),
      ], title: '周期账单设置'),
    ];
  }

  String gateLabel(int value) => switch (value) {
    0 => '离开即锁',
    1 => '1 分钟后',
    5 => '5 分钟后',
    _ => '未开启',
  };
  Future<void> gateSettings() async {
    await readLockDelay();
    if (!mounted) return;
    int? pending;
    await preferenceScreen('应用锁', (ctx, refresh) {
      Future<void> apply(int next) async {
        if (!mounted || pending != null) return;
        if (next == lockDelay) {
          if (next < 0) setPreference(_Setup.lock.confirmed, true);
          return;
        }
        pending = next;
        refresh();
        try {
          final result = await device.invokeMethod<int>('configureLock', next);
          if (result == null || !mounted) return;
          change(() => lockDelay = result, local: true);
          setPreference(_Setup.lock.confirmed, true);
          await device.invokeMethod<void>('privacy', hidden);
          await syncWidgets();
        } on PlatformException catch (e) {
          if (mounted) notice(e.message ?? '暂时无法设置应用锁');
        } on MissingPluginException {
          if (mounted) notice('当前设备不支持应用锁');
        } finally {
          pending = null;
          refresh();
        }
      }

      return [
        _Section(
          [
            for (final value in const [0, 1, 5])
              _PreferenceChoice(
                gateLabel(value),
                () => apply(value),
                value == lockDelay,
                busy: pending == value,
                key: Key('lock-delay-$value'),
              ),
          ],
          title: ctx.english ? 'Auto-lock' : '自动锁定',
          lineInset: 16,
          note: ctx.uiLabel('使用系统身份验证。开启后桌面隐藏金额，并禁止截屏。'),
        ),
        _Section([
          _PreferenceChoice(
            lockDelay >= 0
                ? (ctx.english ? 'Turn off app lock' : '关闭应用锁')
                : '未开启',
            () => apply(-1),
            lockDelay < 0,
            busy: pending == -1,
            key: const Key('lock-delay--1'),
          ),
        ]),
      ];
    });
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
    return [
      _Section([
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 5, 12, 17),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (int i = 0; i < 3; i++)
                Expanded(
                  child: _StyleChoice(
                    label: ctx.uiLabel(_themeTitles[i]),
                    active: widget.mode.index == i,
                    onTap: () => pick(i),
                    preview: _Miniature(theme: i, tall: true),
                  ),
                ),
            ],
          ),
        ),
        _ServiceRow(
          '控件样式',
          open(controlStyleSheet),
          icon: Icons.layers_outlined,
          value: dockStyle.label,
          key: const Key('control-style'),
        ),
        _lookRow(_Look.pool, refresh, key: const Key('calendar-pool-toggle')),
      ], title: '主题'),
      _Section.preferences([
        _ServiceRow(
          '概览布局',
          open(layoutPage),
          icon: Icons.dashboard_outlined,
          key: const Key('layout'),
          value: prefs['summaryFirst'] == true ? '汇总' : '小票',
        ),
        _ServiceRow(
          '建议',
          open(manageInsights),
          icon: LucideIcons.lightbulb,
          value:
              prefs['insights'] == false ||
                  mutedIdeas.length == InsightKind.values.length
              ? ctx.uiLabel('关闭')
              : mutedIdeas.isEmpty
              ? ''
              : ctx.uiLabel('自定义'),
          key: const Key('insights-toggle'),
        ),
        _ServiceRow(
          '桌面组件',
          open(widgetPage),
          icon: LucideIcons.panels_top_left,
        ),
      ], title: '内容'),
      _Section.preferences([
        _lookRow(_Look.hidden, refresh, key: const Key('amount-private')),
        _lookRow(_Look.film, refresh, key: const Key('film-toggle')),
      ], title: '金额显示'),
      _Section.preferences([
        _lookRow(_Look.haptics, refresh),
        _lookRow(_Look.reduced, refresh),
      ], title: '操作反馈'),
    ];
  }
}
