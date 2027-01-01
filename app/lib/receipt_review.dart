part of 'main.dart';

extension _CaptureReceipts on _OverviewState {
  Future<bool> scanReceipt({bool shared = false}) async {
    final target = book;
    final saved = await receiptPanel<Entries>(
      (_) => _ReceiptReview(this, shared),
    );
    if (saved == null || !mounted || !identical(book, target)) return false;
    final en = context.english;
    notice(
      en ? 'Added ${saved.length}' : '已记入 ${saved.length} 笔',
      undo: () {
        if (!mounted || !identical(target, book)) return;
        var undone = false;
        change(() => undone = target.undoReceipts(saved));
        if (!undone) {
          notice(en ? 'Entries changed. Unable to undo.' : '流水已变动，无法撤销');
        }
      },
    );
    return true;
  }
}

class _ScanRow {
  _ScanRow(this.image, this.scan, this.entry, [this.snippet = '']);
  final String snippet;
  Object? organizedFor;
  final int image;
  final ReceiptScan? scan;
  Entry entry;
  bool corrected = false, selected = false, similar = false, touched = false;

  bool get needsReview =>
      !corrected &&
      (scan == null ||
          entry.raw <= 0 ||
          !scan!.hasDate ||
          !scan!.hasTime ||
          scan!.uncertainFlow ||
          scan!.inferredYear ||
          scan!.warning != null ||
          scan!.draft.title.isEmpty ||
          entry.title.isEmpty);
  String? issue(bool en) {
    if (corrected) return null;
    final read = scan;
    if (read == null) {
      return en ? 'Could not read · Enter manually' : '未识别 · 手动补录';
    }
    final gaps = [
      if (entry.raw <= 0) en ? 'amount' : '金额',
      if (!read.hasDate) en ? 'date' : '日期',
      if (!read.hasTime) en ? 'time' : '时间',
      if (entry.title.isEmpty) en ? 'merchant' : '商家',
    ];
    final notes = [
      if (gaps.isNotEmpty)
        en ? 'Missing ${gaps.join(", ")}' : '缺${gaps.join("、")}',
      if (read.draft.title.isEmpty && entry.title.isNotEmpty)
        en ? 'Check merchant' : '核对商家',
      if (read.inferredYear) en ? 'Check year' : '核对年份',
      if (read.uncertainFlow || read.warning != null)
        en ? 'Check details' : read.warning ?? '核对收支',
    ];
    return notes.isEmpty ? null : notes.join(' · ');
  }
}

class _ReceiptReview extends StatefulWidget {
  const _ReceiptReview(this.owner, this.shared);
  final _OverviewState owner;
  final bool shared;
  @override
  State<_ReceiptReview> createState() => _ReceiptReviewState();
}

class _ReceiptReviewState extends State<_ReceiptReview> {
  _OverviewState get host => widget.owner;
  late final ledger = host.book;
  late final epoch = host.privacyEpoch.value;
  final rows = <_ScanRow>[];
  int images = 0;
  bool reading = false, busy = false, organizing = false;
  int generation = 0;
  bool pendingOnline = false, external = false;
  bool get local => host.localReceiptSemantics;
  bool get online => host.online.canCleanReceipt;
  String? error;
  bool get current =>
      mounted &&
      host.mounted &&
      identical(ledger, host.book) &&
      host.privacyEpoch.value == epoch &&
      !host.hidden;
  bool get en => context.english;
  bool get ready => current && ModalRoute.of(context)?.isCurrent == true;

