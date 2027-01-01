part of 'main.dart';

// This pack transcribes audio. It does not select or install a cleanup model.
extension _SpeechPack on _OverviewState {
  Future<bool> _speechPackReady() async {
    try {
      return await device.invokeMethod<bool>('speechReady') == true;
    } on Exception {
      return false;
    }
  }

  Future<void> speechPackSettings() async {
    final installed = await _speechPackReady();
    if (mounted) await _offerSpeechPack(installed: installed);
  }

  Future<void> _offerSpeechPack({bool installed = false}) =>
      serviceSheet<void>((_) => _SpeechPackPanel(this, installed: installed));
}

class _SpeechPackPanel extends StatefulWidget {
  const _SpeechPackPanel(this.owner, {required this.installed});
  final _OverviewState owner;
  final bool installed;

  @override
  State<_SpeechPackPanel> createState() => _SpeechPackPanelState();
}

class _SpeechPackPanelState extends State<_SpeechPackPanel> {
  late bool installed = widget.installed;
  String? action, failure;
  bool get current =>
      mounted &&
      widget.owner.mounted &&
      ModalRoute.isCurrentOf(context) == true;

  void cancel() {
    if (action == null || action == 'remove') return;
    action = null;
    unawaited(
      device.invokeMethod<void>('speechCancelInstall').catchError((_) {}),
    );
  }

  @override
  void dispose() {
    cancel();
    super.dispose();
  }

  Future<void> install(String method) async {
    if (!current || action != null || installed) return;
    widget.owner.speechPackProgress.value = 0;
    setState(() {
      action = method;
      failure = null;
    });
    bool ok = false;
    String? error;
    try {
      // false means a dismissed picker or a cancelled download.
      ok = await device.invokeMethod<bool>('speechInstall', method) == true;
    } on PlatformException catch (e) {
      error = e.code;
    } on Exception {
      error = 'unavailable';
    }
    if (!mounted || !widget.owner.mounted || action != method) return;
    setState(() {
      installed = ok;
      failure = error == 'speechArchive' && method != 'import'
          ? 'verify'
          : error;
      action = null;
    });
    if (ok && current) {
      final message = widget.owner.holdVoice
          ? (context.english ? 'Installed. Hold + to speak.' : '已安装，按住＋说话')
          : (context.english
                ? 'Installed. Tap the mic to speak.'
                : '已安装，点麦克风说话');
      Navigator.pop(context);
      widget.owner.notice(message);
    }
  }

  Future<void> remove() async {
    if (!current || action != null || !installed) return;
    final en = context.english;
    final confirmed = await widget.owner.confirmAction(
      en ? 'Remove speech pack?' : '移除语音识别包？',
      en ? 'Reinstall to use voice entry again.' : '再次使用语音记账时需重新安装。',
      action: en ? 'Remove' : '移除',
      danger: true,
    );
    if (!confirmed || !current) return;
    setState(() {
      action = 'remove';
      failure = null;
    });
    bool ok = false;
    try {
      ok = await device.invokeMethod<bool>('speechRemove') == true;
    } on Exception {
      ok = false;
    }
    if (!mounted) return;
    setState(() {
      installed = !ok;
      action = null;
      failure = ok ? null : 'remove';
    });
  }

  String errorText(String code, bool en) => switch (code) {
    'speechArchive' =>
      en
          ? 'Invalid speech pack. Choose the original Ledger ZIP.'
          : '识别包无效，请选择 Ledger 发布的 ZIP',
    'verify' =>
      en ? 'Verification failed. Retry or switch sources.' : '校验失败，可重试或换个来源',
    'speechStorage' => en ? 'Not enough storage' : '存储空间不足',
    'speechDownload' =>
      en ? 'Download failed. Retry or switch sources.' : '下载失败，可重试或换个来源',
    'speechImport' => en ? 'Cannot read this file' : '无法读取文件，请重新选择',
    'busy' => en ? 'Busy. Try again later.' : '正在使用，请稍后再试',
    'remove' => en ? 'Could not remove speech pack' : '移除失败，请重试',
    _ => en ? 'Could not install speech pack' : '安装失败，请重试',
  };

  @override
  Widget build(BuildContext context) {
    final en = context.english;
    final working = action != null && action != 'remove';
    return PopScope<Object?>(
      onPopInvokedWithResult: (popped, _) {
        if (popped) cancel();
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          widget.owner.serviceTitle(context.uiLabel('语音识别包')),
          Text(
            en ? 'X-ASR · Offline Chinese and English' : 'X-ASR · 中英文离线识别',
            style: type(14, color: context.secondary),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          if (failure != null)
            Padding(
              padding: const EdgeInsets.all(10),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  errorText(failure!, en),
                  style: type(14, color: Theme.of(context).colorScheme.error),
                ),
              ),
            ),
          if (working)
            ValueListenableBuilder<double>(
              valueListenable: widget.owner.speechPackProgress,
              builder: (ctx, value, _) {
                final label = switch (action) {
                  'download' => en ? 'ModelScope' : '魔搭',
                  'github' => 'GitHub',
                  _ => en ? 'Importing' : '正在导入',
                };
                return Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Text(
                        '${value >= .8 ? (en ? "Installing" : "正在安装") : label} · ${(value * 100).floor()}%',
                        style: type(16, weight: semibold),
                      ),
                      const SizedBox(height: 12),
                      LinearProgressIndicator(
                        key: const Key('speech-pack-progress'),
                        value: value,
                      ),
                    ],
                  ),
                );
              },
            )
          else if (installed)
            _ServiceRow(
              en ? 'Remove speech pack' : '移除语音识别包',
              remove,
              key: const Key('speech-pack-remove'),
              icon: Icons.delete_outline_rounded,
              busy: action == 'remove',
              chevron: false,
            )
          else ...[
            _ServiceRow(
              en ? 'Download' : '下载识别包',
              () => install('download'),
              detail: en ? 'ModelScope · ~128 MiB' : '魔搭 · 约 128 MiB',
              key: const Key('speech-pack-download'),
              icon: Icons.download_rounded,
            ),
            _ServiceRow(
              en ? 'Alternate download' : '备用下载',
              () => install('github'),
              detail: 'GitHub · 124 MiB',
              key: const Key('speech-pack-github'),
              icon: Icons.cloud_download_outlined,
            ),
            _ServiceRow(
              en ? 'Import ZIP' : '导入 ZIP',
              () => install('import'),
              detail: en
                  ? 'Original Ledger ZIP · Do not unzip'
                  : '仅限 Ledger 语音包，无需解压',
              key: const Key('speech-pack-import'),
              icon: Icons.folder_open_rounded,
            ),
          ],
          TextButton(
            key: Key(working ? 'speech-pack-cancel' : 'speech-pack-later'),
            onPressed: action == 'remove' ? null : () => Navigator.pop(context),
            child: Text(
              working
                  ? context.uiLabel('取消')
                  : installed
                  ? context.uiLabel('完成')
                  : (en ? 'Not now' : '稍后'),
            ),
          ),
        ],
      ),
    );
  }
}
