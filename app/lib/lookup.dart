part of 'main.dart';

// Keep old search terms and actions from saved conversations working.
String _commandTitle(String title) => switch (title.toLowerCase()) {
  '语音包' || '离线语音' || '语音识别' || 'voice pack' || 'speech pack' => '语音识别包',
  '待扣账单' || '代扣账单' || '周期与计划' || 'recurring bills' => '周期账单',
  '洞察与建议' || '洞察和建议' || '洞察' || 'insights' || 'suggestions' => '建议',
  _ => title,
};

typedef _Destination = ({
  String title,
  IconData icon,
  VoidCallback open,
  String keys,
});

extension _Find on _OverviewState {
  Future<T?> surface<T>(WidgetBuilder builder, {String? routeName}) {
    Widget page(BuildContext _) =>
        routeName == 'search' || classic && routeName == 'receipt'
        ? watchLedger(builder)
        : watchPrivacy(builder);
    final settings = RouteSettings(name: routeName);
    return Navigator.of(context).push<T>(
      reduce || MediaQuery.disableAnimationsOf(context)
          ? PageRouteBuilder<T>(
              settings: settings,
              transitionDuration: Duration.zero,
              reverseTransitionDuration: Duration.zero,
              pageBuilder: (ctx, _, _) => page(ctx),
            )
          : Theme.of(context).platform == TargetPlatform.android
          ? _ReturnRoute<T>(page, settings)
          : MaterialPageRoute<T>(settings: settings, builder: page),
    );
  }

