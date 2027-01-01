part of 'main.dart';

enum _SetupGroup {
  ledger('记账与账期', LucideIcons.book_open),
  display('外观与显示', LucideIcons.palette),
  assistant('助手与整理', LucideIcons.sparkles),
  shortcuts('快捷记账', LucideIcons.zap),
  bills('账单与提醒', LucideIcons.bell),
  services('联网与汇率', LucideIcons.globe),
  privacy('隐私与备份', LucideIcons.lock_keyhole),
  feedback('操作反馈', Icons.touch_app_outlined);

  const _SetupGroup(this.title, this.icon);
  final String title;
  final IconData icon;
}

// Names are persisted. Keep old skip and confirmation keys across upgrades.
// The sample ledger can personalize this device, never the personal ledger.
enum _Setup {
  budget(_SetupGroup.ledger, '预算', LucideIcons.target, personal: true),
  week(_SetupGroup.ledger, '每周起始日', LucideIcons.calendar_range, personal: true),
  month(_SetupGroup.ledger, '月报起始日', LucideIcons.calendar_days, personal: true),
  accounts(
    _SetupGroup.ledger,
    '账户管理',
    Icons.credit_card_rounded,
    personal: true,
  ),
  caps(_SetupGroup.ledger, '分类预算', LucideIcons.chart_pie, personal: true),

  theme(_SetupGroup.display, '浅色与深色', Icons.contrast_rounded),
  style(_SetupGroup.display, '控件样式', Icons.layers_outlined),
  layout(_SetupGroup.display, '概览布局', Icons.dashboard_outlined),
  pool.look(_SetupGroup.display, _Look.pool),
  language(_SetupGroup.display, '语言', LucideIcons.languages),
  widgets(
    _SetupGroup.display,
    '桌面组件',
    LucideIcons.panels_top_left,
    personal: true,
  ),

  api(_SetupGroup.assistant, '助手 API', Icons.key_rounded),
  voice(_SetupGroup.assistant, '语音整理', LucideIcons.mic),
  receipt(_SetupGroup.assistant, '图片整理', LucideIcons.image),
  computer(_SetupGroup.assistant, '电脑助手', LucideIcons.laptop, personal: true),

  categories(
    _SetupGroup.shortcuts,
    '分类',
    LucideIcons.layout_grid,
    personal: true,
  ),
  merchants(_SetupGroup.shortcuts, '常用商家', LucideIcons.store, personal: true),
  templates(_SetupGroup.shortcuts, '随手记', LucideIcons.zap, personal: true),
  plus(_SetupGroup.shortcuts, '长按加号', Icons.touch_app_outlined),
  search(_SetupGroup.shortcuts, '长按搜索', Icons.search_rounded),
  payments(
    _SetupGroup.shortcuts,
    '支付通知记账',
    LucideIcons.bell_ring,
    personal: true,
  ),

  plans(_SetupGroup.bills, '周期账单', LucideIcons.repeat, personal: true),
  posting(
    _SetupGroup.bills,
    '到期自动记账',
    LucideIcons.calendar_check,
    personal: true,
  ),
  reminders(_SetupGroup.bills, '账单提醒', LucideIcons.bell),
  insights(_SetupGroup.bills, '建议', LucideIcons.lightbulb),

  network(_SetupGroup.services, '联网选项', LucideIcons.globe),
  brands(_SetupGroup.services, '品牌图标', LucideIcons.image),
  rates(_SetupGroup.services, '汇率', LucideIcons.arrow_right_left),

  lock(_SetupGroup.privacy, '应用锁', LucideIcons.lock_keyhole),
  hidden.look(_SetupGroup.privacy, _Look.hidden),
  film.look(_SetupGroup.privacy, _Look.film),
  backup(_SetupGroup.privacy, '自动备份', LucideIcons.archive, personal: true),

  haptics.look(_SetupGroup.feedback, _Look.haptics),
  reduced.look(_SetupGroup.feedback, _Look.reduced);

  const _Setup(this.group, this._label, this._icon, {this.personal = false})
    : control = null;
  const _Setup.look(this.group, this.control)
    : _label = null,
      _icon = null,
      personal = false;
  final _SetupGroup group;
  final bool personal;
  final _Look? control;
  final String? _label;
  final IconData? _icon;
  String get label => _label ?? control!.title;
  IconData get icon => _icon ?? control!.icon;
  String get confirmed => 'setup.confirmed.$name';
  // Reviewing a default and skipping it both dismiss only the reminder.
  // Never use this flag to infer configuration, permissions or consent.
  String get skip => 'setup.skip.$name';
}

