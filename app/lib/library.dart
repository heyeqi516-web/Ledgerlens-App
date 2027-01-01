part of 'main.dart';

// Only bounded, validated static WebP bytes reach this decoder. Re-encode
// without source metadata and keep each photo below our PNG storage limit.
Future<String> decodeImportedPicture(
  String encoded,
  int width,
  int height,
) async {
  final scale = math.min(1, 160 / math.max(width, height));
  final codec = await ui.instantiateImageCodec(
    base64Decode(encoded),
    targetWidth: math.max(1, (width * scale).round()),
    targetHeight: math.max(1, (height * scale).round()),
    allowUpscaling: false,
  );
  try {
    if (codec.frameCount != 1) throw const FormatException('仅支持静态图');
    final frame = await codec.getNextFrame();
    try {
      final bytes = await frame.image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      if (bytes == null) throw const FormatException('图片无法读取');
      return base64Encode(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
    } finally {
      frame.image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

extension _Archive on _OverviewState {
  void checkClock() {
    _midnight?.cancel();
    final lib = widget.library;
    if (!mounted || lib == null || (book.demo && !lib.followsSampleClock)) {
      return;
    }
    final n = DateTime.now();
    if (dayOffset(n) != 0) {
      // Store civil dates against the old epoch before switching to today.
      if (ModalRoute.of(context)?.isCurrent == false) {
        _midnight = Timer(const Duration(seconds: 30), checkClock);
        return;
      }
      unawaited(() async {
        final ok = await lib.advanceDay(
          now: n,
          canApply: () => mounted && ModalRoute.of(context)?.isCurrent != false,
        );
        if (!mounted) return;
        if (ok) {
          widget.restart();
        } else {
          if (lib.failed) change(() => diskIssue = true);
          _midnight?.cancel();
          _midnight = Timer(const Duration(seconds: 30), checkClock);
        }
      }());
      return;
    }
    if (!book.demo && book.options['postDue'] == true) {
      final start = parseDate(book.options['autoFrom'] ?? '') ?? 0;
      if (prefs['ratesAuto'] == true && book.needsBillRate(start, n)) {
        unawaited(refreshQuotes(Online.fiat, manual: false, forBill: true));
      }
      final posted = book.postDue(start: start, clock: n);
      if (posted > 0) {
        unawaited(persist().then((ok) async {
          if (ok && mounted && !book.demo) {
            await device.invokeMethod<void>('postedNotice', posted).catchError((Object _) {});
          }
        }));
        if (mounted) change(() {});
      }
    }
    _midnight = Timer(Duration(seconds: 61 - n.second), checkClock);
  }

  void notice(String value, {VoidCallback? undo}) {
    if (!mounted) return;
    // A quick disk error can beat the closing route's Future. Never put a
    // success message over its retry action. The change is still undoable.
    if (diskIssue &&
        (widget.library?.failedStage ?? WriteStage.book) == WriteStage.book &&
        (value.startsWith('已') || value.contains('成功'))) {
      if (undo == null) return;
      value = '本次更改';
    }
    if (classic) {
      tell(value, action: undo);
      return;
    }
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(
            value,
            style: type(14, weight: semibold, color: context.surface),
          ),
          backgroundColor: context.text,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(17),
          ),
          duration: Duration(seconds: undo == null ? 2 : 4),
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(18, 0, 18, 100),
          action: undo == null
              ? null
              : SnackBarAction(
                  label: '撤销',
                  textColor: context.surface,
                  onPressed: undo,
                ),
        ),
      );
  }

  Future<bool> archiveConfirm(
    String title,
    String note,
    String action, {
    bool caution = false,
    ImportPreview? migration,
    Widget? summary,
  }) async {
    if (!mounted) return false;
    final approved = await showGeneralDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '取消',
      barrierColor: Colors.black.withValues(alpha: .55),
      transitionDuration: Duration(milliseconds: reduce ? 0 : 230),
      transitionBuilder: (ctx, motion, _, child) {
        final t = Curves.easeOutCubic.transform(motion.value);
        return Opacity(
          opacity: t,
          child: Transform.scale(scale: .945 + .055 * t, child: child),
        );
      },
      pageBuilder: (ctx, _, _) => SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 355),
              child: Material(
                color: ctx.dark ? const Color(0xff25252b) : ctx.surface,
                borderRadius: BorderRadius.circular(25),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(23, 22, 23, 15),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: type(19, weight: strong, color: ctx.text),
                      ),
                      const SizedBox(height: 15),
                      if (migration != null) _MigrationReceipt(migration),
                      ?summary,
                      Text(
                        note,
                        style: type(
                          migration == null ? 15 : 13.8,
                          height: 1.5,
                          color: ctx.secondary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Flexible(
                            child: TextButton(
                              onPressed: () => Navigator.pop(ctx, false),
                              child: fitText(
                                '取消',
                                type(
                                  15,
                                  weight: semibold,
                                  color: ctx.secondary,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Flexible(
                            child: TextButton(
                              onPressed: () => Navigator.pop(ctx, true),
                              child: fitText(
                                action,
                                type(
                                  15,
                                  weight: strong,
                                  color: caution ? ctx.accent : ctx.positive,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return approved == true && mounted;
  }

  Future<void> switchBook() async {
    final demo = book.demo, lib = widget.library;
    final ok = await archiveConfirm(
      demo ? '切换到个人账本？' : '切换到示例账本？',
      '两本账分开保存，随时可切回。',
      '切换',
    );
    if (!ok || !mounted) return;
    if (lib == null) {
      Navigator.of(context).popUntil((r) => r.isFirst);
      change(() {
        book = demo ? LedgerBook.blank() : LedgerBook.showcase(extended: true);
        account = null;
      });
      return;
    }
    final switched = await lib.changeBook(!demo);
    if (!mounted) return;
    if (!switched) {
      final target = lib.brokenTarget;
      if (target != null &&
          await archiveConfirm('账本无法打开', '当前账本已保存。要检查另一份账本的恢复点吗？', '检查')) {
        runApp(_RecoveryApp(target: target));
      } else {
        notice('未切换，原账本仍保留');
      }
      return;
    }
    Navigator.of(context).popUntil((r) => r.isFirst);
    widget.restart();
  }

  Future<void> exportBook() async {
    if (!await archiveConfirm(
      '导出数据？',
      '未加密的 JSON 包含账户、流水、备注和计划。草稿、对话与密钥留在本机。',
      '选择位置',
    )) {
      return;
    }
    if (!mounted) return;
    try {
      final now = DateTime.now();
      final count = book.records.length;
      final bytes = await Library.exportChecked(book);
      final saved = await device.invokeMethod<bool>('saveBackup', {
        'name':
            'Ledger-${book.demo ? "Sample" : "Book"}-${stamp(now)}-${two(now.hour)}${two(now.minute)}.json',
        'data': bytes,
      });
      if (saved == true) notice('已导出 $count 笔流水');
    } catch (_) {
      notice('未能导出，请检查文件位置与空间');
    }
  }

  Future<void> reviewReplace(
    LedgerBook next,
    String action, {
    String? file,
    ImportPreview? migration,
  }) async {
    final lib = widget.library;
    if (!mounted || lib == null) return;
    var target = book.demo;
    if (next.demo != book.demo) {
      final selected = await panel<bool>(
        '选择要替换的账本',
        (ctx) => _Section([
          _Option(
            next.demo ? '进入示例账本再导入' : '进入个人账本再导入',
            () => Navigator.pop(ctx, next.demo),
            icon: Icons.swap_horiz_rounded,
          ),
          if (next.demo)
            _Option(
              '仍导入个人账本',
              () => Navigator.pop(ctx, false),
              danger: true,
              icon: Icons.warning_amber_rounded,
            ),
        ], note: next.demo ? '这是示例备份，建议导入示例账本。' : '个人流水只会导入个人账本。'),
      );
      if (selected == null || !mounted) return;
      target = selected;
    }
    final label = target ? '示例账本' : '个人账本';
    final old = await lib.sizeOf(target);
    final cross = next.demo && !target;
    final switching = target != book.demo;
    final current = book;
    final revision = book.revision;
    final note = migration == null
        ? '${cross ? "示例数据将替换个人账本。\n" : ""}'
              '账目、预算、分类和模板会一起替换，联网设置和密钥保留。可从「本机备份」撤回。'
        : '${cross ? "示例数据将覆盖个人账本。\n" : ""}'
              '将替换原有 ${old.records} 笔流水、账户、计划、预算、分类和模板。可从「本机备份」撤回。';
    if (!await archiveConfirm(
          '$action到$label？',
          note,
          action,
          caution: true,
          migration: migration,
          summary: migration == null
              ? _BackupTotals(old, BookInventory(next))
              : null,
        ) ||
        !mounted) {
      return;
    }
    if (!identical(book, current) || book.revision != revision) {
      notice('账本刚刚更新，请重新预览');
      return;
    }
    if (switching) {
      if (file == null || !await lib.changeBook(target)) {
        notice('未能切换，原账本仍保留');
        return;
      }
    }
    var done = false;
    try {
      // Decode again after a successful switch to use the new civil epoch.
      if (switching) {
        next = (await Library.importPreview(
          file!,
          decodePicture: decodeImportedPicture,
        )).book;
      }
      done = await lib.replace(next, allowSampleImport: cross);
    } on FormatException {
      done = false;
    } finally {
      if (switching && !done) await lib.changeBook(!target);
    }
    if (!mounted) return;
    if (!done) {
      notice('未能写入，原账本已保留');
    } else {
      notice(lib.problem ?? '已$action ${next.records.length} 笔流水');
    }
    if (done || switching) {
      Navigator.of(context).popUntil((r) => r.isFirst);
      widget.restart();
    }
  }

  Future<void> restoreBook({String? name}) async {
    try {
      if (name != null) {
        await reviewReplace(await widget.library!.restorePreview(name), '恢复');
      } else {
        final text = await device.invokeMethod<String>('pickBackup');
        if (text == null) return;
        final incoming = await Library.importPreview(
          text,
          decodePicture: decodeImportedPicture,
        );
        await reviewReplace(
          incoming.book,
          incoming.migrated ? '迁移' : '导入',
          file: text,
          migration: incoming.migrated ? incoming : null,
        );
      }
    } on MigrationError catch (e) {
      if (mounted) await archiveConfirm('未更改当前账本', e.message, '知道了');
    } catch (_) {
      if (mounted) {
        await archiveConfirm('未更改当前账本', '请选择完整的 Ledger 或存根 v4 明文导出文件。', '知道了');
      }
    }
  }

  Future<void> localBackups() async {
    final lib = widget.library;
    var points = <BackupPoint>[];
    bool busy = true;
    String? issue;
    Future<void> read() async {
      try {
        points = await lib?.points() ?? [];
      } catch (_) {
        issue = '无法读取本机备份。';
      }
      busy = false;
    }

    await read();
    if (!mounted) return;
    await preferenceScreen('本机备份', (ctx, refresh) {
      Future<void> update(
        Future<bool> Function() operation, {
        String? success,
      }) async {
        if (busy) return;
        busy = true;
        issue = null;
        refresh();
        final done = await operation();
        if (!done) {
          issue = '未能完成操作，请检查存储空间。';
        }
        if (done && success != null) {
          notice(success);
        }
        await read();
        refresh();
      }

      Future<void> remove(BackupPoint point) async {
        if (lib == null || busy) return;
        if (!await archiveConfirm(
          '删除这份备份？',
          '当前账本和其他备份不会改变。此操作无法撤销。',
          '删除',
          caution: true,
        )) {
          return;
        }
        await update(() => lib.deletePoint(point.name));
      }

      Widget group(String title, List<BackupPoint> list) => _Section([
        for (final point in list)
          _BackupRow(point, () {
            if (!busy) restoreBook(name: point.name);
          }, onLongPress: () => remove(point)),
      ], title: '$title  ·  ${list.length} 份');
      final snapshots = points.where((p) => p.automatic).toList();
      final manual = points.where((p) => p.manual).toList();
      final before = points.where((p) => !p.automatic && !p.manual).toList();
      return [
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 2, 6, 15),
          child: Text(
            ctx.uiLabel(
              points.any((p) => !p.encrypted)
                  ? '有旧备份尚未加密，卸载前请先导出。'
                  : '本机备份已加密，卸载前请先导出。',
            ),
            style: type(14, height: 1.5, color: ctx.secondary),
          ),
        ),
        if (!book.demo)
          _Section([
            _Option(
              ctx.uiLabel('自动备份'),
              busy
                  ? null
                  : () => update(() async {
                      prefs['backup'] = prefs['backup'] != true;
                      return persist();
                    }),
              flag: prefs['backup'] == true,
              icon: Icons.backup_outlined,
            ),
          ]),
        if (issue != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 13),
            child: Text(issue!, style: type(14, color: ctx.accent)),
          ),
        if (snapshots.isNotEmpty) group('每日自动保存', snapshots),
        if (before.isNotEmpty) group('导入、恢复前留存', before),
        if (manual.isNotEmpty) group('手动保存', manual),
        _Button(
          '立即备份',
          lib == null || busy
              ? null
              : () => update(lib.createPoint, success: '已保存本机备份'),
          icon: Icons.add_rounded,
          fill: true,
        ),
      ];
    });
  }

  String matchLine(Entry e) =>
      '${e.title}${e.isRefund ? " · 退款" : ""}  ·  ${visibleCash(e.raw.abs(), e.unit)}\n${stamp(dateAt(e.day))} ${e.time}  ·  ${book.nameOf(e.account)}';

  Future<bool?> reviewMatch(Entry row, ReceiptMatch match) =>
      serviceSheet<bool>(
        (ctx) => watchPrivacy(
          (ctx) => Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('这笔记过吗？', style: type(21, weight: strong)),
                for (final pair in [('已有', match.entry), ('这次', row)]) ...[
                  const SizedBox(height: 16),
                  Text(pair.$1, style: type(13, color: ctx.secondary)),
                  Text(matchLine(pair.$2), style: type(16, height: 1.55)),
                ],
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: _Button(
                        '同一笔',
                        () => Navigator.pop(ctx, false),
                        fill: true,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _Button(
                        '两笔都留',
                        () => Navigator.pop(ctx, true),
                        fill: true,
                        primary: true,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );

  Future<bool> reviewImports(StatementPreview batch) async {
    final list = batch.conflicts;
    if (list.isEmpty) return true;
    final ok = await receiptPanel<bool>(
      (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const _ReceiptGrip(dismissible: true),
            Text('核对 ${list.length} 笔相似流水', style: type(19, weight: strong)),
            const SizedBox(height: 8),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: list.length,
                padding: const EdgeInsets.symmetric(horizontal: 22),
                separatorBuilder: (_, _) => const Divider(),
                itemBuilder: (ctx, i) {
                  final row = list[i];
                  return StatefulBuilder(
                    builder: (ctx, refresh) => watchPrivacy(
                      (ctx) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              '第 ${row.number} 笔 · ${row.match.reason}',
                              style: type(13, color: ctx.secondary),
                            ),
                            const SizedBox(height: 7),
                            Text(
                              '已有　${matchLine(row.match.entry)}',
                              style: type(15, height: 1.45),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '导入　${matchLine(row.incoming)}',
                              style: type(15, height: 1.45),
                            ),
                            const SizedBox(height: 12),
                            SegmentedButton<bool>(
                              segments: const [
                                ButtonSegment(value: false, label: Text('同一笔')),
                                ButtonSegment(value: true, label: Text('两笔都留')),
                              ],
                              selected: {row.keep},
                              onSelectionChanged: (v) =>
                                  refresh(() => row.keep = v.first),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 8, 22, 12),
              child: _Button(
                '继续预览',
                () => Navigator.pop(ctx, true),
                primary: true,
                fill: true,
              ),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return false;
    batch.resolve();
    return true;
  }

  Future<void> importStatement() async {
    final lib = widget.library;
    if (lib == null) return;
    try {
      final text = await device.invokeMethod<String>('pickStatement');
      if (!mounted || text == null) return;
      final source = book, revision = source.revision;
      final batch = await previewStatement(source, text);
      if (!mounted) return;
      final reviewed = batch.conflicts.isNotEmpty;
      if (reviewed && !await reviewImports(batch)) return;
      if (!mounted) return;
      final n = batch.entries.length;
      if (n == 0 && !reviewed) {
        notice('没有可追加的记录 · 疑似重复 ${batch.duplicates} · 跳过 ${batch.rejected}');
        return;
      }
      final ok = await archiveConfirm(
        n == 0 ? '记住本次核对？' : '追加到${book.demo ? '示例' : '个人'}账本？',
        n == 0
            ? '未新增流水。再次导入时跳过已核对的记录。'
            : '新增 $n 笔 · 已跳过重复 ${batch.duplicates} · 跳过 ${batch.rejected}\n'
                  '同名人民币账户会更新余额，${batch.unbound} 笔未绑定。可从本机备份撤回。',
        n == 0 ? '保存' : '追加',
        summary: n == 0
            ? null
            : watchPrivacy(
                (ctx) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!hidden)
                      Text(
                        '支出 ¥${decimal(batch.entries.sum(Flow.expense))} · 收入 ¥${decimal(batch.entries.sum(Flow.income))}',
                        style: type(14, weight: strong),
                      ),
                    const SizedBox(height: 6),
                    SizedBox(
                      height: math.min(180.0, 60.0 * n),
                      child: ListView.builder(
                        primary: false,
                        itemCount: n,
                        itemBuilder: (ctx, i) {
                          final e = batch.entries[i];
                          return SizedBox(
                            height: 60,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  '${stamp(dateAt(e.day))}  ${e.time} · ${batch.book.nameOf(e.account)}',
                                  style: type(12, color: ctx.secondary),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        e.title,
                                        style: type(14),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    Text(
                                      hidden
                                          ? '***'
                                          : '${e.income ? '+' : '−'}¥${decimal(e.fen)}',
                                      style: type(14, weight: strong),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
      );
      if (!mounted || !ok) return;
      if (source != book || revision != book.revision) {
        notice('账本已更新，请重新预览');
        return;
      }
      final done = await lib.replace(batch.book);
      if (!mounted) return;
      if (!done) {
        notice('未能写入，原账本已保留');
        return;
      }
      notice('已追加 $n 笔');
      Navigator.of(context).popUntil((r) => r.isFirst);
      widget.restart();
    } catch (_) {
      if (mounted) {
        await archiveConfirm(
          '未更改当前账本',
          '请选择 CSV 或 JSON，每次最多 10000 笔。其他格式可先用整理提示词转换。',
          '知道了',
        );
      }
    }
  }

  Future<void> _copyGuide() async {
    bool copied;
    try {
      await Clipboard.setData(const ClipboardData(text: statementPrompt));
      copied = true;
    } on PlatformException {
      copied = false;
    } on MissingPluginException {
      copied = false;
    }
    if (!mounted) return;
    await serviceSheet<void>(
      (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          serviceTitle(ctx.uiLabel(copied ? '整理提示词已复制' : '长按复制提示词')),
          if (!copied)
            Padding(
              padding: const EdgeInsets.all(12),
              child: SelectableText(statementPrompt, style: type(14)),
            ),
          for (final row in const [
            (LucideIcons.file_output, '导出原账单，删去敏感信息'),
            (LucideIcons.messages_square, '把提示词和账单发给你的助手'),
            (LucideIcons.file_down, '保存返回的 JSON，点「追加账单」'),
            (LucideIcons.list_checks, '核对收支和重复项后再导入'),
          ])
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
              child: Row(
                children: [
                  Icon(row.$1, color: ctx.link, size: 20),
                  const SizedBox(width: 14),
                  Expanded(child: Text(ctx.uiLabel(row.$2), style: type(15))),
                ],
              ),
            ),
          const SizedBox(height: 16),
          _ReceiptAction(
            ctx.uiLabel('知道了'),
            () => Navigator.pop(ctx),
            key: const Key('guide-done'),
          ),
        ],
      ),
    );
  }

  Future<void> _resetSample(BuildContext ctx) async {
    final source = book, revision = source.revision, epoch = today;
    if (!source.demo || widget.library == null) return;
    final next = await Library.newSample(epoch);
    if (mounted &&
        ctx.mounted &&
        ModalRoute.of(ctx)?.isCurrent == true &&
        identical(source, book) &&
        revision == source.revision &&
        epoch == today) {
      await reviewReplace(next, '重置');
    }
  }

  Future<void> _fillSampleHistory(BuildContext ctx) async {
    final lib = widget.library, source = book;
    final english = ctx.english;
    if (lib == null || !source.canFillSampleHistory) return;
    final revision = source.revision;
    if (!await archiveConfirm(
          english ? 'Add earlier sample entries?' : '补全往年示例？',
          english
              ? 'Only empty months from Jan 2024 to Jun 2026. Existing entries and balances stay unchanged.'
              : '只补充 2024 年 1 月至 2026 年 6 月的空白月份。已有流水和余额不变。',
          english ? 'Add' : '补全',
        ) ||
        !mounted ||
        !ctx.mounted) {
      return;
    }
    if (!identical(lib.book, source) || source.revision != revision) {
      notice('账本已更新，请重新预览');
      return;
    }
    final done = await lib.fillSampleHistory();
    if (!mounted) return;
    if (!done) {
      notice('未能写入，原账本已保留');
      return;
    }
    Navigator.of(context).popUntil((r) => r.isFirst);
    widget.restart();
  }

  Future<void> backupPage() => preferenceScreen(
    '数据与备份',
    (ctx, refresh) => [
      _Section.preferences([
        _ServiceRow('本机备份', localBackups, icon: LucideIcons.archive),
        _ServiceRow(
          '导出数据',
          exportBook,
          icon: LucideIcons.file_output,
          value: 'JSON · 未加密',
        ),
        _ServiceRow(
          '导入数据',
          () => restoreBook(),
          icon: LucideIcons.file_input,
          value: '从备份恢复',
        ),
      ], title: '备份与恢复'),
      _Section.preferences([
        _ServiceRow('图片识别', scanReceipt, icon: Icons.image_search_rounded),
        _ServiceRow(
          '追加账单',
          importStatement,
          icon: LucideIcons.list_plus,
          value: 'CSV / JSON',
        ),
        _ServiceRow('复制整理提示词', _copyGuide, icon: LucideIcons.clipboard_list),
      ], title: '账单导入'),
      _Section.preferences([
        _ServiceRow(
          book.demo ? '使用个人账本' : '查看示例账本',
          switchBook,
          icon: LucideIcons.arrow_left_right,
        ),
        if (widget.library != null && book.canFillSampleHistory)
          _ServiceRow(
            ctx.english ? 'Add earlier samples' : '补全往年示例',
            () => _fillSampleHistory(ctx),
            icon: LucideIcons.calendar_days,
            key: const Key('add-sample-history'),
          ),
      ]),
      if (book.demo)
        Center(
          child: TextButton(
            onPressed: () => _resetSample(ctx),
            child: Text('重置示例账本', style: type(14, color: ctx.secondary)),
          ),
        ),
    ],
    help: const [
      ('本机备份', '用于撤回近期更改。换机或卸载前，请另行导出。'),
      ('导入数据', '从完整备份恢复，确认后会替换当前账本。'),
      ('追加账单', '把 CSV 或 JSON 流水加入当前账本。格式不符时，可复制整理提示词。'),
    ],
  );
}

class _BackupTotals extends StatelessWidget {
  const _BackupTotals(this.current, this.incoming);
  final BookInventory current, incoming;

  @override
  Widget build(BuildContext context) {
    final changed = context.dark
        ? const Color(0xff71abff)
        : const Color(0xff0061dc);
    Widget cell(
      String text, {
      bool heading = false,
      bool left = false,
      bool newer = false,
    }) => Expanded(
      child: fitText(
        text,
        type(
          heading ? 13 : 15,
          color: heading
              ? context.secondary
              : newer
              ? changed
              : context.text,
          weight: newer ? strong : semibold,
        ),
        alignment: left ? Alignment.centerLeft : Alignment.centerRight,
      ),
    );
    Widget counts(String label, int now, int next) => Padding(
      padding: const EdgeInsets.only(top: 7),
      child: Row(
        children: [
          cell(label, left: true),
          cell('$now'),
          cell('$next', newer: now != next),
        ],
      ),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: context.text.withValues(alpha: .045),
        borderRadius: BorderRadius.circular(17),
      ),
      child: Column(
        children: [
          Row(
            children: [
              cell('项目', heading: true, left: true),
              cell('现有', heading: true),
              cell('备份', heading: true),
            ],
          ),
          counts('流水', current.records, incoming.records),
          counts('账户', current.accounts, incoming.accounts),
          if (current.relations + incoming.relations > 0)
            counts('往来', current.relations, incoming.relations),
          if (current.archived + incoming.archived > 0)
            counts('已归档', current.archived, incoming.archived),
          counts('计划', current.plans, incoming.plans),
        ],
      ),
    );
  }
}

class _MigrationReceipt extends StatelessWidget {
  const _MigrationReceipt(this.preview);
  final ImportPreview preview;

  @override
  Widget build(BuildContext context) {
    final data = preview.counts!;
    final b = preview.book;
    Widget caption(String value) =>
        fitText(value, type(13.5, color: context.secondary));
    Widget stat(String label, int amount) => Expanded(
      child: Column(
        children: [
          fitText('$amount', type(20, weight: strong, color: context.text)),
          const SizedBox(height: 3),
          caption(label),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(13, 12, 13, 11),
          decoration: BoxDecoration(
            color: mix(
              context.surface,
              context.text,
              context.dark ? .09 : .044,
            ),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Flexible(
                    child: fitText(
                      '存根 v4',
                      type(14, weight: strong, color: context.text),
                    ),
                  ),
                  const Spacer(),
                  Flexible(
                    flex: 2,
                    child: fitText(
                      '${b.records.length} 笔流水',
                      type(14, weight: strong, color: context.link),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  stat('支出', data.expense),
                  stat('收入', data.income),
                  stat('转账', data.transfers),
                ],
              ),
              const SizedBox(height: 10),
              Divider(height: 1, color: context.text.withValues(alpha: .10)),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: caption('账户  ${data.methods}')),
                  Expanded(child: caption('往来  ${data.debts}')),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(child: caption('账单  ${b.plans.length}')),
                  Expanded(child: caption('模板  ${b.templates.length}')),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        for (final text in preview.notices)
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 7, right: 8),
                  child: Icon(
                    Icons.circle_rounded,
                    size: 4,
                    color: context.secondary,
                  ),
                ),
                Expanded(
                  child: Text(
                    text,
                    style: type(13.4, height: 1.4, color: context.secondary),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 10),
      ],
    );
  }
}