  Map<String, List<_Destination>> get commands {
    _Destination item(
      String title,
      IconData icon,
      VoidCallback action, [
      String keys = '',
    ]) => (title: title, icon: icon, open: action, keys: keys);
    return {
      '记一笔': [
        item(
          '记支出',
          Icons.add_rounded,
          () => edit(startFlow: Flow.expense),
          '记账 消费',
        ),
        item(
          '记收入',
          Icons.payments_outlined,
          () => edit(startFlow: Flow.income),
          '工资',
        ),
        item(
          '转账',
          Icons.swap_horiz_rounded,
          () => edit(startFlow: Flow.transfer),
          '汇款 转出 到账',
        ),
        item(
          '随手记',
          Icons.bolt_rounded,
          classic ? _classicHandPanel : templatesPage,
          '常用 快捷 模板',
        ),
        item(
          '游戏充值',
          Icons.sports_esports_outlined,
          () => servicePicker(game: true),
          '消费 月卡',
        ),
        item(
          '加账单',
          Icons.event_available_rounded,
          servicePicker,
          '计划 定时 周期 服务 订阅',
        ),
        item('欠款借出', Icons.request_quote_outlined, newDebt, '垫付 借入 贷款 分期 还钱'),
        item(
          '添加账户',
          Icons.add_card_rounded,
          () => editAccount(),
          '银行卡 现金 信用卡 钱包',
        ),
      ],
      '看账': [
        item(
          '周期账单',
          Icons.calendar_month_rounded,
          plansPage,
          '服务 按月 计划 待扣 代扣 订阅',
        ),
        item('欠款', Icons.receipt_long_outlined, debtPage, '借入 还款 分期'),
        item(
          '别人欠我',
          Icons.handshake_outlined,
          () => debtPage(receivable: true),
          '借出 代垫 垫付 应收',
        ),
        item('问助手', Icons.smart_toy_outlined, assistantPage, 'ai 问答 智能 查询'),
        item(
          '全部流水',
          Icons.list_alt_outlined,
          () => browse('全部流水', book.all.actual),
          '账单 交易',
        ),
        item('日历', Icons.date_range_outlined, () => navigate(1), '日期 年月日'),
        item(
          '报告',
          Icons.donut_small_outlined,
          () => navigate(3),
          '分析 统计 分类 商户',
        ),
        item(
          '钱包',
          Icons.account_balance_wallet_outlined,
          () => navigate(4),
          '资产 余额 净资产',
        ),
      ],
      '调整': [
        item(
          '图片识别',
          Icons.image_search_rounded,
          scanReceipt,
          '截图 照片 账单识别 支付凭证 支付通知 付款 OCR',
        ),
        item('每月预算', Icons.track_changes_rounded, budget, '额度 限额'),
        item(
          '分类预算',
          Icons.bar_chart_rounded,
          classic ? classicCategoryBudgets : budgetPage,
          '预算 起算日 超支 分配',
        ),
        item(
          '每周预算',
          Icons.view_week_outlined,
          () => budgetPage(weekly: true),
          '周一 周日 周起点',
        ),
        item('分类', Icons.grid_view_rounded, manageCategories, '子类 类别'),
        item('账户管理', Icons.credit_card_rounded, accountsPage, '其他 币种'),
        item('数据与备份', Icons.inventory_2_outlined, backupPage, '恢复 导出 导入 文件'),
        item(
          '金额隐私',
          hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined,
          () => change(() => hidden = !hidden),
          '隐藏 显示金额',
        ),
        item(
          '汇率与币价',
          Icons.currency_exchange_rounded,
          ratesPage,
          '币种 外币 折合 报价',
        ),
        item('账单提醒', Icons.notifications_none_rounded, reminderPage, '提醒 通知'),
        item('桌面组件', Icons.widgets_outlined, widgetPage, '小组件 今日 月'),
        item('长按直达', Icons.touch_app_rounded, chooseFavorite, '搜索 快捷'),
        item(
          '支付通知记账',
          Icons.notifications_active_outlined,
          paymentPage,
          '微信 支付宝 自动记账 待确认',
        ),
        item(
          '常用商家',
          Icons.storefront_outlined,
          () => merchantShortcuts(),
          '商户 快捷 排序 添加 删除',
        ),
        item(
          '语音识别包',
          Icons.graphic_eq_rounded,
          speechPackSettings,
          '语音包 离线语音 离线识别 语音记账 语音转文字 转写 听写 语音模型 识别模型 语音下载 导入语音包 魔搭 ModelScope X-ASR GitHub 备用下载 ZIP Speech pack Voice pack Speech recognition',
        ),
        item(
          '语音整理',
          Icons.mic_none_rounded,
          openSpeechSettings,
          '语音记账 转写后整理 端侧模型 在线整理 Qwen3',
        ),
        item(
          '图片整理',
          Icons.image_outlined,
          receiptSettings,
          '图片识别设置 截图整理 照片整理 票据整理 快速整理 端侧模型 在线整理 OCR Receipt cleanup',
        ),
        item('待设置项', Icons.checklist_rounded, setupPage, '清单 预算 周期 提醒'),
        item('电脑助手', Icons.computer_rounded, phoneAgent, '局域网 MCP Agent 整理账单'),
        item('联网', Icons.language_rounded, onlinePage, '网络 隐私'),
        if (classic)
          item(
            '应用锁',
            Icons.lock_outline_rounded,
            gateSettings,
            '隐私 指纹 保护 生物识别',
          ),
        if (classic)
          item(
            '语言',
            Icons.translate_rounded,
            chooseLanguage,
            'English 中文 language',
          ),
        item(
          '助手设置',
          Icons.smart_toy_outlined,
          assistantSettings,
          'AI 密钥 服务商 DeepSeek Gemini 模型',
        ),
        item(
          '外观',
          Icons.palette_outlined,
          appearancePage,
          '深色 浅色 隐藏 触感 振动 保护膜 日历水池 控件样式 底栏 简约 液态玻璃 青野 霜露 金穗',
        ),
        item(
          '界面布置',
          Icons.dashboard_customize_outlined,
          layoutPage,
          '概览布局 快捷 手势 小卡 预算吊牌 今日价签',
        ),
        item('建议', LucideIcons.lightbulb, manageInsights, '管理建议 建议类型 显示建议 洞察'),
        item('记账设置', Icons.book_outlined, bookSettings, '分类 计划 预算'),
        item(
          '版本与来源',
          Icons.info_outline_rounded,
          aboutPage,
          '关于 升级 更新 下载新版 国内镜像 蓝奏云 提取码 GitHub Release',
        ),
        item(
          '全部设置',
          classic ? Icons.settings_outlined : Icons.tune_rounded,
          settings,
          '选项 配置',
        ),
      ],
    };
  }

