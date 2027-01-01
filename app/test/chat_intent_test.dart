import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/services.dart';

void main() {
  void expectIntent(String q, String? op, {bool ability = false}) {
    expect(requestedPost(q), op, reason: q);
    expect(asksToPost(q), op != null, reason: q);
    expect(explicitPost(q), op != null, reason: q);
    expect(asksToDelete(q), op == 'delete', reason: q);
    expect(asksAboutChanges(q), ability, reason: q);
    expect(needsAgent(q), op != null, reason: q);
  }

  test('polite requests can refer to the last reviewed receipt', () {
    for (final q in [
      '那你可以帮我删掉早餐吗',
      '你可以帮我删掉早餐吗',
      '你可以帮我删掉吗',
      '你帮我删一下，谢谢',
      '帮我删掉',
      '帮我删了早餐那笔',
      '助手，帮我把第2笔删掉',
      '把早餐那笔删了',
      '你可以帮我删除这笔吗',
      '删除昨天早餐',
      '请帮我删掉昨天的那笔早餐',
      '把昨天包子铺删掉',
      '删除 12月28日 的早餐记录。',
      'Can you delete this transaction?',
    ]) {
      expectIntent(q, 'delete');
    }
    for (final q in [
      '帮我把这笔改成18元',
      '帮我调整为20元',
      '早饭改成18块',
      '那把午餐改成25呢',
      '把药店那笔改成18.50元',
      '昨天早餐调整为18元',
      '帮我把昨天早餐的金额调为20元',
      '重新编辑昨天早餐',
      '把上一条的金额设为30元',
      '把 2026-12-28 的包子铺调整为 18',
      '把今天研讨会茶点改成19.20元，不计入预算',
      '把这笔排除预算',
      '把这笔的类别改成餐饮',
      'Change yesterday’s breakfast to 15',
    ]) {
      expectIntent(q, 'edit');
    }
    for (final q in [
      '添加一笔午餐16元',
      '记一笔研讨会茶点16.50元，餐饮',
      '给我记午餐16元',
      '请帮我记一笔 午餐 16.5 元',
      '补记一笔昨天的午餐18元，不计预算',
      '新增一笔账',
      '再记一笔早餐16元',
      'Record lunch for 20',
    ]) {
      expectIntent(q, 'add');
    }
  });

  test('capability questions provide guidance without a write tool', () {
    for (final q in [
      '你能删除账单吗',
      '你可以修改账单吗？',
      '能不能编辑记录',
      '你支持记账吗',
      '你有删除权限吗',
      'Can you edit transactions?',
    ]) {
      expectIntent(q, null, ability: true);
    }
  });

  test(
    'negations, instructions, analysis and mixed actions stay read-only',
    () {
      for (final q in [
        '怎么删除昨天早餐',
        '如何编辑这笔',
        '我不想删除昨天早餐',
        '别把昨天早餐删了',
        '你别把昨天早餐改为18元',
        '我没让你删除昨天早餐',
        '请不要删除昨天早餐',
        '不许删这笔',
        '撤销刚才的删除',
        '如果把早餐改成18元，会超预算吗',
        '为什么我的账单被删除了',
        '昨天删除了几笔',
        '上周支出增加了多少',
        '换成25号',
        '那换成上个月呢？',
        '把本周支出改成折线图',
        '帮我换成明细',
        '删除昨天早餐然后记一笔午餐16元',
        '删除所有早餐记录',
        '帮我批量修改昨天的账单',
        '删除早餐和午餐两笔',
        '记一笔早餐16元，记一笔午餐32元',
        '删除今天早餐再删除昨天早餐',
        '查一下已删除的账单',
        "Don't delete yesterday's lunch",
        'How can you edit an entry?',
      ]) {
        expectIntent(q, null);
      }
      expect(needsAgent('帮我分析本月支出'), isTrue);
    },
  );

  test('settings, configuration and unsupported changes are not postings', () {
    for (final q in [
      '帮我删除账户',
      '删掉账本',
      '你可以删除聊天记录吗',
      '帮我删掉这个文件',
      '帮我删除图标缓存',
      '把主题改成暗色',
      '帮我把默认语言改成英文',
      '帮我把月预算调为20元',
      '帮我添加一个分类',
      '改一下这张卡的图标',
      '帮我修改提示词',
      '修改需批准怎么开',
      '帮我撤销这笔转账',
      '帮我记一笔退款20元',
      '删除这笔周期账单',
      'Delete my account',
    ]) {
      expectIntent(q, null);
    }
  });
}
