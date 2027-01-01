import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/period.dart';
import 'package:ledger/services.dart';

import 'book_test.dart' show basic, item;

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));

  test('单笔改删只提案，对应指定日期、标题关键词和子分类', () {
    final book = basic();
    book.categories.add(Category('early', '早餐', Kind.food, parent: 'food'));
    final target = book.add(
      item(1230, day: -1).copy(title: '北门包子铺', categoryId: 'early'),
    );
    book.add(item(2200).copy(title: '早餐'));
    final index = SpendingIndex(book.all);
    final balance = book.balance('a'), revision = book.revision;
    for (final q in [
      '删除昨天早餐',
      '请帮我删掉昨天的那笔早餐',
      '把昨天包子铺删掉',
      '删除 12月28日 的早餐记录。',
    ]) {
      final review = localChangeDraft(q, book);
      expect(review?.delete, isTrue, reason: q);
      expect(review!.matches(book, index), [target]);
    }
    for (final q in [
      '把昨天早餐改成18元',
      '请把昨天的早餐金额改为18.00块',
      '把 2026-12-28 的包子铺调整为 18',
    ]) {
      final review = localChangeDraft(q, book);
      expect(review, isNotNull, reason: q);
      expect((review!.add, review.delete), (false, false));
      expect(review.matches(book, index), [target]);
      expect(review.preview(book, original: target).raw, 1800);
    }
    expect(book.balance('a'), balance);
    expect(book.revision, revision);
    expect(book.records[target.id], same(target));
  });

  test('新增只生成核对草稿，缺省今天，金额按分，保留明确日期', () {
    final b = basic();
    final rev = b.revision;
    for (final (q, wantedDay, raw) in [
      ('记一笔午餐16元', 0, 1600),
      ('请帮我记一笔 午餐 16.5 元', 0, 1650),
      ('新增一笔昨天午餐16元', -1, 1600),
      ('补记一笔前天的午餐16.02块钱', -2, 1602),
    ]) {
      final proposal = localChangeDraft(q, b);
      expect(proposal?.add, isTrue, reason: q);
      final draft = proposal!.preview(b);
      expect(
        (draft.day, draft.title, draft.raw, draft.income),
        (wantedDay, '午餐', raw, false),
      );
      expect(draft.categoryId, 'food');
    }
    final pay = localChangeDraft('记一笔工资3200元', b);
    expect(pay?.preview(b).income, isTrue);
    expect(b.records, isEmpty);
    expect(b.draft, isNull);
    expect(b.revision, rev);
  });

  test('不把提问、否定、多个动作、模糊条件或外币推断成收支', () {
    final b = basic();
    final row = b.add(item(1230, day: -1).copy(title: '早餐'));
    for (final question in [
      '如何删除昨天早餐',
      '你能删除昨天早餐吗',
      '不删除昨天早餐',
      '别把昨天早餐删掉',
      '删除昨天早餐？',
      '删除昨天早餐好吗',
      '能否帮我把昨天早餐改成18元',
      '记一笔午餐16元吗',
      '如果我想记一笔午餐16元',
      '记一笔午餐16元？',
      '删除昨天早餐然后记一笔午餐16元',
      '把昨天早餐改成18元或19元',
      '记一笔早餐和午餐18元',
      '记一笔早餐午餐18元',
      '记一笔午餐16元\n记一笔晚餐32元',
      '把昨天早餐和午餐改成18元',
      '删除本周早餐',
      '删除昨天所有早餐',
      '删除昨天到今天早餐',
      '删除昨天早餐中的第二笔',
      '删除早餐',
      '删除昨天',
      '删除2026-02-30早餐',
      '把早餐改为18元',
      '把昨天早餐改成0元',
      '把昨天早餐改成12.30元',
      '记一笔明天的午餐16元',
      '记一笔午餐1 6元',
      '记一笔午餐16.111元',
      '记一笔16元',
      '记一笔午餐约16元',
      '记一笔午餐16美元',
      '记一笔午餐JPY16',
      '记一笔午餐16元折合2美元',
      '把昨天早餐改为18美元',
      '记一笔微信午餐16元',
      '记一笔转账16元',
      '记一笔退款16元',
      '记一笔午餐订阅16元',
    ]) {
      expect(localChangeDraft(question, b), isNull, reason: question);
    }
    expect(b.records.values.single, same(row));
  });

  test('重名、无匹配、退款及非本币账本保持只读', () {
    final b = basic();
    ChatProposal? remove() => localChangeDraft('删除昨天早餐', b);
    expect(remove(), isNull);
    final first = b.add(item(1000, day: -1).copy(title: '早餐铺'));
    expect(remove()?.delete, isTrue);
    final second = b.add(item(1500, day: -1).copy(title: '早餐摊'));
    expect(remove(), isNull);
    expect(localChangeDraft('把昨天早餐改为18元', b), isNull);
    b.withdraw(second);
    final foreign = b.add(
      const Entry(
        -1,
        '10:00',
        '早餐',
        1400,
        Kind.food,
        account: '',
        unit: 'USD',
        nativeAmount: 200,
      ),
    );
    expect(remove(), isNull);
    b.withdraw(foreign);
    b.refund(first, 200, day: 0, time: '13:15', account: first.account);
    expect(remove(), isNull);
    expect(localChangeDraft('把昨天早餐改为18元', b), isNull);
    b.add(item(1200, day: -1).copy(title: '早餐'));
    expect(remove(), isNull);
    b.base = 'USD';
    expect(localChangeDraft('记一笔午餐16元', b), isNull);
  });
}