  void runCommand(String title) {
    final name = _commandTitle(title);
    final value = commands.values
        .expand((list) => list)
        .where((a) => a.title == name)
        .firstOrNull;
    if (value != null) {
      value.open();
    } else {
      settings();
    }
  }

  Future<void> searchPage() async {
    final result = await surface<String>(
      (ctx) => _SearchView(this),
      routeName: 'search',
    );
    if (!mounted || result == null) return;
    if (result.startsWith('ask=')) {
      await assistantPage(initial: result.substring(4));
      return;
    }
    runCommand(result);
  }

  Future<void> assistantPage({String initial = ''}) async {
    final next = await surface<String>((ctx) => _Assistant(this, initial));
    if (next != null && mounted) runCommand(next);
  }
}

class _SearchView extends StatefulWidget {
  const _SearchView(this.owner);
  final _OverviewState owner;
  @override
  State<_SearchView> createState() => _SearchViewState();
}

class _SearchViewState extends State<_SearchView> {
  _OverviewState get owner => widget.owner;
  LedgerBook get book => owner.book;
  final field = TextEditingController();
  final scroll = ScrollController();
  late FinderIndex index = FinderIndex(book);
  _SearchMatches? _last;
  _SearchMatches searchResults() {
    final term = query.toLowerCase();
    final last = _last;
    if (last != null &&
        identical(last.index, index) &&
        last.day == today &&
        last.query == term &&
        last.hidden == owner.hidden &&
        last.base == book.base) {
      return last;
    }
    return _last = _SearchMatches(index, term, owner.hidden);
  }

  String query = '';
  Timer? delay;
  @override
  void dispose() {
    field.dispose();
    scroll.dispose();
    delay?.cancel();
    super.dispose();
  }

  void search(String value) {
    delay?.cancel();
    void apply() {
      if (!mounted) return;
      setState(() => query = value.trim());
      if (scroll.hasClients) scroll.jumpTo(0);
    }

    if (book.records.length < 2000 || value.isEmpty) {
      apply();
    } else {
      delay = Timer(const Duration(milliseconds: 140), apply);
    }
  }

