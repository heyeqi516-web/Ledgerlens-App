part of 'main.dart';

extension _ChatExecution on _AssistantState {
  // Neither a chat reply nor a selected match is an approval. Bind every
  // surface and the final write to the active session and the same receipt.
  Future<T?> _reviewSheet<T>(
    _ChatChange job,
    Widget Function(BuildContext, void Function(T)) content,
  ) => owner.serviceSheet<T>(
    (_) => owner.watchLedger((ctx) {
      if (!job.valid(this)) {
        return _Button(
          owner.hidden ? '金额已隐藏' : '请重新查询',
          () => Navigator.pop(ctx),
          fill: true,
        );
      }
      return content(ctx, (result) {
        if (ModalRoute.isCurrentOf(ctx) == true && job.valid(this)) {
          Navigator.pop(ctx, result);
        }
      });
    }),
  );

  Future<Entry?> chooseOriginal(_ChatChange job) =>
      _reviewSheet<Entry>(job, (ctx, select) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            owner.serviceTitle(ctx.english ? 'Choose a transaction' : '选择一笔'),
            for (final e in job.choices)
              _ChoiceItem(
                '${e.title}  ${e.amount(false)}',
                job.details(e),
                false,
                () => select(e),
                key: Key('chat-original-${e.id}'),
              ),
          ],
        );
      });

  Future<bool?> _confirmDelete(_ChatChange job, Entry e) =>
      _reviewSheet<bool>(job, (ctx, confirm) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              owner.serviceTitle(
                ctx.english ? 'Delete this transaction?' : '删除这笔记录？',
              ),
              Text(
                '${e.title}  ${e.amount(false)}',
                style: type(18, weight: strong),
              ),
              const SizedBox(height: 6),
              Text(job.details(e), style: type(14, color: ctx.secondary)),
              if (e.note.isNotEmpty)
                Text(e.note, style: type(14, color: ctx.secondary)),
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: _Button(
                      ctx.uiLabel('保留'),
                      () => confirm(false),
                      fill: true,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _Button(
                      ctx.english ? 'Delete' : '删除',
                      () => confirm(true),
                      key: const Key('chat-confirm-delete'),
                      fill: true,
                      primary: true,
                      danger: true,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      });

  void _deleteReviewed(Json item, _ChatChange job, Entry row) {
    final host = owner, source = job.book;
    late Entries removed;
    host.change(() {
      removed = source.withdraw(row);
      if (removed.isEmpty) return;
      job.available = false;
      proposals[item] = null;
      // The archive shares this in-memory row. Update it in the same save
      // as the ledger, including on undo after leaving the conversation.
      item['reply'] = '已删除 · ${row.title} · ${row.amount(false)}';
      item['count'] = 0;
      item.remove('evidence');
    });
    if (removed.isEmpty) {
      host.notice('记录已变化，请重新查询');
      return;
    }
    refreshReceipt();
    followChat();
    host.tick();
    host.notice(
      '记录已删除',
      undo: () {
        if (!host.mounted || !identical(host.book, source)) return;
        var restored = false;
        host.change(() {
          restored = source.reinstate(removed);
          if (!restored) return;
          item['reply'] = '已撤销删除';
          item['count'] = 1;
          item['evidence'] = [row.id];
        });
        if (!restored) {
          host.notice('记录已变化，无法撤销');
        } else if (mounted) {
          refreshReceipt();
        }
      },
    );
  }

  Future<void> reviewChange(Json item, _ChatChange job) async {
    bool current() =>
        job.valid(this) &&
        identical(proposals[item], job) &&
        threadHistory.contains(item);
    if (busy || switching || reviewing || !current()) return;
    reviewing = true;
    try {
      Entry? before;
      if (!job.intent.add) {
        final selected = job.choices.length == 1
            ? job.choices.single
            : await chooseOriginal(job);
        if (selected == null || !current() || !job.accepts(selected)) return;
        if (job.intent.delete) {
          if (await _confirmDelete(job, selected) == true &&
              current() &&
              job.accepts(selected)) {
            _deleteReviewed(item, job, selected);
          }
          return;
        }
        before = selected;
      }
      final seed = job.intent.preview(book, original: before);
      await owner.edit(
        original: before,
        suggestion: seed,
        source: seed.account,
        date: seed.day,
        canCommit: () => current() && (before == null || job.accepts(before)),
        onUndone: () {
          item['reply'] = job.intent.add ? '已撤销新增' : '已撤销修改';
          item['count'] = 0;
          item.remove('evidence');
          if (mounted) refreshReceipt();
        },
        onPosted: (row) {
          job.available = false;
          if (mounted && identical(book, job.book)) {
            finishProposal(item, row, job.intent.add);
          }
        },
      );
    } on ServiceFailure catch (e) {
      if (mounted) owner.notice(e.message);
    } finally {
      reviewing = false;
    }
  }
}
