part of 'main.dart';

extension _NotificationCenter on _OverviewState {
  Future<void> _postMessage(
    String kind, {
    Entry? entry,
    String platform = '',
    String fingerprint = '',
  }) async {
    if (!mounted || book.demo) return;
    try {
      await device.invokeMethod<void>('postedNotice', {
        'kind': kind,
        'fingerprint': fingerprint,
        if (entry != null) ...{
          'id': entry.id,
          if (!hidden) ...{
            'merchant': entry.title,
            'amount': entry.amount(false),
            'platform': platform,
            'category': entry.subtype,
          },
        },
      });
    } on PlatformException {
      // A failed notification must never retry the financial operation.
    } on MissingPluginException {
      return;
    }
  }

  void _autoBills(int start, [DateTime? clock]) {
    final ledger = book;
    final posted = <Entry>[];
    ledger.postDue(start: start, clock: clock, onPost: posted.add);
    if (posted.isEmpty) return;
    unawaited(
      Future<void>.microtask(() async {
        if (!mounted || !identical(ledger, book)) return;
        final ok = await persist();
        if (!mounted || !identical(ledger, book)) return;
        if (!ok) return _postMessage('failure');
        for (final e in posted) {
          if (book.all.contains(e)) {
            await _postMessage('success', entry: e, platform: '周期账单');
          }
        }
      }),
    );
    if (clock != null && mounted) ledgerRevision.value = book.revision;
  }

  Future<void> _openPosted(String route) async {
    final id = route.substring(route.indexOf(':') + 1);
    final e = book.all.where((v) => v.id == id && !v.planned).firstOrNull;
    if (e == null || id.isEmpty || hidden || book.demo) {
      navigate(1);
      return;
    }
    if (route.startsWith('edit:')) {
      await edit(original: e);
    } else if (route.startsWith('undo:')) {
      final ledger = book;
      final ok = await confirmAction(
        '撤销这笔记账？',
        '${e.title}  ${e.amount(false)}\n同时撤回对应账户变动。',
        action: '撤销记账',
        danger: true,
      );
      if (ok == true &&
          mounted &&
          identical(book, ledger) &&
          !hidden &&
          book.all.contains(e)) {
        late Entries removed;
        change(() => removed = book.withdraw(e));
        notice('已撤销记账', undo: () => change(() => book.reinstate(removed)));
      }
    } else {
      await detail(e);
    }
  }
}

class _NoticeTools extends StatefulWidget {
  const _NoticeTools(this.owner, this.page);
  final _OverviewState owner;
  final String page;
  @override
  State<_NoticeTools> createState() => _NoticeToolsState();
}

