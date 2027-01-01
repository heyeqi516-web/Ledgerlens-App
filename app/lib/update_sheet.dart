part of 'main.dart';

extension _UpdateSheet on _OverviewState {
  Future<void> showUpdateSheet(LedgerRelease release) =>
      serviceSheet<void>((_) => _UpdatePanel(this, release));
}

enum _UpdateStep {
  offer,
  downloading,
  cancelling,
  ready,
  installing,
  permission,
}

class _UpdatePanel extends StatefulWidget {
  const _UpdatePanel(this.owner, this.release);
  final _OverviewState owner;
  final LedgerRelease release;

  @override
  State<_UpdatePanel> createState() => _UpdatePanelState();
}

class _UpdatePanelState extends State<_UpdatePanel> {
  var step = _UpdateStep.offer;
  String? failure;
  int generation = 0;
  bool closed = false;
  bool get live => mounted && !closed && widget.owner.mounted;
  bool get current => live && ModalRoute.isCurrentOf(context) == true;
  bool get pulling =>
      step == _UpdateStep.downloading || step == _UpdateStep.cancelling;
  bool get busy => pulling || step == _UpdateStep.installing;

  Json request(LedgerApk apk) => {
    'repo': widget.release.repo,
    'version': widget.release.version,
    'name': apk.name,
    'size': apk.size,
    'sha256': apk.sha256,
    'mirror': false,
  };

  Future<void> download() async {
    final apk = widget.release.apk;
    if (!current || step != _UpdateStep.offer || apk == null) return;
    final id = ++generation;
    widget.owner.updateProgress.value = 0;
    setState(() {
      step = _UpdateStep.downloading;
      failure = null;
    });
    bool ok = false;
    String? error;
    try {
      ok =
          await device.invokeMethod<bool>('updateDownload', request(apk)) ==
          true;
    } on PlatformException catch (e) {
      error = e.code;
    } on Exception {
      error = 'updateNetwork';
    }
    // A previous transfer may finish while its replacement is already open.
    if (!live || generation != id) return;
    setState(() {
      step = ok ? _UpdateStep.ready : _UpdateStep.offer;
      failure = error;
    });
  }

  Future<void> cancel() async {
    // Exiting also cancels the native signature check before Android UI opens.
    if (step != _UpdateStep.downloading &&
        !(closed && step == _UpdateStep.installing)) {
      return;
    }
    ++generation;
    if (!closed) setState(() => step = _UpdateStep.cancelling);
    try {
      await device.invokeMethod<void>('updateCancel');
    } on Exception {
      // Native may already have closed the request.
    }
    if (live) setState(() => step = _UpdateStep.offer);
  }

  void close() {
    if (closed) return;
    closed = true;
    unawaited(cancel());
  }

  @override
  void dispose() {
    close();
    super.dispose();
  }

  Future<void> install() async {
    final apk = widget.release.apk;
    if (!current || busy || step == _UpdateStep.offer || apk == null) return;
    setState(() {
      step = _UpdateStep.installing;
      failure = null;
    });
    String? result, error;
    try {
      result = await device.invokeMethod<String>('updateInstall', request(apk));
    } on PlatformException catch (e) {
      error = e.code;
    } on Exception {
      error = 'updateInstall';
    }
    if (!mounted || !live) return;
    if (result == 'opened' && current) {
      step = _UpdateStep.ready;
      Navigator.pop(context);
      return;
    }
    setState(() {
      step = switch (error) {
        'updateVerify' ||
        'updateMismatch' ||
        'updateStorage' => _UpdateStep.offer,
        _ =>
          result == 'permission' ? _UpdateStep.permission : _UpdateStep.ready,
      };
      failure = result == null ? error ?? 'updateInstall' : null;
    });
  }

  void defer(bool skip) {
    if (!current || busy) return;
    widget.owner.deferUpdate(widget.release, skip: skip);
    Navigator.pop(context);
  }

  String reason(bool en) => switch (failure) {
    'updateVerify' =>
      en ? 'File verification failed. Download again.' : '安装包校验失败，请重新下载',
    'updateStorage' => en ? 'Free up storage and try again.' : '存储空间不足，请清理后重试',
    'updateMismatch' =>
      en ? 'This APK does not match your app.' : '安装包与当前应用不匹配',
    'updateInstall' => en ? 'Could not open the installer.' : '无法打开系统安装器',
    'busy' => en ? 'Another update is in progress.' : '另一项更新正在进行',
    _ => en ? 'Download failed. Check your connection.' : '下载失败，请检查网络',
  };

