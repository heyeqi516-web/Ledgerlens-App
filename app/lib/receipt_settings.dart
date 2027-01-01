part of 'main.dart';

extension _ReceiptOptions on _OverviewState {
  bool get localReceiptSemantics => _CleanupTool.receipt.usesModel(prefs);
  String get receiptModeLabel => online.canCleanReceipt
      ? '在线'
      : localReceiptSemantics
      ? '端侧模型'
      : '快速整理';

  Future<void> receiptSettings() async {
    var installed = await _semanticReady();
    if (!mounted) return;
    var stored = await savedKey(online.receiptDestination.root);
    if (!mounted) return;
    var busy = false;
    await preferenceScreen('图片整理', (ctx, refresh) {
      final target = online.receiptDestination;
      final ready = stored && validModelId(target.model);
      final active = ready && online.canCleanReceipt;
      final host = Uri.tryParse(target.root)?.host ?? '';
      bool current() =>
          mounted && ctx.mounted && ModalRoute.isCurrentOf(ctx) == true;

      Future<void> choose(String action) async {
        if (busy || !current() || target != online.receiptDestination) return;
        busy = true;
        try {
          if (action != 'online') {
            final ok = await _localCleanup(
              _CleanupTool.receipt,
              action,
              installed,
            );
            if (!ok || !current()) return;
            if (action == 'local') installed = true;
            if (action == 'remove') installed = false;
            return;
          }
          if (active) return;
          if (!ready) {
            await assistantSettings(inside: true);
            if (current()) {
              stored = await savedKey(online.receiptDestination.root);
            }
            return;
          }

          // A key or a speech grant never constitutes permission to send OCR.
          final enabled = online.enabled(Online.chat);
          final en = ctx.english;
          final destination = '$host · ${target.model}';
          final ok = await confirmAction(
            en ? 'Allow online receipt cleanup?' : '允许图片在线整理？',
            [
              destination,
              en
                  ? 'Only redacted text snippets are sent to identify merchants and categories. Images and ledger data stay on the device.'
                  : '仅发送去敏后的文字片段，整理商家和分类。图片和账本不上传。',
              if (!enabled)
                en
                    ? 'This enables network access for the assistant.'
                    : '同时允许 AI 助手联网。',
            ].join('\n'),
            action: en ? 'Allow' : '允许',
          );
          if (!ok || !current() || target != online.receiptDestination) return;
          stored = await savedKey(target.root);
          if (!current() ||
              !stored ||
              target != online.receiptDestination ||
              enabled != online.enabled(Online.chat)) {
            return;
          }
          final consent = target.consent;
          change(() {
            if (!enabled) online.setAllowed(Online.chat, true);
            prefs[_CleanupTool.receipt.key] = consent;
          });
          unawaited(persist(settingsOnly: true));
        } finally {
          busy = false;
          if (current()) refresh();
        }
      }

      return [
        _Section.preferences([
          _PreferenceChoice(
            '快速整理',
            () => choose('basic'),
            !localReceiptSemantics && !active,
            detail: ctx.uiLabel('完全离线'),
            icon: LucideIcons.zap,
            key: const Key('receipt-basic'),
          ),
          _PreferenceChoice(
            '端侧模型',
            () => choose('local'),
            localReceiptSemantics,
            detail: ctx.uiLabel(
              installed ? 'Qwen3 · 与语音共用' : '下载 Qwen3 · 347 MB · 仅在本机运行',
            ),
            icon: LucideIcons.sparkles,
            key: const Key('receipt-local'),
          ),
          _PreferenceChoice(
            '在线整理',
            () => choose('online'),
            active,
            detail: ready
                ? (ctx.english ? 'Assistant API · $host' : '跟随助手 · $host')
                : ctx.uiLabel('先配置助手 API'),
            icon: LucideIcons.globe,
            key: const Key('receipt-online'),
          ),
        ]),
        if (installed)
          _Section([
            _ServiceRow(
              '移除端侧模型',
              () => choose('remove'),
              key: const Key('receipt-remove'),
              value: '347 MB',
              icon: Icons.delete_outline_rounded,
            ),
          ]),
      ];
    });
  }
}
