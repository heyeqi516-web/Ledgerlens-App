part of 'services.dart';

// Parse only the user’s own words, including an explicit clarification,
// never a model's answer. A successful parse still needs normal review.
const _draftDay =
    r'(?:今天|昨天|前天|[12]\d{3}-\d{2}-\d{2}|(?:[12]\d{3}年)?\d{1,2}月\d{1,2}[日号])';
const _draftSubject = r'([\u4e00-\u9fff]{2,16}?)';
const _draftPrice = r'(\d{1,9}(?:\.\d{1,2})?)(?:元|块钱?)?';
const _datedTarget = '($_draftDay)(?:的)?(?:那笔|这笔)?$_draftSubject';
final _deleteFirst = RegExp(
  '^(?:删除|删掉|移除|删去|删)$_datedTarget'
  r'(?:这笔|那笔)?(?:记录|账单)?$',
);
final _deleteLast = RegExp(
  '^(?:把|将)$_datedTarget'
  r'(?:这笔|那笔)?(?:记录|账单)?(?:删除|删掉|移除)$',
);
final _changePrice = RegExp(
  '^(?:把|将)?$_datedTarget(?:的?金额)?(?:改成|改为|调整为)$_draftPrice'
  r'$',
);
final _recordOne = RegExp(
  '^(?:记一笔|记个|补记一笔|添加一笔|新增一笔)(?:($_draftDay)的?)?'
  '$_draftSubject$_draftPrice'
  r'$',
);

// Do not mistake a qualifier for part of a merchant name. More involved
// instructions need clarification instead of silently dropping details.
final _qualifiedSubject = RegExp(
  '[不别没否吗么呢]|如何|可以|请问|帮我|如果|假如|还是|要是|取消|撤销|'
  '[和与或及每各都几多少约]|还有|再加|全部|所有|分别|左右|大概|大致|批量|合计|总共|'
  '[昨今明前后每]天|[周月年]|昨日|今日|近日|昨晚|今早|今晚|最近|之前|以后|星期|刚才|上午|下午|晚上|早上|'
  '再记|[改删笔借]|[这那][条次家个]|收支|转账|还款|贷款|垫付|报销|退款|退回|定期|计划|'
  '预算|订阅|账单|记录|金额|账户|信用卡|银行卡|现金|微信|支付宝|[币元块]|美金|英镑|美刀|'
  '其他|其它|消费|支出|收入|'
  '[零〇一二两三四五六七八九十百千万]',
);

ChatProposal? localChangeDraft(String question, LedgerBook book) {
  final text = question.trim();
  if (book.base != 'CNY' ||
      text.isEmpty ||
      text.length > 80 ||
      RegExp(r'[\r\n]|\d\s+\d').hasMatch(text)) {
    return null;
  }
  final command = text
      .replaceAll(RegExp(r'[ \t\u3000]'), '')
      .replaceFirst(RegExp(r'^请?(?:帮我|给我)?'), '')
      .replaceFirst(RegExp(r'[！!。]$'), '');
  final add = _recordOne.firstMatch(command);
  final edit = _changePrice.firstMatch(command);
  final hit =
      add ??
      edit ??
      _deleteFirst.firstMatch(command) ??
      _deleteLast.firstMatch(command);
  if (hit == null) return null;
  final title = hit[2]!;
  if (_qualifiedSubject.hasMatch(title)) return null;
  final date = book.questionPeriodIfValid(hit[1] ?? '今天');
  if (date == null || date.length != 1 || date.end > 0) return null;
  final day = stamp(dateAt(date.start));
  final request = <String, dynamic>{
    'tool': 'prepare',
    'period': {'start': day, 'end': day},
  };
  try {
    if (add != null) {
      final amount = add[3]!;
      final draft = IntakeDraft.parse(book, '$title$amount元');
      if (draft.amount != parseAmount(amount) ||
          IntakeDraft.hints.keys.where(title.contains).length > 1 ||
          draft.account != null ||
          draft.clock != null ||
          draft.day != 0 ||
          draft.title.isEmpty ||
          draft.title != title &&
              !(draft.recognizedShop && draft.title.contains(title))) {
        return null;
      }
      final proposal = ChatProposal.parse({
        ...request,
        'op': 'add',
        'title': title,
        'amount': amount,
        'flow': draft.income ? 'income' : 'expense',
        if (draft.category != null) 'category': draft.category!.id,
      }, book);
      proposal.preview(book);
      return proposal;
    }

    final proposal = ChatProposal.parse({
      ...request,
      'op': edit != null ? 'edit' : 'delete',
      'match': title,
      if (edit != null) 'amount': edit[3],
    }, book);
    // Search only the indicated day. Do not let a currency filter turn
    // two plausible candidates into an apparently unique transaction.
    final posted = book.postedOn(date.start);
    final index = SpendingIndex(posted);
    final matches = proposal.matches(book, index);
    if (matches.length != 1 || matches.single.unit != 'CNY') return null;
    // An ineligible namesake (such as a refunded purchase) still makes
    // the user's target ambiguous, even though it cannot be selected.
    if (posted.any(
      (e) =>
          e != matches.single &&
          (e.title.contains(title) ||
              book.labelOf(e).contains(title) ||
              book.rootLabel(e).contains(title) ||
              e.subtype.contains(title)),
    )) {
      return null;
    }
    if (edit != null &&
        proposal.preview(book, original: matches.single).raw ==
            matches.single.raw) {
      return null;
    }
    return proposal;
  } on FormatException {
    return null;
  } on ServiceFailure {
    return null;
  }
}
