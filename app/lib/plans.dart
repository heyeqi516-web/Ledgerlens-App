part of 'main.dart';

extension _Plans on _OverviewState {
  Widget recurringSummary() {
    final rows = book.recurringDebits;
    final totals = <String, int>{};
    for (final e in rows) {
      totals[e.unit] = (totals[e.unit] ?? 0) + e.raw;
    }
    return _BillBlock([
      _BillLine('未来 30 天预计扣款', '${rows.length} 笔'),
      for (final item in totals.entries)
        _BillLine(item.key, visibleCash(item.value, item.key)),
      for (final e in rows.take(3))
        _BillLine(
          e.day == 0 ? '今天' : shortDate(dateAt(e.day)),
          hidden ? '••••' : '${e.title}  ${visibleCash(e.raw, e.unit)}',
        ),
    ]);
  }


  String get sourceAccount =>
      account ??
      book.usable
          .where((a) => !a.type.claim && !a.type.debtLike)
          .firstOrNull
          ?.id ??
      '';
  Future<void> servicePicker({bool game = false}) async {
    if (classic) {
      await _serviceGrid(game: game);
      return;
    }
    String q = '';
    final services = <String, List<String>>{
      if (!game) ...{
        '常用': ['工资', '房租', '水电费', '保险', '手机套餐', '信用卡还款'],
        'AI 工具': [
          'ChatGPT',
          'Claude',
          'Gemini',
          'Perplexity',
          'Grok',
          'DeepSeek',
          'Kimi',
          '豆包',
          '通义千问',
          '文心一言',
          '智谱清言',
          'MiniMax',
        ],
        '影音娱乐': [
          'QQ 音乐',
          '网易云音乐',
          'Apple Music',
          'Spotify',
          'YouTube',
          '哔哩哔哩',
          '爱奇艺',
          '腾讯视频',
          '优酷',
          'Netflix',
        ],
        '存储与效率': [
          'iCloud+',
          'OneDrive',
          'Google One',
          '百度网盘',
          '阿里云盘',
          'Notion',
          'Microsoft 365',
          'WPS',
          'Adobe',
          'GitHub',
        ],
        '会员与出行': ['京东 PLUS', '淘宝 88VIP', '美团', '饿了么', '健身', '出行月卡'],
      },
      '游戏': [
        '游戏月卡',
        '原神',
        '崩坏：星穹铁道',
        '绝区零',
        '鸣潮',
        '王者荣耀',
        '和平精英',
        '明日方舟',
        '其他游戏',
      ],
    };
    final result = await panel<String>(
      game ? '游戏消费' : '添加周期账单',
      (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          return Column(
            children: [
              _Input(
                '搜索服务',
                (s) => refresh(() => q = s.trim().toLowerCase()),
                icon: Icons.search_rounded,
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  if (!game) ...[
                    Expanded(
                      child: _Button(
                        '周期收入',
                        () => Navigator.pop(ctx, '收入'),
                        fill: true,
                        icon: Icons.trending_up_rounded,
                      ),
                    ),
                    const SizedBox(width: 9),
                  ],
                  Expanded(
                    child: _Button(
                      '自己填写',
                      () => Navigator.pop(ctx, '自定义'),
                      primary: true,
                      fill: true,
                      icon: Icons.add_rounded,
                    ),
                  ),
                ],
              ),
              for (final section in services.entries)
                if (section.value.any(
                  (name) => name.toLowerCase().contains(q),
                )) ...[
                  const SizedBox(height: 15),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(section.key, style: type(15, weight: strong)),
                  ),
                  const SizedBox(height: 9),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(
                      spacing: 7,
                      runSpacing: 8,
                      children: [
                        for (final name in section.value.where(
                          (v) => v.toLowerCase().contains(q),
                        ))
                          _Button(
                            name,
                            () => Navigator.pop(ctx, name),
                            small: true,
                          ),
                      ],
                    ),
                  ),
                ],
            ],
          );
        },
      ),
    );
    if (result == null || !mounted) return;
    final isGame = game || services['游戏']!.contains(result);
    final income = result == '收入' || result == '工资';
    final transfer = result == '信用卡还款';
    int preset = 0;
    String note = '';
    if (isGame) {
      final picked = await choice('选择档位', [
        (0, '自定义'),
        for (final n in [6, 18, 30, 68, 98, 128, 198, 328, 648]) (n, '¥$n'),
      ]);
      if (picked == null || !mounted) return;
      preset = picked * 100;
      if (picked > 0) note = '游戏消费  ·  $picked 元档';
    }
    final accountId = isGame && book.card(sourceAccount)?.unit != 'CNY'
        ? ''
        : sourceAccount;
    final kind = income
        ? Kind.pay
        : isGame
        ? Kind.music
        : result == '房租' || result == '水电费'
        ? Kind.home
        : Kind.cloud;
    final name = ['收入', '自定义'].contains(result) ? '' : result;
    final flow = income
        ? Flow.income
        : transfer
        ? Flow.transfer
        : Flow.expense;
    final t = Entry(
      game ? day : 0,
      clockTime(),
      name,
      preset,
      kind,
      flow: game ? flow : Flow.planned,
      plannedFlow: flow,
      categoryId: isGame ? 'game' : kind.name,
      repeat: game ? Repeat.once : Repeat.monthly,
      note: note,
      account: accountId,
    );
    await edit(
      makePlan: !game,
      template: t,
      date: game ? day : 0,
      source: accountId,
    );
  }

  Future<void> plansPage() async {
    if (classic) return _billingPage();
    int filter = 0;
    await panel(
      '周期与计划',
      (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final plans =
              book.plans.values.where((p) {
                final done = book.nextDue(p) == null && !p.paused;
                return switch (filter) {
                  0 => !p.paused && !done,
                  1 => p.paused,
                  _ => done,
                };
              }).toList()..sort(
                (a, b) => (book.nextDue(a)?.day ?? a.day).compareTo(
                  book.nextDue(b)?.day ?? b.day,
                ),
              );
          void update() {
            if (ctx.mounted) refresh(() {});
          }

          return Column(
            children: [
              _Button(
                '添加周期账单',
                () async {
                  await servicePicker();
                  update();
                },
                primary: true,
                fill: true,
                icon: Icons.add_rounded,
              ),
              const SizedBox(height: 12),
              recurringSummary(),
              const SizedBox(height: 12),
              _Section([
                _Option(
                  '账单提醒',
                  () async {
                    await reminderPage();
                    update();
                  },
                  value: reminderLabel,
                  icon: Icons.notifications_outlined,
                ),
                _Option(
                  '到期自动记账',
                  () async {
                    if (book.options['postDue'] == true) {
                      mutate(() => book.options['postDue'] = false);
                    } else {
                      final ok = await confirmAction(
                        '启用自动记账？',
                        '只处理单独开启自动记账的计划，从今天开始。未运行时，下次打开会补记。',
                        action: '启用',
                      );
                      if (!ok || !mounted) return;
                      mutate(() {
                        book.options['postDue'] = true;
                        book.options['autoFrom'] = stamp(today);
                      });
                      checkClock();
                    }
                    update();
                  },
                  flag: book.options['postDue'] == true,
                  icon: Icons.update_rounded,
                ),
                if (book.options['postDue'] == true)
                  _Option('开始日期', () async {
                    final result = await chooseDay(
                      parseDate(book.options['autoFrom'] ?? '') ?? 0,
                      '00:00',
                      title: '从哪天开始',
                    );
                    if (result == null || !mounted) return;
                    final current = DateTime.now();
                    final eligible = book
                        .upcoming(result.$1, 0)
                        .where(
                          (e) =>
                              e.auto &&
                              (e.day < 0 || e.time.compareTo(clockTime()) <= 0),
                        )
                        .length;
                    if (eligible > 0 &&
                        !await confirmAction(
                          '补记 $eligible 笔？',
                          '同一计划的同一期只会入账一次。',
                          action: '补记',
                        )) {
                      return;
                    }
                    mutate(() {
                      book.options['autoFrom'] = stamp(dateAt(result.$1));
                      if (!book.demo) {
                        book.postDue(start: result.$1, clock: current);
                      }
                    });
                    update();
                  }, value: book.options['autoFrom'] ?? '今天'),
              ], note: book.demo ? '示例账本使用固定日期，自动入账只在个人账本生效。' : null),
              _Segments(
                ['进行中', '已暂停', '已结束'],
                filter,
                (i) => refresh(() => filter = i),
                reduce: reduce,
              ),
              const SizedBox(height: 14),
              if (plans.isEmpty) emptyMessage('没有对应的计划'),
              for (final p in plans)
                Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: Container(
                    decoration: BoxDecoration(
                      color: ctx.surface,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: _Option(
                      p.title,
                      () async {
                        await plannedDetail(book.nextDue(p) ?? p);
                        update();
                      },
                      leading: _EntryIcon(book, p, medallion: true, size: 35),
                      value: hidden
                          ? p.cycleLabel
                          : '${shortDate(dateAt(book.nextDue(p)?.day ?? p.day))} · ${p.amount(false)}',
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Future<void> plannedDetail(Entry due) async {
    if (classic || due.settleCny) return _billDetails(due);
    final p = book.plans[due.id];
    if (p == null) return;
    final history = book.chargeHistory(p);
    final ended = book.nextDue(p) == null && !p.paused;
    final date = dateAt(due.day);
    final label = p.intent == Flow.income
        ? '标记已收'
        : p.transfer
        ? '确认转账'
        : '标记已扣';
    final action = await panel<String>(
      ended
          ? '已结束'
          : p.paused
          ? '已暂停'
          : '${due.category}详情',
      (ctx) => Column(
        children: [
          Center(
            child: SizedBox(
              width: 157,
              height: 228,
              child: _Face(day: due.day, items: [due], hidden: hidden),
            ),
          ),
          const SizedBox(height: 15),
          fitText(
            '${stamp(date)}  ${week(date)}  ${p.time}',
            type(16, weight: semibold),
          ),
          const SizedBox(height: 15),
          if (!ended && !p.paused) ...[
            _Button(
              label,
              () => Navigator.pop(ctx, 'post'),
              key: const Key('confirm-due'),
              primary: true,
              fill: true,
            ),
            const SizedBox(height: 10),
          ],
          Row(
            children: [
              if (!ended) ...[
                Expanded(
                  child: _Button(
                    p.paused ? '恢复' : '暂停',
                    () => Navigator.pop(ctx, 'pause'),
                    fill: true,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: _Button(
                  '编辑',
                  () => Navigator.pop(ctx, 'edit'),
                  fill: true,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _Button(
                  '删除',
                  () => Navigator.pop(ctx, 'delete'),
                  danger: true,
                  fill: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _Section([
            _Option('周期', null, value: p.cycleLabel),
            _Option('账户', null, value: book.nameOf(p.account)),
            if (p.transfer) _Option('转入', null, value: book.nameOf(p.to)),
            _Option('首期', null, value: stamp(dateAt(p.day))),
            _Option(
              '已确认',
              history.rows.isEmpty ? null : () => browse('确认记录', history.rows),
              value: p.limit == 0
                  ? '${history.count} 次'
                  : '${history.count} / ${p.limit} 期',
            ),
            _Option(
              '到期自动入账',
              null,
              value: p.auto
                  ? book.options['postDue'] == true
                        ? '已开启'
                        : '全局已关闭'
                  : '关闭',
            ),
            if (p.remind)
              _Option(
                '提醒',
                null,
                value: p.reminderLead == 0 ? '当天' : '提前 ${p.reminderLead} 天',
              ),
            if (p.note.isNotEmpty) _Option('备注', null, value: p.note),
          ]),
          if (!ended && !p.paused && p.repeat != Repeat.once)
            _Button('跳过本期', () => Navigator.pop(ctx, 'skip'), small: true),
        ],
      ),
    );
    if (action == null || !mounted) return;
    switch (action) {
      case 'post':
        if (p.settlementId != null) {
          final c = book.card(p.settlementId!);
          if (c != null) await repayment(c, due: due);
          return;
        }
        Entry? actual;
        change(() => actual = book.confirm(due));
        if (actual == null) {
          notice('这一期已处理');
          return;
        }
        tick();
        notice('已计入今天', undo: () => change(() => book.withdraw(actual!)));
      case 'skip':
        mutate(() => book.pausedAuto.add(due.occurrenceKey));
        notice(
          '已跳过本期',
          undo: () => mutate(() => book.pausedAuto.remove(due.occurrenceKey)),
        );
      case 'pause':
        change(() => book.replace(p, p.copy(paused: !p.paused)));
      case 'edit':
        if (p.settlementId != null) {
          final c = book.card(p.settlementId!);
          if (c == null) return;
          if (!await confirmAction(
            '重新安排剩余本金？',
            '原有还款记录会保留。新计划从剩余本金开始。',
            action: '安排',
          )) {
            return;
          }
          change(() => book.remove(p));
          try {
            await terms(c);
          } finally {
            if (mounted && book.paymentPlan(c) == null) {
              change(() => book.add(p));
            }
          }
          return;
        }
        await edit(original: p, makePlan: true, source: p.account);
      case 'delete':
        if (await confirmAction(
          '删除这项计划？',
          '已确认的流水不受影响。',
          action: '删除',
          danger: true,
        )) {
          change(() => book.remove(p));
          notice('计划已删除', undo: () => change(() => book.add(p)));
        }
    }
  }

  Widget flowForecast(Account card) {
    if (classic) return _projectionCard(card);
    final end = dayOffset(DateTime(today.year, today.month + 2, 0));
    final future = book.forecast(card, end);
    final amount = cash(future.minimum, card.unit);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 15),
      child: GestureDetector(
        key: const Key('forecast'),
        behavior: HitTestBehavior.opaque,
        onTap: () => forecastPage(card),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 16, 15, 15),
          decoration: BoxDecoration(
            color: context.surface,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            children: [
              Expanded(
                flex: 6,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    fitText('到下月底', type(12, color: context.secondary)),
                    const SizedBox(height: 5),
                    fitText(
                      hidden ? '最低余额  ••••' : '最低余额  $amount',
                      type(
                        16,
                        weight: strong,
                        color: !hidden && future.minimum < 0
                            ? context.accent
                            : context.text,
                      ),
                    ),
                    if (!hidden && future.firstShortage != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: fitText(
                          '${shortDate(dateAt(future.firstShortage!))} 余额不足',
                          type(13, color: context.accent),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              if (!hidden)
                Expanded(
                  flex: 4,
                  child: SizedBox(
                    height: 48,
                    child: CustomPaint(
                      painter: _ForecastLine(
                        future,
                        context.positive,
                        context.accent,
                      ),
                    ),
                  ),
                ),
              const SizedBox(width: 6),
              Icon(
                Icons.chevron_right_rounded,
                color: context.secondary,
                size: 19,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> forecastPage(Account card) async {
    if (studio) return cashView(card: card);
    if (classic) return _projection(card);
    int period = 1;
    await panel(
      '${card.name} · 余额预测',
      (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final end = [
            30,
            dayOffset(DateTime(today.year, today.month + 2, 0)),
            90,
            365,
          ][period];
          final f = book.forecast(card, end);
          String money(int n) => hidden ? '••••' : cash(n, card.unit);
          return Column(
            children: [
              _Segments(
                ['30 天', '下月底', '90 天', '一年'],
                period,
                (i) => refresh(() => period = i),
              ),
              const SizedBox(height: 13),
              if (!hidden)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 13,
                  ),
                  child: SizedBox(
                    height: 96,
                    width: double.infinity,
                    child: CustomPaint(
                      painter: _ForecastLine(f, ctx.positive, ctx.accent),
                    ),
                  ),
                ),
              _Section([
                _Option('当前余额', null, value: money(f.initial)),
                _Option('期末余额', null, value: money(f.finalBalance)),
                _Option('最低余额', null, value: money(f.minimum)),
                if (!hidden && f.firstShortage != null)
                  _Option('首次不足', null, value: stamp(dateAt(f.firstShortage!))),
                if (!hidden && f.gap > 0)
                  _Option('最大缺口', null, value: money(f.gap)),
              ]),
              if (f.steps.isEmpty) emptyMessage('这段时间没有计划'),
              if (f.steps.isNotEmpty)
                _Section([
                  for (final step in f.steps.take(120))
                    _Option(
                      '${shortDate(dateAt(step.entry.day))}  ${step.entry.title}',
                      () async {
                        await plannedDetail(step.entry);
                        if (ctx.mounted) refresh(() {});
                      },
                      value: money(step.balance),
                    ),
                ], title: '每笔之后的余额'),
              if (f.steps.length > 120)
                _Button(
                  '查看全部计划',
                  () => browse('未来计划', f.steps.map((e) => e.entry).toList()),
                  small: true,
                ),
            ],
          );
        },
      ),
    );
  }
}

class _ForecastLine extends CustomPainter {
  _ForecastLine(this.future, this.positive, this.negative);
  final Forecast future;
  final Color positive, negative;
  @override
  void paint(Canvas c, Size s) {
    final steps = [future.initial, ...future.steps.map((v) => v.balance)];
    final low = steps.reduce(math.min), high = steps.reduce(math.max);
    double y(int n) => high == low
        ? s.height / 2
        : 5 + (high - n) / (high - low) * (s.height - 10);
    final pen = Paint()
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (low < 0 && high > 0) {
      pen.color = negative.withValues(alpha: .3);
      c.drawLine(Offset(0, y(0)), Offset(s.width, y(0)), pen);
    }
    final color = low < 0 ? negative : positive;
    final path = Path()..moveTo(0, y(steps.first));
    for (int i = 1; i < steps.length; i++) {
      path.lineTo(s.width * i / (steps.length - 1), y(steps[i]));
    }
    if (steps.length == 1) path.lineTo(s.width, y(steps.first));
    pen.color = color;
    c.drawPath(path, pen);
    c.drawCircle(Offset(s.width, y(steps.last)), 3, Paint()..color = color);
    path.lineTo(s.width, s.height);
    path.lineTo(0, s.height);
    path.close();
    c.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: .19), color.withValues(alpha: 0)],
        ).createShader(Offset.zero & s),
    );
  }

  @override
  bool shouldRepaint(_ForecastLine old) => true;
}