extension _SetupChoices on _OverviewState {
  static const _until = 'setup.resume';

  // Compare with the same seed used on first open, including the standard
  // children. Never walk the user's entries or generate a second sample book.
  static final _baseline = (() {
    final seed = LedgerBook.blank();
    _addCommonChildren(seed);
    return seed.categories;
  })();

  bool get _customCategories {
    final current = book.categories;
    if (current.length != _baseline.length) return true;
    for (int i = 0; i < current.length; i++) {
      final a = current[i], b = _baseline[i];
      if (a.id != b.id ||
          a.name != b.name ||
          a.icon != b.icon ||
          a.parent != b.parent ||
          a.income != b.income ||
          a.hidden != b.hidden ||
          a.color != b.color ||
          a.symbol != b.symbol ||
          a.emblem != b.emblem) {
        return true;
      }
    }
    return false;
  }

  bool _configured(_Setup task) =>
      prefs[task.confirmed] == true ||
      switch (task) {
        _Setup.budget => book.budget > 0 || book.weekBudget > 0,
        _Setup.week => book.weekStart != 1,
        _Setup.month => book.statementDay != 1,
        _Setup.accounts => book.accounts.isNotEmpty,
        _Setup.caps => book.caps.isNotEmpty,
        _Setup.theme => prefs.containsKey('theme'),
        _Setup.style =>
          prefs.containsKey('dock') || prefs.containsKey('dockLabels'),
        _Setup.layout => const [
          'summaryFirst',
          'indicator.0',
          'indicator.1',
          'tag',
          'tagDaily',
        ].any(prefs.containsKey),
        _Setup.language => prefs.containsKey('language'),
        _Setup.widgets => prefs.containsKey(_widgetVisibilityKey(book)),
        _Setup.api => prefs['respondOnline'] == true,
        _Setup.voice =>
          prefs.containsKey('speechCleanup') ||
              prefs.containsKey('speechProvider'),
        _Setup.receipt => prefs.containsKey(_CleanupTool.receipt.key),
        _Setup.computer => ComputerSettings(book.options).configured,
        _Setup.categories => _customCategories,
        _Setup.merchants => book.shops.isNotEmpty,
        _Setup.templates => book.templates.isNotEmpty,
        _Setup.plus => prefs.containsKey('holdVoice'),
        _Setup.search => prefs.containsKey('favorite'),
        _Setup.payments => const [
          'payment.ali',
          'payment.wx',
          'payment.auto',
        ].any(book.options.containsKey),
        _Setup.plans => book.plans.isNotEmpty,
        _Setup.posting => book.options.containsKey('postDue'),
        _Setup.reminders => const [
          'bill.enabled',
          'bill.minute',
          'bill.lead',
        ].any(prefs.containsKey),
        _Setup.insights =>
          prefs.containsKey('insights') || prefs.containsKey('insights.muted'),
        _Setup.lock => appLockedOnExit,
        _Setup.backup => prefs.containsKey('backup'),
        _Setup.pool ||
        _Setup.hidden ||
        _Setup.film ||
        _Setup.haptics ||
        _Setup.reduced => prefs.containsKey(task.control!.name),
        _Setup.brands =>
          prefs['brandAsked'] == true ||
              prefs.containsKey('autoBrand') ||
              brandStore?.enabled == true,
        _Setup.network => prefs.containsKey(Online.updates.key),
        _Setup.rates =>
          book.base != 'CNY' ||
              book.rates.isNotEmpty ||
              prefs.containsKey(Online.fiat.key) ||
              prefs.containsKey(Online.coins.key),
      };

  Iterable<_Setup> get _available => _Setup.values.where(
    (s) =>
        (!book.demo || !s.personal) &&
        (s != _Setup.brands || brandStore != null),
  );
  // The home badge only needs pending entries. Check the cheap flags
  // first so a dismissed category review never walks the category list.
  Iterable<_Setup> get _pending =>
      _available.where((s) => prefs[s.skip] != true && !_configured(s));

  // Reviewing and ignoring share the same reminder flag. Neither grants
  // permissions nor changes the underlying choices. Batch a whole group.
  void _setSetupSkipped(Iterable<_Setup> tasks, bool skipped) {
    if (!mounted) return;
    final changed = tasks
        .where((task) => (prefs[task.skip] == true) != skipped)
        .toList();
    if (changed.isEmpty) return;
    change(() {
      for (final task in changed) {
        prefs[task.skip] = skipped;
      }
    });
    unawaited(persist(settingsOnly: true));
  }