class _NoticeToolsState extends State<_NoticeTools>
    with WidgetsBindingObserver {
  _OverviewState get host => widget.owner;
  Json data = {}, schedule = {};
  bool busy = false;
  String info = '';
  int generation = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) load();
  }

  Future<void> load([String? key, Object? value]) async {
    final token = ++generation;
    final options = await host._reminderCall(
      'options',
      key == null ? null : {'key': key, 'value': value},
    );
    if (!mounted || token != generation) return;
    final state = await host._synchronizeBills();
    if (!mounted || token != generation) return;
    setState(() {
      data = options ?? {};
      schedule = state ?? {};
      info = options == null || state == null ? '暂时无法读取通知状态' : '';
    });
  }

  Future<void> open(String page) async {
    await host.preferenceScreen(
      page,
      (_, reload) => [_NoticeTools(host, page)],
    );
    if (mounted) await load();
  }

  Widget row(
    String title,
    IconData icon,
    VoidCallback tap, {
    String? value,
    String? sub,
    bool? flag,
  }) => _BillSetting(
    title: title,
    icon: icon,
    tap: tap,
    value: value,
    subtitle: sub,
    flag: flag,
  );
  Widget toggle(String title, String key, {bool initial = true, String? sub}) {
    final enabled = data[key] as bool? ?? initial;
    return row(
      title,
      Icons.tune_rounded,
      () => load(key, !enabled),
      flag: enabled,
      sub: sub,
    );
  }

  Widget number(
    String title,
    String key,
    int fallback,
    List<int> values,
    String unit,
  ) {
    final current = data[key] as int? ?? fallback;
    String label(int n) =>
        key == 'ahead' && n == 0
            ? '关闭'
            : key == 'ahead' && n % 60 == 0
            ? '${n ~/ 60} 小时'
            : '$n$unit';
    return row(title, Icons.schedule_rounded, () async {
      final n = await host.choice<int>(title, [
        for (final v in values) (v, label(v)),
        if (key == 'ahead') (-1, '自定义分钟数'),
      ], current: current);
      if (!mounted || n == null) return;
      if (n == -1) {
        int? minutes;
        final picked = await showDialog<int>(
          context: context,
          builder:
              (ctx) => StatefulBuilder(
                builder:
                    (ctx, update) => AlertDialog(
                      title: const Text('提前多少分钟'),
                      content: TextField(
                        autofocus: true,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          hintText: '1 至 180 分钟',
                        ),
                        onChanged:
                            (v) => update(() => minutes = int.tryParse(v)),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('取消'),
                        ),
                        TextButton(
                          onPressed:
                              (minutes ?? 0) > 0 && (minutes ?? 0) <= 180
                                  ? () => Navigator.pop(ctx, minutes)
                                  : null,
                          child: const Text('确定'),
                        ),
                      ],
                    ),
              ),
        );
        if (mounted && picked != null) await load(key, picked);
      } else {
        await load(key, n);
      }
    }, value: label(current));
  }

  Future<void> test() async {
    if (busy) return;
    setState(() => busy = true);
    if (schedule['granted'] != true) await host._reminderCall('request');
    if (!mounted) return;
    final result = await host._reminderCall('test');
    if (!mounted) return;
    setState(() {
      info =
          result?['sent'] == true
              ? '约 3 秒后发送，持续 120 秒。可返回桌面查看。'
              : '未安排测试，请检查系统通知权限';
      busy = false;
    });
    await Future<void>.delayed(const Duration(seconds: 6));
    if (mounted) await load();
  }

  @override
  Widget build(BuildContext context) {
    final island = widget.page == '安卓通知岛';
    final count = schedule['queued'] ?? 0;
    final auto = data['autoStart'] == true;
    final granted = schedule['granted'] == true;
    final supported = data['supported'] == true;
    final paymentStatus = host.payments.rows.isNotEmpty
        ? '${context.uiLabel('待确认')} ${host.payments.rows.length}'
        : host.book.options['payment.auto'] == true
        ? '自动'
        : host.book.options['payment.wx'] == true ||
              host.book.options['payment.ali'] == true
        ? '待确认'
        : '关闭';
    String status(String key, String yes, String no) =>
        data[key] == null
            ? '未知'
            : data[key] == true
            ? yes
            : no;
    final hours = List<int>.generate(24, (i) => i);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.page == '自动记账通知') ...[
          _Section([
            toggle('自动记账成功', 'success'),
            toggle('保存失败', 'failure'),
            toggle('需要人工确认', 'review'),
            toggle('疑似重复账单', 'duplicate', initial: false),
            toggle('合并连续记账', 'merge', sub: '5 秒内更新同一条通知，合并时点击进入流水。'),
          ]),
          _Section([
            toggle('显示金额', 'amount', initial: false),
            toggle('显示商户', 'merchant', initial: false),
            toggle('显示支付平台', 'platform'),
            toggle('显示分类', 'category', initial: false),
          ]),
        ] else if (island) ...[
          _Section([
            row(
              '系统实时通知',
              Icons.phone_android,
              () => load(),
              value: status('supported', '支持', '需 Android 16'),
            ),
            row(
              '允许提升通知',
              Icons.notifications_active_outlined,
              () => host._reminderCall('promotion'),
              value: status('promote', '已允许', '去设置'),
            ),
            row(
              '当前已提升',
              Icons.insights,
              () => load(),
              value: "${data['promoted'] ?? '—'} 条",
              sub: '系统提升不代表一定显示在前摄区域。',
            ),
          ]),
          _Section([
            toggle(
              '启用安卓通知岛',
              'island',
              sub: supported ? '由系统决定最终展示形式' : '当前使用普通通知',
            ),
            toggle('自动记账成功', 'autoIsland'),
            toggle('周期账单与待确认', 'billIsland'),
            toggle('信用卡还款', 'creditIsland', sub: '适用于转入信用账户的周期转账'),
            toggle('显示倒计时', 'timer'),
            number('记账展示时长', 'duration', 8, [5, 8, 10, 15, 30, 60], ' 秒'),
            toggle('锁屏隐藏敏感信息', 'private', sub: '启用应用锁时始终隐藏交易内容。'),
          ]),
          _Button('测试超级岛效果', busy ? null : test, primary: true, fill: true),
        ] else if (widget.page == '免打扰时间') ...[
          _Section([
            toggle(
              '启用免打扰',
              'quiet',
              initial: false,
              sub: '期间跳过提醒，不补发。起止相同为全天静默，测试除外。',
            ),
            number('开始', 'start', 22, hours, ':00'),
            number('结束', 'end', 7, hours, ':00'),
          ]),
        ] else if (widget.page == '后台与权限') ...[
          _Section([
            row('通知权限', Icons.notifications_none, () async {
              await host._reminderCall(
                schedule['requestable'] == true ? 'request' : 'permissions',
              );
              if (mounted) await load();
            }, value: granted ? '已授权' : '去开启'),
            row(
              '精确闹钟',
              Icons.alarm,
              () => host._reminderCall('exact'),
              value: status('exactOk', '已授权', '去设置'),
            ),
            toggle(
              '优先准点提醒',
              'precise',
              initial: false,
              sub: '无精确闹钟权限时使用普通排程，可能延迟。',
            ),
            row(
              '通知振动',
              Icons.vibration,
              () => host._reminderCall('vibration'),
              value: status('vibration', '已开启', '已关闭'),
            ),
            row(
              '后台运行与自启动',
              Icons.settings,
              () => host._reminderCall('background'),
              value: status('backgroundLimit', '受限', '应用详情'),
              sub: "系统待机分组 ${data['bucket'] ?? '未知'}",
            ),
            row(
              '已手动确认自启动',
              Icons.check_circle_outline,
              () => load('autoStart', !auto),
              flag: auto,
              sub: '由你在手机设置中确认，应用无法直接读取。',
            ),
            row(
              '忽略电池优化',
              Icons.battery_charging_full,
              () => host._reminderCall('battery'),
              value: status('battery', '已忽略', '未忽略'),
            ),
          ]),
          _Section([
            row(
              '提醒自检',
              Icons.monitor_heart_outlined,
              () => load(),
              value: '排程 $count 条',
              sub:
                  !granted
                      ? '通知未开启'
                      : schedule['error'] == true
                      ? '排程失败，请重新排程'
                      : schedule['missed'] == true
                      ? '存在错过的提醒'
                      : count == 0
                      ? '暂无待触发的闹钟'
                      : schedule['precise'] == true
                      ? '已使用精确闹钟。'
                      : '多个账单可共用同一闹钟，普通排程可能延迟。',
            ),
          ]),
          _Button(
            '重新排程全部提醒',
            () async {
              await load();
              if (mounted && info.isEmpty) {
                setState(
                  () =>
                      info =
                          schedule['error'] == true
                              ? "排程成功 ${schedule['queued'] ?? 0} 条，失败 ${schedule['failed']} 条，请检查权限"
                              : "已重建 ${schedule['queued'] ?? 0} 个系统闹钟",
                );
              }
            },
            fill: true,
            primary: true,
          ),
        ] else ...[
          _Section([
            toggle('待确认账单提醒', 'pending', sub: '按笔提醒，关闭后保留每日汇总。'),
            number('到期前追加提醒', 'ahead', 0, [
              0,
              5,
              10,
              15,
              20,
              30,
              60,
              120,
              180,
              360,
              720,
              1440,
            ], ' 分钟'),
            row(
              '支付通知记账',
              LucideIcons.bell_ring,
              () async {
                await host.paymentPage();
                if (mounted) await load();
              },
              value: paymentStatus,
            ),
            for (final item in [
              ('自动记账通知', Icons.receipt_long_outlined),
              ('安卓通知岛', Icons.bolt_rounded),
              ('免打扰时间', Icons.bedtime_outlined),
              ('后台与权限', Icons.settings_outlined),
            ])
              row(
                item.$1,
                item.$2,
                () => open(item.$1),
                value: item.$1 == '后台与权限' ? '自检 · $count' : '›',
              ),
          ]),
        ],
        if (info.isNotEmpty)
          Padding(padding: const EdgeInsets.all(16), child: Text(info)),
        const SizedBox(height: 12),
      ],
    );
  }
}
