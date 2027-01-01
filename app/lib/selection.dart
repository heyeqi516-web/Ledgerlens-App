part of 'main.dart';

extension _Selection on _OverviewState {
  Future<void> editSelection(Entries rows) async {
    final source = book, editor = PostingEdits(book), version = book.revision;
    final eligible = rows.where(editor.eligible).toList();
    if (eligible.isEmpty) {
      notice('没有可批量编辑的普通流水');
      return;
    }
    final picked = <Entry>{};
    final changes = await receiptPanel<List<ReviewRow>>(
      (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => watchPrivacy((ctx) {
          final income = picked.firstOrNull?.income ?? false;
          void select(Entry row) {
            if (picked.isNotEmpty && row.income != income) {
              notice('请分别选择支出和收入');
              return;
            }
            tick();
            refresh(() {
              if (!picked.remove(row)) picked.add(row);
            });
          }

          Future<void> preview({bool? exclude}) async {
            if (picked.isEmpty || hidden) return;
            String? category;
            if (exclude == null) {
              category = await pickPostingCategory('', income: income);
              if (category == null || !ctx.mounted) return;
            }
            if (source != book || source.revision != version) {
              notice('账本已更新，请重新选择');
              return;
            }
            try {
              final edits = editor.preview(
                picked,
                categoryId: category,
                exclude: exclude,
              );
              if (edits.isEmpty) {
                notice('所选流水已经是这个设置');
                return;
              }
              final action = category != null
                  ? '改为「${book.category(category)!.name}」'
                  : exclude == true
                  ? '排除预算'
                  : '计入预算';
              final range = budgetSpan;
              final before = book.postedTotal(
                book.budgetRows(range, candidates: edits.map((r) => r.before)),
              );
              final after = book.postedTotal(
                book.budgetRows(range, candidates: edits.map((r) => r.after)),
              );
              final impact = after - before;
              final ok = await archiveConfirm(
                '$action · ${edits.length} 笔',
                impact == 0
                    ? '账户余额不变'
                    : '本期预算占用${impact > 0 ? "增加" : "减少"} ${book.displayUnits(impact.abs())}',
                '确认修改',
              );
              if (ok && ctx.mounted && !hidden) Navigator.pop(ctx, edits);
            } on FormatException catch (e) {
              notice(e.message);
            }
          }

          return SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const _ReceiptGrip(dismissible: true),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          picked.isEmpty ? '选择流水' : '已选 ${picked.length} 笔',
                          style: type(19, weight: strong),
                        ),
                      ),
                      TextButton(
                        onPressed: () => refresh(() => picked.clear()),
                        child: const Text('清空'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('取消'),
                      ),
                    ],
                  ),
                ),
                if (eligible.length < rows.length)
                  Text(
                    '已略过 ${rows.length - eligible.length} 笔关联或特殊流水',
                    style: type(13, color: ctx.secondary),
                  ),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: eligible.length,
                    itemBuilder: (ctx, i) {
                      final e = eligible[i];
                      return ListTile(
                        key: Key('select-${e.id}'),
                        onTap: () => select(e),
                        leading: Icon(
                          picked.contains(e)
                              ? Icons.check_circle_rounded
                              : Icons.circle_outlined,
                          color: picked.contains(e) ? ctx.link : ctx.secondary,
                        ),
                        title: Text(
                          e.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${shortDate(dateAt(e.day))}  ·  ${book.labelOf(e)}',
                        ),
                        trailing: Text(
                          e.amount(hidden),
                          style: type(14, weight: semibold),
                        ),
                      );
                    },
                  ),
                ),
                if (picked.isNotEmpty && !hidden)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      children: [
                        TextButton(
                          onPressed: () => preview(),
                          child: const Text('改分类'),
                        ),
                        if (!income) ...[
                          TextButton(
                            onPressed: () => preview(exclude: true),
                            child: const Text('排除预算'),
                          ),
                          TextButton(
                            onPressed: () => preview(exclude: false),
                            child: const Text('计入预算'),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          );
        }),
      ),
    );
    if (!mounted || source != book || changes == null || hidden) return;
    try {
      change(() => editor.commit(changes, version));
      final committed = book.revision;
      tell(
        '已修改 ${changes.length} 笔',
        action: () {
          if (!mounted || source != book) return;
          if (source.revision != committed) {
            notice('账本已变化，无法撤销');
            return;
          }
          change(
            () => editor.commit([
              for (final r in changes) (before: r.after, after: r.before),
            ], committed),
          );
        },
      );
    } on FormatException catch (e) {
      notice(e.message);
    }
  }
}