  // Muting removes the reminder everywhere without hiding the actual choices
  // from a user who opens Setup directly via Search.
  Iterable<_Setup> get _setupReminders =>
      _pauseLabel == null ? _pending : const [];

  String _value(BuildContext ctx, _Setup s) => switch (s) {
    _Setup.budget =>
      book.budget > 0 && book.weekBudget > 0
          ? '周、月'
          : book.weekBudget > 0
          ? '每周'
          : book.budget > 0
          ? '每月'
          : '未设置',
    _Setup.week => ctx.shortWeekday(book.weekStart),
    _Setup.month => ctx.dayNumber(book.statementDay),
    _Setup.plans => ctx.itemCount(book.plans.length),
    _Setup.brands =>
      brandStore?.enabled != true
          ? '关闭'
          : brandStore!.wifiOnly
          ? '仅 Wi-Fi'
          : '已开启',
    _Setup.network =>
      Online.values.any(online.enabled) || brandStore?.enabled == true
          ? '已开启'
          : '关闭',
    _Setup.rates => book.base,
    _Setup.theme => _themeTitles[widget.mode.index],
    _Setup.style => dockStyle.label,
    _Setup.layout => prefs['summaryFirst'] == true ? '汇总' : '小票',
    _Setup.language => prefs['language'] == 'en' ? 'English' : '简体中文',
    _Setup.api => _configured(s) ? online.title : '',
    _Setup.voice => speechModeLabel,
    _Setup.receipt => receiptModeLabel,
    _Setup.plus => holdVoice ? '语音记账' : '随手记',
    _Setup.search =>
      (prefs['favorite'] as String? ?? '').isEmpty
          ? '未设置'
          : _pressLabel(prefs['favorite'] as String),
    _Setup.lock => gateLabel(lockDelay),
    _Setup.backup => prefs['backup'] == true ? '已开启' : '关闭',
    _Setup.posting => _billingEnabled ? '已开启' : '关闭',
    _Setup.reminders => reminderLabel,
    _ => '',
  };

  String? get _pauseLabel {
    final value = prefs[_until];
    if (value == -1) return '不再提醒';
    if (value is int && value > DateTime.now().millisecondsSinceEpoch) {
      return '已暂缓';
    }
    return null;
  }

  Future<void> _openSetup(_Setup task) async {
    switch (task) {
      case _Setup.budget:
        await _classicBudget(weekly: weeklyFocus, focus: true);
      case _Setup.week:
      case _Setup.month:
        await setStart(week: task == _Setup.week);
      case _Setup.accounts:
        await accountsPage();
      case _Setup.caps:
        await classicCategoryBudgets();
      case _Setup.theme:
        await appearancePage();
      case _Setup.style:
        await controlStyleSheet();
      case _Setup.layout:
        await layoutPage();
      case _Setup.language:
        await chooseLanguage();
      case _Setup.widgets:
        await widgetPage();
      case _Setup.api:
        await assistantSettings();
      case _Setup.voice:
        await openSpeechSettings();
      case _Setup.receipt:
        await receiptSettings();
      case _Setup.computer:
        await phoneAgent();
      case _Setup.categories:
        await manageCategories();
      case _Setup.merchants:
        await merchantShortcuts();
      case _Setup.templates:
        await templatesPage();
      case _Setup.plus:
        await choosePlusAction();
      case _Setup.search:
        await chooseFavorite();
      case _Setup.payments:
        await paymentPage();
      case _Setup.plans:
      case _Setup.posting:
        await plansPage();
      case _Setup.reminders:
        await reminderPage();
      case _Setup.insights:
        await manageInsights();
      case _Setup.lock:
        await gateSettings();
      case _Setup.backup:
        await localBackups();
      case _Setup.pool ||
          _Setup.hidden ||
          _Setup.film ||
          _Setup.haptics ||
          _Setup.reduced:
        // Rendered inline using the appearance page's actual switches.
        return;
      case _Setup.brands:
        if (brandStore?.enabled == true) {
          await manageBrands();
        } else {
          await offerBrands(startWifiOnly: true);
        }
      case _Setup.network:
        await networkSetup();
      case _Setup.rates:
        await ratesPage();
    }
  }

  void _pauseSetup(int days) {
    setPreference(
      _until,
      days <= 0
          ? days
          : DateTime.now().add(Duration(days: days)).millisecondsSinceEpoch,
    );
  }
}