  List<String> get pinnedQueries =>
      (book.options['search.pins'] as List? ?? const [])
          .whereType<String>()
          .take(12)
          .toList();
  Widget pinnedBar() => SizedBox(
    height: 56,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: pinnedQueries.length,
      separatorBuilder: (_, _) => const SizedBox(width: 8),
      itemBuilder: (ctx, i) {
        final q = pinnedQueries[i];
        return Center(
          child: InputChip(
            onDeleted: () {
              final updated = pinnedQueries..remove(q);
              owner.mutate(() => book.options['search.pins'] = updated);
              if (mounted) setState(() {});
            },
            avatar: const Icon(Icons.bookmark_border_rounded, size: 17),
            label: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 200),
              child: Text(q, overflow: TextOverflow.ellipsis),
            ),
            onPressed: () {
              field.text = q;
              search(q);
              FocusScope.of(context).unfocus();
            },
          ),
        );
      },
    ),
  );
  Future<void> resultActions(Entries rows) async {
    final term = query, original = book;
    final pins = pinnedQueries;
    final saved = pins.contains(term);
    FocusScope.of(context).unfocus();
    final action = await owner.serviceSheet<String>(
      (ctx) => _Section([
        _ServiceRow(
          saved ? '取消保存' : '保存筛选',
          () => Navigator.pop(ctx, 'pin'),
          icon: saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
        ),
        _ServiceRow(
          '批量编辑',
          () => Navigator.pop(ctx, 'edit'),
          icon: Icons.checklist_rounded,
        ),
      ]),
    );
    if (!mounted || owner.hidden || original != book || term != query) return;
    if (action == 'pin') {
      if (!saved && (term.length > 120 || pins.length >= 12)) {
        owner.notice(term.length > 120 ? '筛选条件太长' : '最多保存 12 个筛选');
        return;
      }
      saved ? pins.remove(term) : pins.insert(0, term);
      owner.mutate(() => book.options['search.pins'] = pins);
      if (mounted) setState(() {});
      owner.tell(saved ? '已取消保存' : '已保存筛选');
    } else if (action == 'edit') {
      await owner.editSelection(rows);
      if (mounted) setState(() {});
    }
  }

  bool get current => mounted && ModalRoute.of(context)?.isCurrent == true;

  void launch(_Destination destination) {
    if (!current) return;
    owner.tick();
    if (owner.classic && destination.title == '全部设置') {
      owner.settings();
      return;
    }
    Navigator.pop(context, destination.title);
  }

  Widget heading(String title, {bool first = false}) => Padding(
    padding: EdgeInsets.fromLTRB(
      6,
      context.classic ? (first ? 18 : 12) : 20,
      6,
      10,
    ),
    child: Text(
      context.uiLabel(title),
      style: type(14, weight: semibold, color: context.secondary, height: 1.38),
    ),
  );
  Map<String, List<_Destination>> _classicEntries(
    Map<String, List<_Destination>> routes,
  ) {
    final menu = {
      for (final cmd in routes.values.expand((rows) => rows)) cmd.title: cmd,
    };
    return {
      '记一笔': routes['记一笔']!,
      '看账': routes['看账']!.take(4).toList(),
      '调整': [
        for (final t in [
          '每月预算',
          '分类预算',
          '分类',
          '账单提醒',
          '外观',
          '界面布置',
          '长按直达',
          '全部设置',
        ])
          if (menu[t] != null) menu[t]!,
      ],
    };
  }

  Color glyphTint(_Destination entry, int i) {
    if (!owner.classic) return _hues[(i + 2) % _hues.length];
    return switch (entry.title) {
      '记收入' => const Color(0xff1c8242),
      '随手记' || '每月预算' => const Color(0xff5556cf),
      '转账' || '外观' || '全部设置' => const Color(0xff596783),
      '游戏充值' => const Color(0xffbe3ee1),
      '加账单' || '周期账单' || '欠款' || '欠款借出' || '账单提醒' => const Color(0xffc14818),
      '别人欠我' || '分类' || '界面布置' => const Color(0xff008f98),
      '问助手' => const Color(0xffe16a47),
      _ => const Color(0xff0568ed),
    };
  }

  Widget actions(List<_Destination> list) => Container(
    padding: const EdgeInsets.fromLTRB(6, 10, 6, 11),
    decoration: BoxDecoration(
      color: context.surface,
      borderRadius: BorderRadius.circular(24),
    ),
    child: LayoutBuilder(
      builder: (ctx, box) {
        final w = box.maxWidth / 4;
        return Wrap(
          runSpacing: context.classic ? 8 : 4,
          children: [
            for (final (index, destination) in list.indexed)
              SizedBox(
                width: w,
                child: Semantics(
                  button: true,
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      key: Key('action-${destination.title}'),
                      onTap: () => launch(destination),
                      borderRadius: BorderRadius.circular(15),
                      child: Padding(
                        padding: ctx.classic
                            ? const EdgeInsets.fromLTRB(3, 7, 3, 5)
                            : const EdgeInsets.fromLTRB(3, 8, 3, 6),
                        child: Column(
                          children: [
                            Container(
                              width: ctx.classic ? 46 : 45,
                              height: ctx.classic ? 46 : 45,
                              decoration: BoxDecoration(
                                color: glyphTint(destination, index).withValues(
                                  alpha: ctx.dark
                                      ? .22
                                      : (ctx.classic ? .09 : .115),
                                ),
                                borderRadius: BorderRadius.circular(15),
                              ),
                              child: Icon(
                                destination.icon,
                                size: 24,
                                color: ctx.dark
                                    ? mix(
                                        glyphTint(destination, index),
                                        Colors.white,
                                        .27,
                                      )
                                    : glyphTint(destination, index),
                              ),
                            ),
                            SizedBox(height: ctx.classic ? 8 : 6),
                            Semantics(
                              excludeSemantics: true,
                              label: ctx.uiLabel(switch (destination.title) {
                                '记支出' => '记一笔支出',
                                '记收入' => '记一笔收入',
                                '转账' => '账户之间转账',
                                '加账单' => '添加周期账单',
                                '欠款借出' => '记一笔欠款或借出',
                                '分类' => '分类管理',
                                '长按直达' => '长按搜索直达',
                                _ => destination.title,
                              }),
                              child: fitText(
                                ctx.uiLabel(destination.title),
                                ctx.classic
                                    ? type(12.5)
                                    : type(13.5, weight: semibold),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
  @override
  Widget build(BuildContext context) {
    void ensureIndex() {
      if (!identical(index.book, book) || index.revision != book.revision) {
        index = FinderIndex(book);
      }
    }

    ensureIndex();
    final hidden = owner.hidden, q = query.toLowerCase();
    final results = query.isEmpty || owner.classic
        ? <Entry>[]
        : index.filter(query, hide: hidden);
    final matches = results.actual;
    final plans = results.pending;
    final routes = owner.commands;
    final groups = owner.classic ? _classicEntries(routes) : routes;
    List<_Destination> commandsFor(String term) => routes.values
        .expand((list) => list)
        .where(
          (d) =>
              term.isEmpty ||
              d.title == _commandTitle(term) ||
              '${d.title} ${d.keys} ${context.uiLabel(d.title)}'
                  .toLowerCase()
                  .contains(term),
        )
        .toList();
    final commands = commandsFor(q);
    final paid = book.postedTotal(matches.where((e) => e.flow == Flow.expense)),
        received = book.postedTotal(matches.where((e) => e.income));
    final summary = [
      '流水 ${matches.length} 笔',
      if (!hidden && paid > 0) '支出 ${book.displayUnits(paid)}',
      if (!hidden && received > 0) '收入 ${book.displayUnits(received)}',
      if (!hidden && matches.any(book.estimatesPosted)) '部分旧账按现价估算',
    ].join('  ·  ');
    Future<void> open(Entry e) async {
      if (!current) return;
      FocusScope.of(context).unfocus();
      await owner.detail(e);
      if (mounted) setState(() {});
    }

    final found = owner.classic ? _SearchHits(this, commands, open) : null;
    return Scaffold(
      backgroundColor: context.sheet,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: context.classic
                  ? const EdgeInsets.fromLTRB(16, 12, 8, 6)
                  : const EdgeInsets.fromLTRB(18, 14, 6, 4),
              child: Row(
                children: [
                  Expanded(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(28),
                        boxShadow: context.classic ? owner.classicShadow : null,
                      ),
                      child: TextField(
                        key: const Key('global-query'),
                        autocorrect: false,
                        enableIMEPersonalizedLearning: false,
                        hintLocales: context.writingLocales,
                        autofocus: context.classic,
                        controller: field,
                        textInputAction: TextInputAction.search,
                        style: type(
                          16,
                          weight: context.classic ? FontWeight.w500 : semibold,
                        ),
                        onChanged: search,
                        onSubmitted: (value) {
                          if (!current) return;
                          delay?.cancel();
                          final term = value.trim();
                          if (query != term) {
                            setState(() => query = term);
                            if (scroll.hasClients) scroll.jumpTo(0);
                          }
                          if (term.isEmpty) return;
                          // The keyboard may submit before either the debounce
                          // timer or a new frame. Never act on stale hits.
                          ensureIndex();
                          if (owner.classic) {
                            _SearchHits(
                              this,
                              commandsFor(term.toLowerCase()),
                              open,
                            ).submit();
                            return;
                          }
                          final fresh = index.filter(term, hide: owner.hidden);
                          if (fresh.actual.length == 1 &&
                              fresh.pending.isEmpty) {
                            open(fresh.actual.single);
                          }
                        },
                        decoration: InputDecoration(
                          hintText: context.english
                              ? 'Search'
                              : MediaQuery.textScalerOf(context).scale(16) >
                                        18 ||
                                    MediaQuery.sizeOf(context).width < 350
                              ? '搜索'
                              : hidden
                              ? '搜流水或功能'
                              : '搜流水、金额或功能',
                          hintStyle: context.classic
                              ? type(
                                  16,
                                  weight: FontWeight.w400,
                                  color: context.secondary,
                                )
                              : type(15, color: context.secondary),
                          prefixIcon: Icon(
                            Icons.search_rounded,
                            color: context.secondary,
                          ),
                          suffixIcon: query.isEmpty
                              ? null
                              : IconButton(
                                  onPressed: () {
                                    field.clear();
                                    search('');
                                  },
                                  icon: const Icon(
                                    Icons.cancel_rounded,
                                    size: 19,
                                  ),
                                ),
                          filled: true,
                          fillColor: context.surface,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: context.classic ? 17.5 : 16,
                          ),
                          border: OutlineInputBorder(
                            borderSide: BorderSide.none,
                            borderRadius: BorderRadius.circular(28),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (context.classic)
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(
                        context.uiLabel('取消'),
                        style: type(15, color: context.link),
                      ),
                    )
                  else
                    ActionIcon(
                      Icons.close_rounded,
                      '关闭',
                      () => Navigator.pop(context),
                      size: 21,
                    ),
                ],
              ),
            ),
            Expanded(
              child: CustomScrollView(
                controller: scroll,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  if (query.isEmpty)
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 17),
                      sliver: SliverList.list(
                        children: [
                          if (!hidden &&
                              owner.classic &&
                              pinnedQueries.isNotEmpty)
                            pinnedBar(),
                          for (final g in groups.entries) ...[
                            heading(g.key, first: g.key == groups.keys.first),
                            actions(g.value),
                          ],
                          if (found != null) ...found.recent(),
                          const SizedBox(height: 20),
                        ],
                      ),
                    )
                  else if (found != null)
                    ...found.slivers()
                  else ...[
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 17),
                      sliver: SliverList.list(
                        children: [
                          if (commands.isNotEmpty) ...[
                            heading('功能'),
                            actions(commands),
                          ],
                          if (matches.isNotEmpty) heading(summary),
                        ],
                      ),
                    ),
                    SliverList.builder(
                      itemCount: matches.length,
                      itemBuilder: (ctx, i) =>
                          owner.row(matches[i], () => open(matches[i])),
                    ),
                    if (plans.isNotEmpty) ...[
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 17),
                        sliver: SliverToBoxAdapter(
                          child: heading('计划  ·  ${plans.length} 项'),
                        ),
                      ),
                      SliverList.builder(
                        itemCount: plans.length,
                        itemBuilder: (ctx, i) =>
                            owner.row(plans[i], () => open(plans[i])),
                      ),
                    ],
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(19, 15, 19, 20),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          children: [
                            if (commands.isEmpty && results.isEmpty)
                              owner.emptyMessage('没有对应记录'),
                            _Button(
                              '问助手',
                              () => Navigator.pop(context, 'ask=$query'),
                              fill: true,
                              icon: Icons.smart_toy_outlined,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
