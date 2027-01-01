part of 'main.dart';

extension _PhoneAgent on _OverviewState {
  Future<void> phoneAgent() =>
      surface<void>((_) => _LinkPage(this), routeName: 'computer');
}

class _LinkPage extends StatefulWidget {
  const _LinkPage(this.owner);
  final _OverviewState owner;
  @override
  State<_LinkPage> createState() => _LinkState();
}

class _LinkState extends State<_LinkPage> with WidgetsBindingObserver {
  static const bridge = MethodChannel('dev.sierror.ledger/link');
  late final book = widget.owner.book;
  String address = '', code = '', ip = '', message = '', lastQuery = '';
  late final settings = ComputerSettings(book.options);
  String fingerprint = '';
  bool remember = false;
  String get savedName => settings.devices[fingerprint] ?? '';
  String get deviceName => savedName.isEmpty
      ? '电脑 · ${fingerprint.substring(0, 6).toUpperCase()}'
      : savedName;
  bool starting = false;
  LedgerReview? access;
  Completer<String>? decision;
  int epoch = 0;
  bool get safe =>
      mounted &&
      widget.owner.mounted &&
      !widget.owner.hidden &&
      identical(book, widget.owner.book) &&
      ModalRoute.of(context)?.isCurrent == true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.owner.privacyEpoch.addListener(stop);
    bridge.setMethodCallHandler(handle);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.owner.privacyEpoch.removeListener(stop);
    bridge.setMethodCallHandler(null);
    reset();
    unawaited(close());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      stop();
    }
  }

  void reset() {
    epoch++;
    if (decision?.isCompleted == false) decision!.complete('no');
    decision = null;
    access = null;
    starting = false;
    fingerprint = '';
    remember = false;
    address = ip = code = lastQuery = '';
  }

  Future<void> close() async {
    try {
      await bridge.invokeMethod<void>('stop');
    } on Exception {
      /* No native session. */
    }
  }

  void stop() {
    if (!mounted) return;
    setState(() {
      reset();
      message = '已断开';
    });
    unawaited(close());
  }

  Future<void> copyInvite() async {
    if (!safe || address.isEmpty) return;
    final current = epoch;
    final text = agentPrompt(address);
    try {
      await bridge.invokeMethod<void>('copy', text);
    } on MissingPluginException {
      await Clipboard.setData(ClipboardData(text: text));
    } on PlatformException {
      if (mounted && epoch == current) setState(() => message = '复制失败，请重试');
      return;
    }
    if (mounted && current == epoch && address.isNotEmpty) {
      setState(() => message = '已复制，粘贴到电脑上的 Agent 即可');
    }
  }

  Future<void> configureTime() async {
    final n = await widget.owner.choice<int>('单次连接时长', [
      for (final n in ComputerSettings.durations) (n, '$n 分钟'),
    ], current: settings.minutes);
    if (!safe || n == null || address.isNotEmpty) return;
    setState(() => settings.minutes = n);
    if (!await widget.owner.persist() && mounted) {
      setState(() => message = '设置尚未保存');
    }
  }

  Future<void> manageDevice(String id, String label) async {
    final option = await widget.owner.actions<int>(label, [
      (1, '重命名', Icons.edit_outlined),
      (2, '忘记这台电脑', Icons.link_off_rounded),
    ], destructive: 2);
    if (!safe || option == null) return;
    String? name;
    if (option == 1) {
      name = await widget.owner.input(
        '电脑名称',
        initial: label,
        max: 24,
        check: (v) => v.trim().isEmpty ? '请填写名称' : null,
      );
      if (!safe || name == null) return;
    }
    setState(() => settings.setDevice(id, name));
    if (!await widget.owner.persist() && mounted) {
      setState(() => message = '设置尚未保存');
    }
  }

  Future<void> start({bool copy = false}) async {
    if (!safe || starting || address.isNotEmpty) return;
    final token = ++epoch;
    setState(() {
      starting = true;
      message = '';
    });
    try {
      final a = await bridge.invokeMethod<String>('start', {
        'minutes': settings.minutes,
      });
      if (!mounted || token != epoch) return;
      if (!safe || a == null) {
        stop();
        return;
      }
      setState(() {
        address = a;
        starting = false;
      });
      if (copy) await copyInvite();
    } on Exception {
      if (mounted && epoch == token) {
        setState(() {
          starting = false;
          message = '请连接可信的 Wi-Fi，关闭 VPN 后重试。';
        });
      }
    }
  }

  Future<String?> handle(MethodCall call) async {
    if (!mounted) return null;
    if (call.method == 'ended') {
      if (address.isNotEmpty) {
        setState(() {
          reset();
          message = '连接已结束';
        });
      }
      return null;
    }
    if (!safe || address.isEmpty) return null;
    if (call.method == 'pair' && decision == null && access == null) {
      final pending = Completer<String>();
      setState(() {
        decision = pending;
        ip = call.arguments['ip'] as String;
        code = call.arguments['code'] as String;
        fingerprint = ComputerSettings.validFingerprint(
          call.arguments['fingerprint'],
        );
        remember = savedName.isNotEmpty;
      });
      return pending.future;
    }
    final session = access;
    if (call.method != 'request' || session == null) return null;
    try {
      final obj = jsonDecode(call.arguments as String);
      final name = obj['method'] as String;
      final result = session.request(name, obj['args'] as Map<String, dynamic>);
      if (name == 'status') {
        result['rememberDevice'] = fingerprint.isNotEmpty && remember;
      }
      if (name != 'status') {
        setState(() {
          lastQuery = switch (name) {
            'entries' => '查看明细',
            'summary' => '查看收支汇总',
            'categories' => '查看分类',
            _ => '提交整理建议',
          };
        });
      }
      return jsonEncode({'result': result});
    } catch (_) {
      return jsonEncode({'error': '请求无效或未授权，请检查日期、权限及待确认的建议。'});
    }
  }

  void allow(bool details) {
    if (!safe || decision == null) return;
    setState(() {
      if (fingerprint.isNotEmpty) {
        settings.setDevice(fingerprint, remember ? deviceName : null);
        unawaited(widget.owner.persist());
      }
      access = LedgerReview(book, details: details);
      decision!.complete('ok');
      decision = null;
      code = '';
    });
  }

  Future<void> apply(LedgerReview session) async {
    if (!safe ||
        session != access ||
        session.pending.isEmpty ||
        widget.owner.diskIssue) {
      return;
    }
    Future<bool>? saved;
    try {
      widget.owner.change(
        session.acceptOnPhone,
        onSave: (write) => saved = write,
      );
      setState(() => message = '正在保存');
      final ok = await saved == true;
      if (mounted && session == access) {
        setState(() {
          session.state = ok ? 'saved' : 'save_failed';
          message = ok ? '已保存' : '尚未写入磁盘，请在账本中重试保存';
        });
      }
    } on FormatException {
      session.reject();
      setState(() => message = '账本已变动，请电脑重新读取。');
    }
  }

  Widget panel(List<Widget> children) => Container(
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: context.surface,
      borderRadius: BorderRadius.circular(22),
    ),
    child: Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
  Widget heading(String text) => Text(
    text,
    style: type(17, weight: strong, color: context.text),
  );
  Widget detail(String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Text(text, style: type(14, color: context.secondary, height: 1.45)),
  );
  String label(Entry e) {
    final c = book.category(book.categoryKey(e));
    final parent = c == null ? null : book.category(c.parent);
    return [
      if (parent != null) parent.name,
      book.labelOf(e),
      if (!e.income) e.excludeBudget ? '不计预算' : '计入预算',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final session = access;
    final active = address.isNotEmpty;
    final hidden = widget.owner.hidden;
    return Scaffold(
      backgroundColor: context.sheet,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
              child: Row(
                children: [
                  ActionIcon(
                    Icons.arrow_back_rounded,
                    '返回',
                    () => Navigator.pop(context),
                    fill: context.surface,
                    raised: true,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      '电脑助手',
                      style: type(22, weight: strong, color: context.text),
                    ),
                  ),
                  if (active)
                    TextButton(onPressed: stop, child: const Text('断开')),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 17),
                children: [
                  if (hidden)
                    panel([heading('金额已隐藏'), detail('显示金额后才能连接。')])
                  else if (session != null) ...[
                    panel([
                      heading(session.details ? '明细与整理建议' : '只读汇总'),
                      detail('已连接 · $ip'),
                      if (lastQuery.isNotEmpty) Text('最近操作 · $lastQuery'),
                      if (message.isNotEmpty) detail(message),
                    ]),
                    if (session.pending.isNotEmpty)
                      panel([
                        heading('核对 ${session.pending.length} 笔修改'),
                        for (final row in session.pending) ...[
                          const Divider(height: 24),
                          Text(
                            '${stamp(dateAt(row.before.day))}  ${row.before.title}  ${row.before.amount(false)}',
                            style: type(15, weight: strong),
                          ),
                          detail(label(row.before)),
                          Text(
                            '→  ${label(row.after)}',
                            style: type(
                              15,
                              color: context.link,
                              weight: strong,
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        if (widget.owner.diskIssue) detail('请先解决账本保存问题。'),
                        FilledButton(
                          key: const Key('review-approve'),
                          onPressed: widget.owner.diskIssue
                              ? null
                              : () => apply(session),
                          child: const Text('确认修改'),
                        ),
                        TextButton(
                          onPressed: () => setState(() {
                            session.reject();
                            message = '已拒绝';
                          }),
                          child: const Text('拒绝'),
                        ),
                      ]),
                    detail('离开本页会断开，未确认的修改将丢弃。'),
                  ] else if (decision != null)
                    panel([
                      heading(savedName.isEmpty ? '核对电脑上的数字' : savedName),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Text(
                          code,
                          textAlign: TextAlign.center,
                          style: type(34, color: context.link, weight: strong),
                        ),
                      ),
                      detail('来自 $ip，请核对配对码。'),
                      if (fingerprint.isNotEmpty)
                        _ServiceRow(
                          '记住这台电脑',
                          () => setState(() => remember = !remember),
                          on: remember,
                          detail: '下次仍需确认访问权限',
                          key: const Key('remember-pc'),
                        ),
                      FilledButton(
                        key: const Key('allow-summary'),
                        onPressed: () => allow(false),
                        child: const Text('只读汇总'),
                      ),
                      OutlinedButton(
                        key: const Key('allow-details'),
                        onPressed: () => allow(true),
                        child: const Text('允许明细和整理建议'),
                      ),
                      detail('明细含日期、名称、分类和金额。修改需手机确认。'),
                      TextButton(onPressed: stop, child: const Text('拒绝')),
                    ])
                  else ...[
                    panel([
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Icon(
                          Icons.devices_rounded,
                          size: 38,
                          color: context.link,
                        ),
                      ),
                      const SizedBox(height: 14),
                      heading(active ? '等待电脑连接' : '与电脑配对'),
                      detail(
                        active
                            ? '核对两端数字，在手机上授权。'
                            : '连接同一 Wi-Fi，将指令发给可信的 Agent。',
                      ),
                      detail('授权后可查账，修改需手机确认。'),
                      FilledButton.icon(
                        key: const Key('copy-link-prompt'),
                        onPressed: starting
                            ? null
                            : active
                            ? copyInvite
                            : () => start(copy: true),
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        label: Text(
                          starting
                              ? '正在开启…'
                              : active
                              ? '重新复制指令'
                              : '复制连接指令',
                        ),
                      ),
                      if (message.isNotEmpty) detail(message),
                      if (active) ...[
                        detail('配对码 3 分钟有效，离开即断开。'),
                        ExpansionTile(
                          title: const Text('MCP 连接地址'),
                          children: [SelectableText(address.split('|').first)],
                        ),
                      ] else ...[
                        const SizedBox(height: 6),
                        TextButton(
                          key: const Key('link-start'),
                          onPressed: starting ? null : () => start(),
                          child: const Text('仅开启 MCP 连接'),
                        ),
                      ],
                    ]),
                    if (!active)
                      panel([
                        _ServiceRow(
                          '单次连接时长',
                          configureTime,
                          icon: Icons.schedule_rounded,
                          value: '${settings.minutes} 分钟',
                          key: const Key('link-duration'),
                        ),
                        for (final e in settings.devices.entries)
                          _ServiceRow(
                            e.value,
                            () => manageDevice(e.key, e.value),
                            icon: Icons.laptop_mac_outlined,
                            value: '已记住',
                          ),
                      ]),
                    if (active)
                      panel([heading('试试这样问'), detail('上月哪类花费最多？哪些餐饮可能分错了类？')]),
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
