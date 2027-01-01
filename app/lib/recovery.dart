part of 'main.dart';

/// Recovery has no dependency on an active ledger, initialized services,
/// network calls or a navigator owned by the damaged session.
class _RecoveryApp extends StatelessWidget {
  const _RecoveryApp({this.target});
  final bool? target;
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(brightness: Brightness.light),
    darkTheme: ThemeData(brightness: Brightness.dark),
    home: _RecoveryPage(target: target),
  );
}

class _RecoveryPage extends StatefulWidget {
  const _RecoveryPage({this.target});
  final bool? target;
  @override
  State<_RecoveryPage> createState() => _RecoveryPageState();
}

class _RecoveryPageState extends State<_RecoveryPage> {
  Library? library;
  List<BackupPoint> points = [];
  LedgerBook? preview;
  ImportPreview? migration;
  bool busy = true;
  String? message;
  bool? resetDemo;
  bool fresh = false;

  @override
  void initState() {
    super.initState();
    unawaited(inspect());
  }

  Future<void> inspect() async {
    setState(() {
      busy = true;
      library = null;
      preview = null;
      points = [];
      message = null;
      resetDemo = null;
    });
    Library? lib;
    try {
      final path = await device.invokeMethod<String>('directory');
      lib = _deviceLibrary(path!);
      await lib.open(target: widget.target);
      if (widget.target != null && !await lib.save(prefsOnly: true)) {
        throw const FileSystemException('无法切换');
      }
      if (mounted) runApp(Ledger(library: lib));
    } catch (_) {
      List<BackupPoint> list = [];
      if (lib?.fault == LibraryFault.book) {
        try {
          list = await lib!.points();
        } on FileSystemException {
          message = '暂时读不到本机备份。';
        }
      }
      if (mounted) {
        setState(() {
          busy = false;
          library = lib;
          points = list;
        });
      }
    }
  }

