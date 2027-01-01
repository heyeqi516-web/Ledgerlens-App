part of 'main.dart';

/// Keep the switches local until the user confirms. In particular, moving a
/// switch must not start a download or revoke an existing manual permission.
class _NetworkDraft {
  _NetworkDraft(_OverviewState host)
    : permissions = {
        for (final id in Online.values) id: host.online.enabled(id),
      },
      download = host.brandStore?.enabled ?? false,
      wifiOnly = host.brandStore?.wifiOnly ?? true,
      refreshRates =
          host.online.enabled(Online.fiat) || host.online.enabled(Online.coins)
          ? host.prefs['ratesAuto'] == true
          : host.prefs['network.autoRates'] != false,
      checkUpdates =
          host.online.enabled(Online.updates) &&
          host.prefs['updatesAuto'] == true;
  final Map<Online, bool> permissions;
  bool download, wifiOnly, refreshRates, checkUpdates;
  bool get prices => permissions[Online.fiat]! || permissions[Online.coins]!;
  bool get offline =>
      !download &&
      !checkUpdates &&
      !permissions.entries.any((e) => e.key != Online.updates && e.value);

  void recommend() {
    download = wifiOnly = refreshRates = checkUpdates = true;
    permissions[Online.fiat] = permissions[Online.icons] = true;
  }

  void apply(_OverviewState host) {
    final prefs = host.prefs;
    final cache = host.brandStore;
    if (cache != null) {
      prefs['brandAsked'] = true;
      if (download != cache.enabled ||
          (download && wifiOnly != cache.wifiOnly)) {
        cache.setEnabled(download, wifiOnly: wifiOnly);
      }
    }
    for (final item in permissions.entries) {
      if (item.key != Online.updates &&
          item.value != host.online.enabled(item.key)) {
        host.online.setAllowed(item.key, item.value);
      }
    }
    prefs['network.autoRates'] = refreshRates;
    prefs['ratesAuto'] = prices && refreshRates;
    final wasAuto =
        host.online.enabled(Online.updates) && prefs['updatesAuto'] == true;
    if (checkUpdates != wasAuto) {
      if (checkUpdates && !repositoryName(prefs['releaseRepo'] ?? '')) {
        prefs['releaseRepo'] = projectRepo;
      }
      host.online.setAllowed(Online.updates, checkUpdates);
      prefs['updatesAuto'] = checkUpdates;
    }
    prefs[_Setup.network.confirmed] = true;
    prefs[_Setup.rates.confirmed] = true;
  }
}