  @override
  void initState() {
    super.initState();
    if (widget.shared) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (ready) read(shared: true);
      });
    }
  }

  @override
  void dispose() {
    if (reading) unawaited(cancel());
    super.dispose();
  }

  Future<void> cancel() async {
    try {
      await device.invokeMethod<void>('cancelReceipts');
    } on Exception {
      // A detached activity also drops any outstanding results.
    }
  }

  Entry seed(IntakeDraft? input) {
    final income = input?.income == true;
    final options = _receiptCategories(ledger, income);
    final suggested = input?.category;
    final cat =
        (suggested != null &&
                suggested.income == income &&
                PostingEdits(ledger).visible(suggested)
            ? suggested
            : null) ??
        options.where((c) => c.id == (income ? 'cash' : 'misc')).firstOrNull ??
        options.firstOrNull;
    final account = input?.account ?? '';
    return Entry(
      input?.day ?? 0,
      input?.clock ?? clockTime(),
      input?.title ?? '',
      input?.amount ?? 0,
      cat?.icon ?? Kind.market,
      categoryId: cat?.id ?? '',
      subtype: cat?.name ?? '',
      flow: income ? Flow.income : Flow.expense,
      account: PaymentReceipt.usable(ledger.card(account)) ? account : '',
    );
  }

  Future<void> configure() async {
    if (!ready || busy || reading) return;
    final previous = host.prefs['receiptCleanup'];
    ++generation;
    setState(() => organizing = false);
    await host.receiptSettings();
    if (!ready) return;
    final changed = previous != host.prefs['receiptCleanup'];
    setState(() {
      if (!changed) return;
      error = null;
      pendingOnline = false;
      for (final row in rows) {
        if (!row.touched) {
          row.organizedFor = null;
          row.entry = seed(row.scan?.draft);
        }
      }
      flagMatches();
    });
    if (changed) await organize();
  }

  Future<void> organize() async {
    if (!ready || busy || (!local && !online)) return;
    final stamp = host.prefs['receiptCleanup'];
    final pending = [
      for (final row in rows)
        if (!row.touched &&
            row.organizedFor != stamp &&
            row.scan != null &&
            row.snippet.isNotEmpty)
          row,
    ];
    if (pending.isEmpty) return;
    // An external intent may open a preview, never initiate a network request.
    if (online && external) {
      setState(() => pendingOnline = true);
      return;
    }
    final epoch = ++generation;
    bool permitted() =>
        ready &&
        !busy &&
        generation == epoch &&
        host.prefs['receiptCleanup'] == stamp &&
        (local || online);
    setState(() {
      organizing = true;
      error = null;
    });
    try {
      final result = await host.cleanReceipts(
        [for (final row in pending) row.snippet],
        [for (final row in pending) row.scan!],
        permitted: permitted,
      );
      if (!permitted()) return;
      if (result == null || result.length != pending.length) {
        error = en ? 'Using on-device results' : '整理未完成，已保留本机识别结果';
        return;
      }
      for (final (i, row) in pending.indexed) {
        if (row.touched) continue;
        row.organizedFor = stamp;
        final suggestion = result[i].draft;
        final original = row.scan!.draft;
        if (suggestion.title == original.title &&
            suggestion.category == original.category) {
          continue;
        }
        // Use only a title/category from this row. No model may write or
        // change an amount, direction, date, currency, payment source or time.
        final update = row.scan!.withTitle(
          ledger,
          suggestion.title,
          category: suggestion.category,
        );
        final proposal = seed(update.draft);
        row.entry = row.entry.copy(
          title: proposal.title,
          categoryId: proposal.categoryId,
          subtype: proposal.subtype,
          kind: proposal.kind,
        );
      }
      flagMatches();
    } on Exception {
      if (permitted()) error = en ? 'Using on-device results' : '已保留本机识别结果';
    } finally {
      if (mounted && epoch == generation) setState(() => organizing = false);
    }
  }

  Future<void> read({bool shared = false}) async {
    if (reading || busy || !ready) return;
    setState(() {
      ++generation;
      organizing = false;
      reading = true;
      error = null;
    });
    try {
      final results = await device.invokeListMethod<String>(
        shared ? 'readReceipts' : 'pickReceipts',
      );
      if (!ready || results == null || results.isEmpty) return;
      if (results.length > 12) throw PlatformException(code: 'receipt-limit');
      final incoming = <_ScanRow>[];
      for (final (i, text) in results.indexed) {
        if (!ready) return;
        final number = images + i + 1;
        final scans = ReceiptScan.blocks(ledger, text).toList();
        if (scans.isEmpty) {
          incoming.add(_ScanRow(number, null, seed(null)));
        } else {
          for (final hit in scans) {
            incoming.add(
              _ScanRow(
                number,
                hit.scan,
                seed(hit.scan.draft),
                ReceiptCleanup.shortList(hit.text),
              ),
            );
          }
        }
        // Yield between images. Only the extracted fields survive this call.
        if (results.length > 1) await WidgetsBinding.instance.endOfFrame;
      }
      if (!ready) return;
      images += results.length;
      rows.addAll(incoming);
      flagMatches();
      external = external || shared;
      unawaited(organize());
    } on Exception catch (e) {
      if (ready) {
        error = e is PlatformException && e.code == 'receipt-limit'
            ? (en ? 'Choose up to 12 images' : '一次最多选择 12 张')
            : (en ? 'Could not read the images. Try again.' : '图片读取失败，请重新选择');
      }
    } finally {
      if (mounted) setState(() => reading = false);
    }
  }

  // Selection is always explicit, even for a single high-confidence receipt.
  void flagMatches() {
    final seen = <(int, int, Flow, String), Entries>{};
    for (final row in rows) {
      final e = row.entry;
      if (e.raw <= 0) {
        row.similar = false;
        continue;
      }
      final bucket = seen[(e.day, e.raw, e.flow, e.unit)] ??= [];
      final match = ReceiptMatch.find(
        ledger,
        e,
        cautious: true,
        candidates: bucket,
      );
      row.similar =
          match != null || ReceiptMatch.find(ledger, e, cautious: true) != null;
      bucket.add(e);
    }
  }

  Future<void> correct(_ScanRow row) async {
    if (!ready || busy || reading) return;
    if (row.entry.categoryId.isEmpty) {
      setState(() => error = en ? 'Add a category first' : '请先添加分类');
      return;
    }
    row.touched = true;
    final e = row.entry;
    await host.edit(
      suggestion: e,
      date: e.day,
      source: e.account,
      captureTime: e.time,
      recognition: row.corrected ? null : row.scan?.draft,
      canCommit: () => current,
      onStaged: (entry) {
        if (!current) return;
        setState(() {
          error = null;
          row.entry = entry;
          row.corrected = true;
          row.selected = true;
          flagMatches();
        });
      },
    );
  }

  Future<void> save() async {
    if (!ready || busy || reading) return;
    final selected = rows.where((r) => r.selected && !r.needsReview).toList();
    if (selected.isEmpty) return;
    setState(() {
      ++generation;
      organizing = false;
      busy = true;
      error = null;
    });
    final revision = ledger.revision;
    final accepted = <Entry>[];
    try {
      for (final row in selected) {
        final e = row.entry;
        final match =
            ReceiptMatch.find(ledger, e, cautious: true) ??
            ReceiptMatch.find(ledger, e, cautious: true, candidates: accepted);
        if (match != null) {
          final keep = await host.reviewMatch(e, match);
          if (!ready || keep == null) return;
          if (ledger.revision != revision) {
            throw const FormatException('账本已更新，请重新核对');
          }
          if (!keep) {
            row.selected = false;
            continue;
          }
        }
        accepted.add(e);
      }
      if (!ready || accepted.isEmpty) return;
      late Entries saved;
      Future<bool>? write;
      host.change(
        () => saved = ledger.postReceipts(accepted),
        onSave: (future) => write = future,
      );
      final ok = await write ?? true;
      if (!ok && host.widget.library?.failedStage != WriteStage.backup) {
        var rolledBack = false;
        if (host.mounted && identical(host.book, ledger)) {
          host.change(() => rolledBack = ledger.undoReceipts(saved));
        }
        if (rolledBack) {
          if (current) error = en ? 'Save failed. Try again.' : '未能保存，请重试';
          return;
        }
        // Never resubmit unverified rows after a concurrent change.
        if (mounted) Navigator.pop(context);
        return;
      }
      if (mounted) Navigator.pop(context, saved);
    } on FormatException catch (e) {
      if (mounted) error = en ? 'Check the selected entries' : e.message;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!current) {
      return Padding(
        padding: const EdgeInsets.all(22),
        child: _Button(
          host.hidden
              ? (en ? 'Amounts hidden' : '金额已隐藏')
              : (en ? 'Open again' : '请重新打开'),
          () => Navigator.pop(context),
          fill: true,
        ),
      );
    }
    final compact =
        MediaQuery.sizeOf(context).width < 355 ||
        MediaQuery.textScalerOf(context).scale(14) > 17;
    final count = rows.where((r) => r.selected).length;
    final reviewing = rows.isNotEmpty;
    return PopScope(
      canPop: !busy,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const _ReceiptGrip(),
          Padding(
            padding: const EdgeInsets.fromLTRB(21, 0, 11, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    [
                      context.uiLabel(reviewing ? '核对账单' : '图片识别'),
                      if (ledger.demo) en ? 'Sample' : '示例',
                    ].join(' · '),
                    style: type(22, weight: strong),
                  ),
                ),
                if (!reading && !busy && reviewing)
                  IconButton(
                    key: const Key('receipt-mode-edit'),
                    tooltip: context.uiLabel('图片整理'),
                    onPressed: configure,
                    icon: Icon(Icons.tune_rounded, color: context.secondary),
                  ),
                if (reviewing && !busy && !reading)
                  IconButton(
                    key: const Key('receipt-more'),
                    tooltip: en ? 'Add images' : '继续添加',
                    icon: Icon(
                      Icons.add_photo_alternate_outlined,
                      color: context.link,
                    ),
                    onPressed: read,
                  ),
                IconButton(
                  tooltip: context.uiLabel('关闭'),
                  key: const Key('receipt-close'),
                  icon: Icon(Icons.close_rounded, color: context.secondary),
                  onPressed: busy ? null : () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          if (reading)
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 32, 22, 52),
              child: Column(
                children: [
                  LinearProgressIndicator(
                    color: context.link,
                    backgroundColor: context.link.withValues(alpha: .1),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    en ? 'Reading on device' : '本机识别中',
                    style: type(16, color: context.secondary),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(context.uiLabel('取消')),
                  ),
                ],
              ),
            )
          else if (reviewing) ...[
            if (organizing)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 5,
                ),
                child: LinearProgressIndicator(
                  color: context.link,
                  minHeight: 2,
                  backgroundColor: context.link.withValues(alpha: .1),
                  semanticsLabel: en ? 'Organizing receipts' : '正在整理账单',
                ),
              )
            else if (pendingOnline && online)
              TextButton.icon(
                key: const Key('receipt-share-clean'),
                icon: const Icon(LucideIcons.sparkles, size: 17),
                onPressed: busy
                    ? null
                    : () {
                        setState(() {
                          pendingOnline = false;
                          external = false;
                        });
                        unawaited(organize());
                      },
                label: Text(context.uiLabel('在线整理')),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 0, 14, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      en
                          ? '$images images · ${rows.length} items'
                          : '$images 张图 · ${rows.length} 条',
                      style: type(
                        14,
                        color: context.secondary,
                        weight: semibold,
                      ),
                    ),
                  ),
                  if (rows.length > 1 &&
                      rows.any((r) => !r.needsReview && !r.similar))
                    TextButton(
                      key: const Key('receipt-select-ready'),
                      onPressed: busy
                          ? null
                          : () => setState(() {
                              final clear = count > 0;
                              for (final row in rows) {
                                if (row.selected ||
                                    !clear &&
                                        !row.needsReview &&
                                        !row.similar) {
                                  row.touched = true;
                                }
                                row.selected =
                                    !clear && !row.needsReview && !row.similar;
                              }
                            }),
                      child: Text(
                        count > 0
                            ? (en ? 'Clear' : '取消选择')
                            : (en ? 'Select ready' : '选中完整项'),
                        style: type(14, weight: semibold, color: context.link),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView.builder(
                primary: false,
                shrinkWrap: true,
                itemCount: rows.length,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemBuilder: (ctx, i) => tile(rows[i], i),
              ),
            ),
          ] else
            Flexible(
              child: SingleChildScrollView(
                primary: false,
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 20,
                        horizontal: 4,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(22),
                        color: context.link.withValues(
                          alpha: context.dark ? .105 : .055,
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final (icon, name) in [
                            (
                              LucideIcons.list_checks,
                              en
                                  ? 'Bills'
                                  : compact
                                  ? '账单'
                                  : '账单列表',
                            ),
                            (
                              Icons.check_circle_outline_rounded,
                              en
                                  ? 'Payments'
                                  : compact
                                  ? '付款'
                                  : '付款结果',
                            ),
                            (
                              LucideIcons.bell,
                              en
                                  ? 'Alerts'
                                  : compact
                                  ? '通知'
                                  : '支付通知',
                            ),
                          ])
                            Expanded(
                              child: Column(
                                children: [
                                  Icon(icon, color: context.link, size: 27),
                                  const SizedBox(height: 9),
                                  Text(
                                    name,
                                    textAlign: TextAlign.center,
                                    style: type(
                                      14,
                                      color: context.text,
                                      weight: semibold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    InkWell(
                      key: const Key('receipt-mode'),
                      onTap: configure,
                      borderRadius: BorderRadius.circular(14),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Row(
                          children: [
                            Expanded(
                              flex: compact ? 1 : 2,
                              child: Text(
                                compact
                                    ? (en ? 'Up to 12' : '最多 12 张')
                                    : (en
                                          ? 'On device · Up to 12 images'
                                          : '本机识别 · 最多 12 张'),
                                style: type(14, color: context.secondary),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                context.uiLabel(
                                  online ? '在线整理' : host.receiptModeLabel,
                                ),
                                textAlign: TextAlign.end,
                                style: type(
                                  14,
                                  color: context.link,
                                  weight: semibold,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 19,
                              color: context.link,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
              child: Text(error!, style: type(14, color: context.accent)),
            ),
          if (!reading)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
              child: reviewing
                  ? _Button(
                      busy
                          ? (en ? 'Saving…' : '保存中')
                          : count == 0
                          ? (en ? 'Select entries' : '勾选要记入的账单')
                          : (en ? 'Add $count entries' : '确认记入 $count 笔'),
                      count == 0 || busy ? null : save,
                      key: const Key('receipt-save'),
                      primary: true,
                      fill: true,
                    )
                  : _Button(
                      '选择图片',
                      read,
                      icon: Icons.photo_library_outlined,
                      primary: true,
                      fill: true,
                      key: const Key('receipt-pick'),
                    ),
            ),
        ],
      ),
    );
  }

  Widget tile(_ScanRow row, int i) {
    final e = row.entry;
    final issue = row.issue(en);
    final close =
        MediaQuery.sizeOf(context).width < 355 ||
        MediaQuery.textScalerOf(context).scale(14) > 17;
    final title = e.title.isEmpty ? (en ? 'No merchant' : '商家待补充') : e.title;
    final details = [
      if (images > 1) en ? 'Image ${row.image}' : '图 ${row.image}',
      if (row.corrected || row.scan?.hasDate == true) stamp(dateAt(e.day)),
      if (row.corrected || row.scan?.hasTime == true) e.time,
      if (e.subtype.isNotEmpty && e.subtype != e.title)
        context.uiLabel(e.subtype),
      if (row.scan != null || row.corrected)
        e.account.isEmpty
            ? (en ? 'Unlinked' : '无账户')
            : ledger.nameOf(e.account),
    ];
    final warning = [
      if (row.similar) en ? 'Possible duplicate' : '疑似重复',
      ?issue,
    ].join(' · ');
    final amount = Text(
      e.raw <= 0 ? '—' : '${e.income ? "+" : "−"}${cash(e.raw, e.unit)}',
      style: type(
        17,
        weight: strong,
        color: e.income ? context.positive : context.text,
      ),
    );
    return AnimatedContainer(
      duration: Duration(milliseconds: host.reduce ? 0 : 160),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        color: row.selected
            ? context.link.withValues(alpha: context.dark ? .135 : .075)
            : context.text.withValues(alpha: context.dark ? .055 : .035),
      ),
      margin: const EdgeInsets.only(bottom: 7),
      child: Row(
        children: [
          Semantics(
            checked: row.selected,
            label: title,
            child: IconButton(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              key: Key('receipt-check-$i'),
              tooltip: row.needsReview
                  ? (en ? 'Review details' : '补全信息')
                  : (en ? 'Select' : '选择'),
              onPressed: busy
                  ? null
                  : () => row.needsReview
                        ? correct(row)
                        : setState(() {
                            row.touched = true;
                            row.selected = !row.selected;
                          }),
              icon: Icon(
                row.selected
                    ? Icons.check_circle_rounded
                    : row.needsReview
                    ? Icons.edit_note_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: row.selected ? context.link : context.secondary,
                size: 24,
              ),
            ),
          ),
          Expanded(
            child: Semantics(
              button: true,
              child: GestureDetector(
                key: Key('receipt-edit-$i'),
                behavior: HitTestBehavior.opaque,
                onTap: busy ? null : () => correct(row),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 14, 12, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (!close && row.scan != null) ...[
                            _EntryIcon(ledger, e, size: 27),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: type(
                                16,
                                weight: semibold,
                                color: context.text,
                              ),
                            ),
                          ),
                          if (!close) ...[
                            const SizedBox(width: 6),
                            Expanded(
                              child: FittedBox(
                                alignment: Alignment.centerRight,
                                fit: BoxFit.scaleDown,
                                child: amount,
                              ),
                            ),
                          ],
                          const SizedBox(width: 2),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 17,
                            color: context.secondary,
                          ),
                        ],
                      ),
                      if (close)
                        FittedBox(fit: BoxFit.scaleDown, child: amount),
                      if (details.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 5),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 2,
                            children: [
                              for (final detail in details)
                                Text(
                                  detail,
                                  style: type(13, color: context.secondary),
                                ),
                            ],
                          ),
                        ),
                      if (warning.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            warning,
                            style: type(
                              13,
                              weight: semibold,
                              color: context.dark
                                  ? const Color(0xffffbd70)
                                  : const Color(0xff965207),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