  Future<void> select({BackupPoint? point, bool empty = false}) async {
    final lib = library;
    if (lib == null || busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      late LedgerBook b;
      migration = null;
      if (empty) {
        b = lib.demo
            ? LedgerBook.showcase(extended: lib.followsSampleClock)
            : LedgerBook.blank();
      } else if (point != null) {
        b = await lib.restorePreview(point.name);
      } else {
        final text = await device.invokeMethod<String>('pickBackup');
        if (text == null) return;
        final incoming = await Library.importPreview(
          text,
          decodePicture: decodeImportedPicture,
        );
        b = incoming.book;
        migration = incoming.migrated ? incoming : null;
      }
      if (lib.demo != b.demo) {
        message = lib.demo ? '请使用示例账本的备份。' : '请使用个人账本的备份。';
        return;
      }
      preview = b;
      fresh = empty;
    } on MigrationError catch (e) {
      message = e.message;
    } catch (_) {
      message = '未能读取这份备份，原文件未改动。';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> confirm() async {
    final lib = library;
    if (lib == null || busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    final ok = resetDemo != null
        ? await lib.recoverPreferences(target: resetDemo!)
        : await lib.recover(preview!);
    if (!mounted) return;
    if (ok) {
      await inspect();
      return;
    }
    setState(() {
      busy = false;
      message = '未能完成恢复。请检查存储空间后重试。';
    });
  }

  @override
  Widget build(BuildContext context) {
    final lib = library;
    final isSettings = lib?.fault == LibraryFault.settings;
    final isBook = lib?.fault == LibraryFault.book;
    final label = (resetDemo ?? lib?.demo ?? false) ? '示例账本' : '个人账本';
    final b = preview;
    final confirmMode = b != null || resetDemo != null;
    return PopScope(
      canPop: !busy && !confirmMode,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !busy) {
          setState(() {
            preview = null;
            resetDemo = null;
            message = null;
          });
        }
      },
      child: Scaffold(
        backgroundColor: context.sheet,
        body: SafeArea(
          child: AbsorbPointer(
            absorbing: busy,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(22, 34, 22, 32),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Icon(
                    Icons.restore_page_outlined,
                    color: context.accent,
                    size: 41,
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  confirmMode
                      ? label
                      : isSettings
                      ? '设置无法读取'
                      : isBook
                      ? '$label无法读取'
                      : '检查账本',
                  style: type(25, weight: strong),
                ),
                const SizedBox(height: 12),
                Text(
                  confirmMode
                      ? isSettings
                            ? '保留原设置文件，重新初始化显示和联网偏好。账目不会改变。'
                            : fresh
                            ? '将原文件另存到本机，再${lib!.demo ? "载入示例数据" : "新建空白账本"}。'
                            : '将原文件另存到本机，再写入已检查的备份。'
                      : isSettings
                      ? '原文件已保留。可重置本机设置，再选择要打开的账本。'
                      : isBook
                      ? '原文件已保留。选择可用的备份，确认后再恢复。'
                      : busy
                      ? '正在检查本机文件…'
                      : '请确认设备存储可用后重试。',
                  style: type(15, height: 1.5, color: context.secondary),
                ),
                const SizedBox(height: 22),
                if (message != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      message!,
                      style: type(14, color: context.accent),
                    ),
                  ),
                if (busy) const Center(child: CircularProgressIndicator()),
                if (!busy && confirmMode) ...[
                  if (b != null && migration != null)
                    _MigrationReceipt(migration!)
                  else if (b != null)
                    _Section([
                      _Option('流水', null, value: '${b.records.length} 笔'),
                      _Option('账户', null, value: '${b.accounts.length} 个'),
                      _Option('计划', null, value: '${b.plans.length} 项'),
                    ]),
                  _Button(
                    isSettings
                        ? '重置设置'
                        : fresh
                        ? '确认创建'
                        : '确认恢复',
                    confirm,
                    fill: true,
                    primary: true,
                  ),
                  const SizedBox(height: 9),
                  _Button(
                    '取消',
                    () => setState(() {
                      preview = null;
                      resetDemo = null;
                      message = null;
                    }),
                    fill: true,
                  ),
                ] else if (!busy) ...[
                  if (isSettings)
                    _Section([
                      _Option(
                        '重置设置并打开个人账本',
                        () => setState(() => resetDemo = false),
                        icon: Icons.account_balance_wallet_outlined,
                      ),
                      _Option(
                        '重置设置并打开示例账本',
                        () => setState(() => resetDemo = true),
                        icon: Icons.auto_stories_outlined,
                      ),
                    ]),
                  if (isBook) ...[
                    _Button(
                      '选择 Ledger 或存根备份',
                      () => select(),
                      fill: true,
                      primary: true,
                      icon: Icons.file_open_outlined,
                    ),
                    const SizedBox(height: 18),
                    if (points.isNotEmpty)
                      _Section([
                        for (final p in points)
                          _BackupRow(p, () => select(point: p)),
                      ], title: '本机备份'),
                    _Button(
                      lib!.demo ? '重新载入示例数据' : '新建空白账本',
                      () => select(empty: true),
                      fill: true,
                      danger: true,
                    ),
                    const SizedBox(height: 9),
                  ],
                  _Button('重试', inspect, fill: true),
                  if (widget.target != null) ...[
                    const SizedBox(height: 9),
                    _Button('返回原账本', main, fill: true),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BackupRow extends StatelessWidget {
  const _BackupRow(this.point, this.tap, {this.onLongPress});
  final BackupPoint point;
  final VoidCallback tap;
  final VoidCallback? onLongPress;
  @override
  Widget build(BuildContext context) {
    final at = point.savedAt.toLocal();
    final now = DateTime.now();
    final date = point.automatic ? DateTime.parse(point.name.substring(5)) : at;
    final delta = dayOffset(now) - dayOffset(date);
    final label = delta == 0
        ? '今天'
        : delta == 1
        ? '昨天'
        : date.year == now.year
        ? shortDate(date)
        : stamp(date);
    return Semantics(
      button: true,
      child: GestureDetector(
        key: ValueKey('restore-${point.name}'),
        onTap: tap,
        onLongPress: onLongPress,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(15, 14, 12, 14),
          child: Row(
            children: [
              Icon(
                point.encrypted
                    ? LucideIcons.lock_keyhole
                    : point.manual
                    ? Icons.bookmark_border_rounded
                    : Icons.restore_rounded,
                size: 23,
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    fitText(
                      label,
                      type(16, weight: strong),
                      alignment: Alignment.centerLeft,
                    ),
                    const SizedBox(height: 3),
                    fitText(
                      '${week(date)}  ${two(at.hour)}:${two(at.minute)}',
                      type(13, color: context.secondary),
                      alignment: Alignment.centerLeft,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 9),
              Flexible(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: fitText(
                    point.count == null
                        ? '${(point.bytes / 1024).ceil()} KB'
                        : '${point.count} 笔',
                    type(15.5, weight: semibold),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: context.secondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