extension _NetworkSetup on _OverviewState {
  List<Widget> networkGroups(
    BuildContext ctx,
    _NetworkDraft draft,
    VoidCallback changed,
    VoidCallback recommended, {
    VoidCallback? settings,
    bool showShortcut = true,
  }) {
    Widget option(
      String id,
      String title,
      IconData icon,
      bool value,
      ValueChanged<bool> update, {
      bool active = true,
      String detail = '',
      bool child = false,
    }) {
      final row = _ServiceRow(
        title,
        active
            ? () {
                tick();
                update(!value);
                changed();
              }
            : null,
        icon: child ? null : icon,
        on: active && value,
        key: Key('net-$id'),
        detail: ctx.uiLabel(detail),
      );
      if (!child) return row;
      return Padding(
        padding: const EdgeInsets.only(left: 36),
        child: AnimatedOpacity(
          opacity: active ? 1 : .94,
          duration: reduce ? Duration.zero : const Duration(milliseconds: 150),
          child: row,
        ),
      );
    }

    Widget service(Online id, IconData icon, {String detail = ''}) => option(
      id.name,
      id.label,
      icon,
      draft.permissions[id]!,
      (value) => draft.permissions[id] = value,
      detail: detail,
    );
    final repo = prefs['releaseRepo'];
    return [
      if (showShortcut)
        Padding(
          padding: const EdgeInsets.only(left: 8),
          child: OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            overflowAlignment: OverflowBarAlignment.end,
            spacing: 8,
            children: [
              Text(
                ctx.uiLabel('推荐'),
                style: type(13, weight: semibold, color: ctx.secondary),
              ),
              TextButton(
                key: const Key('net-recommend'),
                onPressed: recommended,
                child: Text(
                  ctx.uiLabel('使用推荐设置'),
                  style: type(14, color: ctx.link, weight: semibold),
                ),
              ),
            ],
          ),
        ),
      _Section.preferences([
        if (brandStore != null) ...[
          option(
            'brands',
            '品牌图标',
            LucideIcons.image,
            draft.download,
            (value) => draft.download = value,
            detail: '关闭时显示首字或简图',
          ),
          option(
            'wifi',
            '仅用 Wi-Fi 下载',
            LucideIcons.wifi,
            draft.wifiOnly,
            (value) => draft.wifiOnly = value,
            active: draft.download,
            child: true,
          ),
        ],
        service(Online.icons, LucideIcons.search, detail: '搜索时发送关键词或域名'),
        option(
          'updates',
          '自动检查更新',
          LucideIcons.download,
          draft.checkUpdates,
          (value) => draft.checkUpdates = value,
          detail: repo is String && repositoryName(repo) && repo != projectRepo
              ? repo
              : '',
        ),
        service(Online.fiat, LucideIcons.arrow_right_left),
        option(
          'refresh',
          '自动更新报价',
          LucideIcons.refresh_cw,
          draft.refreshRates,
          (value) => draft.refreshRates = value,
          active: draft.prices,
          child: true,
        ),
      ], space: 9),
      _Section.preferences(
        [
          service(Online.coins, LucideIcons.coins),
          service(Online.chat, LucideIcons.sparkles, detail: '先发问题，账本数据另行确认'),
        ],
        title: '可选服务',
        space: 8,
      ),
      // Device resources are managed separately from the consent form.
      if (settings != null)
        _Section.preferences([
          _NetworkSpeechPack(this),
          if (brandStore != null)
            _ServiceRow(
              '图标缓存',
              () async {
                await manageBrands();
                settings();
              },
              icon: LucideIcons.hard_drive,
              value: ctx.itemCount(brandStore!.count),
            ),
        ], space: 6),
    ];
  }

  Future<void> saveNetwork(_NetworkDraft choices) async {
    change(() => choices.apply(this));
    await persist(settingsOnly: true);
    if (mounted) unawaited(refreshOnline());
  }

  Future<void> networkSetup({bool firstLaunch = false}) async {
    if (firstLaunch) {
      final choice = await receiptPanel<_NetworkDraft>(
        (_) => _WelcomeSheet(this),
      );
      if (!mounted) return;
      if (choice == null) {
        setPreference('setup.network.seen', true);
      } else {
        prefs['setup.network.seen'] = true;
        // Apply immediately. Do not hold the first lesson behind disk I/O.
        unawaited(saveNetwork(choice));
      }
      return;
    }
    var choices = _NetworkDraft(this);
    final accepted = await receiptPanel<bool>(
      (ctx) => StatefulBuilder(
        builder: (ctx, redraw) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const _ReceiptGrip(dismissible: true),
              serviceTitle(ctx.uiLabel('联网选项')),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Column(
                    children: networkGroups(
                      ctx,
                      choices,
                      () => redraw(() {}),
                      () {
                        choices = _NetworkDraft(this)..recommend();
                        Navigator.pop(ctx, true);
                      },
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: _Button(
                        '取消',
                        () => Navigator.pop(ctx, false),
                        fill: true,
                        key: const Key('net-later'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: _Button(
                        '保存',
                        () => Navigator.pop(ctx, true),
                        fill: true,
                        primary: true,
                        key: const Key('net-save'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
    if (!mounted) return;
    if (accepted != true) return;
    await saveNetwork(choices);
  }
}

// Recheck only after the pack manager closes, not on every switch change.
class _NetworkSpeechPack extends StatefulWidget {
  const _NetworkSpeechPack(this.owner);
  final _OverviewState owner;

  @override
  State<_NetworkSpeechPack> createState() => _NetworkSpeechPackState();
}

class _NetworkSpeechPackState extends State<_NetworkSpeechPack> {
  late Future<bool> ready = widget.owner._speechPackReady();

  Future<void> manage() async {
    await widget.owner.speechPackSettings();
    if (!mounted) return;
    setState(() {
      ready = widget.owner._speechPackReady();
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: ready,
    builder: (ctx, snapshot) {
      final label = switch (snapshot.data) {
        true => ctx.english ? 'Installed' : '已安装',
        false => ctx.english ? 'Download or import' : '下载或导入',
        null => '',
      };
      const key = Key('net-speech-pack');
      return widget.owner.classic
          ? _ServiceRow(
              '语音识别包',
              manage,
              key: key,
              icon: LucideIcons.mic,
              value: label,
            )
          : _Option(
              ctx.uiLabel('语音识别包'),
              manage,
              key: key,
              icon: Icons.mic_none_rounded,
              value: label,
            );
    },
  );
}

/// No permission or download is requested by presenting this sheet.
/// Only an explicit tap on one of the two access rows can open a system dialog.
class _WelcomeSheet extends StatefulWidget {
  const _WelcomeSheet(this.owner);
  final _OverviewState owner;
  @override
  State<_WelcomeSheet> createState() => _WelcomeSheetState();
}

class _WelcomeSheetState extends State<_WelcomeSheet> {
  late final choices = _NetworkDraft(widget.owner)..recommend();
  bool network = false, touched = false;
  bool speechInstalled = false;
  String? busy;
  final allowed = <String, bool>{};

  Future<void> request(String key) async {
    if (busy != null || allowed[key] == true) return;
    setState(() => busy = key);
    bool? ok;
    try {
      if (key == 'mic') {
        ok = await device.invokeMethod<bool>('microphoneAccess', true) == true;
        speechInstalled = true;
      } else {
        ok = (await widget.owner._reminderCall('request'))?['granted'] == true;
        if (ok == true && widget.owner.mounted) {
          widget.owner.setPreference('bill.enabled', true);
          unawaited(widget.owner._synchronizeBills());
        }
      }
    } on PlatformException catch (e) {
      if (key == 'mic' && e.code == 'speechMissing') {
        if (mounted &&
            widget.owner.mounted &&
            ModalRoute.isCurrentOf(context) == true) {
          await widget.owner.speechPackSettings();
          if (mounted && widget.owner.mounted) {
            speechInstalled = await widget.owner._speechPackReady();
          }
        }
      } else {
        ok = false;
      }
    } on MissingPluginException {
      ok = false;
    } finally {
      if (mounted) {
        final result = ok;
        setState(() {
          // Deferring an optional download isn't a microphone denial.
          if (result == null) {
            allowed.remove(key);
          } else {
            allowed[key] = result;
          }
          busy = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext ctx) {
    final en = ctx.english;
    final motion = widget.owner.reduce
        ? Duration.zero
        : const Duration(milliseconds: 270);
    void choose(_NetworkDraft? result) {
      if (busy == null && ModalRoute.isCurrentOf(ctx) == true) {
        Navigator.pop(ctx, result);
      }
    }

    Widget row(String id, String title, IconData icon, String detail) {
      final granted = allowed[id] == true;
      return _ServiceRow(
        title,
        busy == null && !granted ? () => request(id) : null,
        icon: icon,
        key: Key('allow-$id'),
        detail: detail,
        // Keep duplicate taps blocked without animating under the pack sheet.
        busy: busy == id && ModalRoute.isCurrentOf(ctx) == true,
        chevron: false,
        trailing: granted
            ? Icon(Icons.check_circle_rounded, color: ctx.positive, size: 23)
            : Text(
                allowed[id] == false
                    ? (en ? 'Retry' : '重试')
                    : (en ? 'Allow' : '允许'),
                style: type(15, color: ctx.link, weight: semibold),
              ),
      );
    }

    final title = network
        ? (en ? 'Connected services' : '联网选项')
        : (en ? 'Welcome to Ledger' : '欢迎使用 Ledger');
    final body = network
        ? widget.owner.networkGroups(
            ctx,
            choices,
            () => setState(() => touched = true),
            () {},
            showShortcut: false,
          )
        : [
            _Section.preferences([
              row(
                'mic',
                en ? 'Voice entries' : '语音记账',
                LucideIcons.mic,
                speechInstalled
                    ? (en
                          ? 'Microphone · only while recording'
                          : '麦克风 · 按住说话时使用')
                    : (en
                          ? 'Microphone · needs a speech pack'
                          : '麦克风 · 需另装语音识别包'),
              ),
              row(
                'notifications',
                en ? 'Bill reminders' : '账单提醒',
                LucideIcons.bell,
                en ? 'Notifications for upcoming bills' : '通知 · 提醒即将到期的账单',
              ),
              _ServiceRow(
                en ? 'Import and export' : '导入与导出',
                null,
                icon: LucideIcons.folder_open,
                chevron: false,
                detail: en ? 'Choose a file when needed' : '只访问你选择的文件',
              ),
            ], space: 8),
          ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const _ReceiptGrip(dismissible: true),
        Flexible(
          child: AnimatedSize(
            alignment: Alignment.topCenter,
            duration: motion,
            curve: Curves.easeOutCubic,
            child: AnimatedSwitcher(
              duration: motion,
              switchInCurve: Curves.easeOutCubic,
              transitionBuilder: (c, a) => FadeTransition(
                opacity: a,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(.045, 0),
                    end: Offset.zero,
                  ).animate(a),
                  child: c,
                ),
              ),
              child: SingleChildScrollView(
                key: ValueKey(network),
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.only(
                          left: 6,
                          top: 4,
                          bottom: 12,
                        ),
                        child: Icon(
                          network
                              ? LucideIcons.globe
                              : LucideIcons.receipt_text,
                          color: ctx.link,
                          size: 33,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        title,
                        style: type(26, weight: strong, color: ctx.text),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(6, 8, 6, 18),
                      child: Text(
                        network
                            ? (en
                                  ? 'Only the selected services will connect.'
                                  : '只开启所选服务，账本保留在本机')
                            : (en
                                  ? 'Optional. You can allow access later.'
                                  : '权限按需开启，也可以稍后再选'),
                        style: type(14, color: ctx.secondary, height: 1.4),
                      ),
                    ),
                    ...body,
                  ],
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
          child: Column(
            children: [
              _Button(
                network
                    ? (touched
                          ? (en ? 'Save selection' : '保存选择')
                          : ctx.uiLabel('使用推荐设置'))
                    : (en ? 'Continue' : '继续'),
                busy != null
                    ? null
                    : () {
                        if (network) {
                          choose(choices);
                        } else {
                          setState(() => network = true);
                        }
                      },
                key: Key(
                  network
                      ? (touched ? 'net-save' : 'net-recommend')
                      : 'welcome-next',
                ),
                primary: true,
                fill: true,
              ),
              if (network)
                TextButton(
                  key: const Key('net-offline'),
                  onPressed: () => choose(_NetworkDraft(widget.owner)),
                  child: Text(
                    en ? 'Use offline' : '离线使用',
                    style: type(15, color: ctx.secondary),
                  ),
                )
              else
                const SizedBox(height: 12),
            ],
          ),
        ),
      ],
    );
  }
}