  Widget progress(BuildContext ctx) => ValueListenableBuilder<double>(
    valueListenable: widget.owner.updateProgress,
    builder: (context, amount, _) {
      final en = ctx.english;
      final phase = amount >= 1
          ? (en ? 'Verifying…' : '校验中…')
          : '${en ? "Downloading" : "正在下载"} · ${(100 * amount).floor()}%';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            phase,
            style: type(15, color: ctx.text, weight: semibold),
          ),
          const SizedBox(height: 11),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              key: const Key('update-progress'),
              value: amount,
              minHeight: 7,
              color: ctx.link,
              backgroundColor: ctx.text.withValues(alpha: .08),
            ),
          ),
          const SizedBox(height: 15),
          _Button(
            en ? 'Cancel download' : '取消下载',
            step == _UpdateStep.downloading ? cancel : null,
            key: const Key('update-cancel'),
            fill: true,
          ),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final release = widget.release;
    final apk = release.apk;
    final en = context.english;
    final ready = !pulling && step != _UpdateStep.offer;
    final direct = apk != null;
    final duration = widget.owner.reduce
        ? Duration.zero
        : const Duration(milliseconds: 210);
    final subtitle = [
      if (ready)
        en ? 'Downloaded' : '已下载'
      else
        en ? 'Update available' : '发现新版本',
      if (apk != null) '${(apk.size / (1024 * 1024)).toStringAsFixed(1)} MiB',
    ].join(' · ');
    void github() => widget.owner.sourcePage(release.url);
    return PopScope<void>(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) close();
      },
      child: Padding(
        key: const Key('update-sheet'),
        padding: const EdgeInsets.symmetric(horizontal: 9),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                _UpdateStamp(ready, duration),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Ledger ${release.version}',
                        style: type(
                          23,
                          color: context.text,
                          weight: strong,
                          spacing: -.5,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        subtitle,
                        style: type(
                          14,
                          color: ready ? context.positive : context.secondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (release.notes.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 18),
                child: Text(
                  release.notes.trim(),
                  style: type(
                    15,
                    height: 1.55,
                    color: context.text,
                    weight: FontWeight.w400,
                  ),
                ),
              ),
            const SizedBox(height: 20),
            AnimatedSize(
              duration: duration,
              alignment: Alignment.topCenter,
              curve: Curves.easeOutCubic,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (failure != null || step == _UpdateStep.permission)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          failure != null
                              ? reason(en)
                              : en
                              ? 'Allow Ledger to install apps, then return and tap Install again.'
                              : '允许 Ledger 安装应用后，返回这里再点「安装」。',
                          style: type(
                            14,
                            height: 1.4,
                            color: failure != null
                                ? Theme.of(context).colorScheme.error
                                : context.link,
                          ),
                        ),
                      ),
                    ),
                  if (pulling)
                    progress(context)
                  else if (!direct)
                    _Button(
                      en ? 'View release on GitHub' : '查看 GitHub 发布页',
                      github,
                      key: const Key('update-github'),
                      primary: true,
                      fill: true,
                      icon: Icons.open_in_new_rounded,
                    )
                  else if (ready)
                    _Button(
                      en ? 'Install' : '安装',
                      busy ? null : install,
                      key: const Key('update-install'),
                      primary: true,
                      fill: true,
                      icon: Icons.install_mobile_rounded,
                    )
                  else
                    _Button(
                      failure != null
                          ? (en ? 'Retry download' : '重新下载')
                          : (en ? 'Download now' : '立即下载'),
                      download,
                      key: const Key('update-download'),
                      primary: true,
                      fill: true,
                      icon: Icons.download_rounded,
                    ),
                ],
              ),
            ),
            if (direct || release.repo == projectRepo) ...[
              const SizedBox(height: 5),
              if (release.repo == projectRepo && !busy && !ready)
                _ServiceRow(
                  en ? 'China mirror' : '国内镜像',
                  widget.owner.openUpdateMirror,
                  key: const Key('update-mirror'),
                  detail: en
                      ? 'Lanzou · Copy code $_mirrorCode'
                      : '蓝奏云 · 复制提取码 $_mirrorCode',
                  chevron: false,
                  trailing: Icon(
                    Icons.open_in_new_rounded,
                    size: 18,
                    color: context.secondary,
                  ),
                ),
              if (direct)
                _ServiceRow(
                  en ? 'GitHub release' : 'GitHub 发布页',
                  github,
                  key: const Key('update-github'),
                  chevron: false,
                  trailing: Icon(
                    Icons.open_in_new_rounded,
                    size: 18,
                    color: context.secondary,
                  ),
                ),
            ],
            if (!busy) ...[
              const SizedBox(height: 6),
              _rule(context),
              const SizedBox(height: 3),
              OverflowBar(
                alignment: MainAxisAlignment.spaceEvenly,
                overflowAlignment: OverflowBarAlignment.center,
                children: [
                  TextButton(
                    key: const Key('update-later'),
                    onPressed: () => defer(false),
                    child: Text(en ? 'Remind me later' : '稍后提醒'),
                  ),
                  TextButton(
                    key: const Key('update-skip'),
                    onPressed: () => defer(true),
                    child: Text(
                      en ? 'Skip this version' : '跳过此版本',
                      style: TextStyle(color: context.secondary),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _UpdateStamp extends StatelessWidget {
  const _UpdateStamp(this.ready, this.duration);
  final bool ready;
  final Duration duration;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      width: 52,
      height: 58,
      child: Stack(
        alignment: Alignment.center,
        children: [
          for (final front in [false, true])
            AnimatedRotation(
              turns: front ? (ready ? 0 : .018) : -.04,
              duration: duration,
              curve: Curves.easeOutCubic,
              child: Transform.translate(
                offset: Offset(front ? 4 : -4, 0),
                child: FittedBox(
                  child: ClipPath(
                    clipper: const _ReceiptMiniCut(),
                    child: ColoredBox(
                      color: front
                          ? (ready ? context.positive : context.text)
                          : vermilion,
                      child: SizedBox(
                        width: 99,
                        height: 136,
                        child: Icon(
                          ready
                              ? Icons.check_rounded
                              : Icons.arrow_upward_rounded,
                          color: context.surface,
                          size: 72,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
