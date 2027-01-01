import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show device, Overview;
import 'package:ledger/period.dart' show SpendingIndex;
import 'package:ledger/services.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'book_test.dart' show basic, item;
import 'classic_ui_test.dart' show back;
import 'overview_test.dart' show boot;
import 'posting_test.dart' show tap;

const _remove = <String, dynamic>{
  'tool': 'prepare',
  'op': 'delete',
  'match': '南门包子',
  'period': 'yesterday',
};
const _buy = <String, dynamic>{
  'tool': 'prepare',
  'op': 'add',
  'title': '南门包子',
  'flow': 'expense',
  'amount': '16.50',
  'period': 'today',
};
final _edit = {..._remove, 'op': 'edit', 'amount': '36.50'};
const _review = Key('chat-review');
const _confirm = Key('chat-confirm-delete');
const _save = Key('key-完成');

dynamic _host(WidgetTester t) =>
    t.state(find.byType(Overview, skipOffstage: false));

Future<LedgerBook> _start(WidgetTester t, Json reply) async {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(device, (call) async {
    if (call.method != 'serviceToken') return null;
    return call.arguments['operation'] == 'read' ? 'demo-offline' : true;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(device, null));
  await boot(
    t,
    classic: true,
    night: true,
    size: const Size(350, 730),
    transport: (_, _, body) async => {
      'choices': [
        {
          'message': {'content': jsonEncode(reply)},
        },
      ],
    },
  );
  final host = _host(t);
  final online = host.online as OnlineServices;
  online.setAllowed(Online.chat, true);
  online.prefs['model.deepseek'] = 'fake-review-v1';
  online.prefs['respondOnline'] = true;
  online.prefs['chat.review'] = online.reviewScope;
  expect(online.canPropose, isTrue);
  await tap(t, const Key('dock-search'));
  await t.enterText(find.byKey(const Key('global-query')), '问助手');
  await t.pumpAndSettle();
  await tap(t, const Key('action-问助手'));
  return host.book as LedgerBook;
}

Future<void> _ask(WidgetTester t, String question) async {
  await t.enterText(find.byKey(const Key('assistant-query')), question);
  await tap(t, const Key('chat-send'));
  expect(find.byKey(_review), findsOneWidget);
}

Entry _bun(LedgerBook b, {int day = -1, String time = '08:02'}) => b.add(
  Entry(
    day,
    time,
    '南门包子',
    1650,
    Kind.food,
    account: b.usable.firstWhere((a) => a.unit == 'CNY').id,
  ),
);

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));

  test('删除只接受单笔范围，子分类可定位，退款、转账和其他关联记录不可选', () {
    final b = basic();
    final rejects = throwsA(isA<ServiceFailure>());
    final row = _bun(b);
    final index = SpendingIndex(b.all);
    for (final extra in [
      {'id': row.id},
      {'amount': '16.50'},
      {'category': '餐饮'},
      {'title': '包子'},
      {'excludeBudget': false},
      {'period': null},
      {'match': ''},
      {'approve': true},
      {'flow': 'transfer'},
      {'unit': 'unknown'},
      {
        'period': {'start': '2021-01-01', 'end': '2026-01-01'},
      },
    ]) {
      expect(() => ChatProposal.parse({..._remove, ...extra}, b), rejects);
    }
    final req = ChatProposal.parse(_remove, b);
    expect((req.delete, req.add), (true, false));
    expect(req.matches(b, index), [row]);
    expect(() => req.preview(b, original: row), rejects);
    expect(b.records.values.single, same(row));
    b.refund(row, 500, day: 0, time: '12:20', account: row.account);
    // A cached row may still be present after its first refund.
    expect(req.matches(b, index), isEmpty);
    b.categories.add(Category('breakfast', '早餐', Kind.food, parent: 'food'));
    final ordinary = b.add(
      item(1620, day: -1).copy(title: '北门汤包', categoryId: 'breakfast'),
    );
    b.transfer('a', 'b', 1200, title: '早餐');
    final sub = ChatProposal.parse({
      ..._remove,
      'match': '早餐',
      'period': 'this_month',
    }, b);
    expect(sub.matches(b, SpendingIndex(b.all)), [ordinary]);
  });

  testWidgets('多笔同名先选再确认，取消与双击安全，删除和撤销同步余额、预算和对话', (t) async {
    final book = await _start(t, _remove);
    final keep = _bun(book);
    final selected = _bun(book, time: '10:27');
    final balance = book.balance(selected.account);
    final budget = book.monthRemaining;
    final count = book.records.length;
    await _ask(t, '删除昨天的南门包子');
    await tap(t, _review);
    final key = Key('chat-original-${selected.id}');
    expect(find.byKey(Key('chat-original-${keep.id}')), findsOneWidget);
    await tap(t, key);
    expect(find.textContaining('10:27'), findsOneWidget);
    expect(book.records, hasLength(count));
    await tap(t, '保留');
    expect(book.records[selected.id], same(selected));
    await tap(t, _review);
    await tap(t, key);
    final confirm = find.byKey(_confirm);
    final position = t.getCenter(confirm);
    await t.tap(confirm);
    await t.tapAt(position);
    await t.pumpAndSettle();
    expect(book.records[keep.id], same(keep));
    expect(book.records[selected.id], isNull);
    expect(book.records, hasLength(count - 1));
    expect(book.balance(selected.account), balance + 1650);
    expect(book.monthRemaining, budget + 1650);
    Json latest() => (book.options['questions'] as List).last as Json;
    expect(latest()['reply'], startsWith('已删除'));
    expect(latest()['evidence'], isNull);
    expect(find.byKey(_review), findsNothing);
    await tap(t, '撤销');
    expect(book.records[selected.id]?.raw, 1650);
    expect(book.balance(selected.account), balance);
    expect(book.monthRemaining, budget);
    expect(latest()['reply'], '已撤销删除');
    expect(latest()['evidence'], [selected.id]);
    expect(find.byKey(_review), findsNothing);
  });

  testWidgets('取消、改口和切换会话都不能复活旧的删除核对卡', (t) async {
    final b = await _start(t, _remove);
    final target = _bun(b);
    await _ask(t, '删除昨天的南门包子');
    await t.enterText(find.byKey(const Key('assistant-query')), '算了，不删了');
    await tap(t, const Key('chat-send'));
    expect(find.byKey(_review), findsNothing);
    expect(find.textContaining('已取消'), findsOneWidget);
    await _ask(t, '删除昨天的南门包子');
    await t.enterText(find.byKey(const Key('assistant-query')), '把不存在的店改成20元');
    await tap(t, const Key('chat-send'));
    expect(find.byKey(_review), findsNothing);
    await _ask(t, '删除昨天的南门包子');
    await tap(t, '本机');
    await tap(t, '在线');
    expect(find.byKey(_review), findsNothing);
    expect(b.records[target.id], same(target));
  });

  testWidgets('删除确认时隐藏金额，旧确认不能复活或越权执行', (t) async {
    final b = await _start(t, _remove);
    final target = _bun(b);
    await _ask(t, '删除昨天的南门包子');
    await tap(t, _review);
    expect(find.byKey(_confirm), findsOneWidget);
    _host(t).change(() => _host(t).hidden = true);
    await t.pump();
    expect(find.textContaining('南门包子'), findsNothing);
    expect(find.textContaining('16.50'), findsNothing);
    expect(find.byKey(_confirm), findsNothing);
    _host(t).change(() => _host(t).hidden = false);
    await t.pumpAndSettle();
    expect(find.byKey(_confirm), findsNothing);
    await back(t);
    expect(find.byKey(_review), findsNothing);
    expect(b.records[target.id], same(target));
  });

  testWidgets('编辑器中原账变动，过期提案不能覆盖已修改记录', (t) async {
    final b = await _start(t, _edit);
    final target = _bun(b);
    await _ask(t, '把昨天南门包子改为36.5元');
    await tap(t, _review);
    expect(find.byKey(_save), findsOneWidget);
    final host = _host(t);
    host.change(() {
      b.postEntry(target.copy(fen: 2200, nativeAmount: 2200), previous: target);
    });
    await t.pumpAndSettle();
    expect(find.byKey(_save), findsNothing);
    expect(b.records[target.id]?.raw, 2200);
    await back(t);
    expect(find.byKey(_review), findsNothing);
  });

  testWidgets('新增核对不会覆盖普通草稿，最后一步撤权不能提交', (t) async {
    final b = await _start(t, _buy);
    final draft = b.draft = {'title': '已有手工草稿'};
    final count = b.records.length;
    await _ask(t, '记一笔南门包子16.50元');
    await tap(t, _review);
    expect(find.byKey(_save), findsOneWidget);
    await tap(t, const Key('key-9'));
    await t.pump(const Duration(seconds: 1));
    expect(b.draft, same(draft));
    await back(t);
    expect(b.records, hasLength(count));
    await tap(t, _review);
    final online = _host(t).online as OnlineServices;
    online.prefs.remove('chat.review');
    await tap(t, _save);
    expect(b.records, hasLength(count));
    expect(b.draft, same(draft));
    expect(find.byKey(_save), findsNothing);
  });

  testWidgets('新增建议连点只入账一次，撤销后无法再次提交旧建议', (t) async {
    final b = await _start(t, _buy);
    final count = b.records.length;
    await _ask(t, '记一笔南门包子16.50元');
    await tap(t, _review);
    expect(find.byKey(const Key('key-再记')), findsNothing);
    final position = t.getCenter(find.byKey(_save));
    await t.tapAt(position);
    await t.tapAt(position);
    await t.pumpAndSettle();
    expect(b.records, hasLength(count + 1));
    expect(b.records.values.singleWhere((e) => e.title == '南门包子').raw, 1650);
    expect(find.byKey(_review), findsNothing);
    await tap(t, '撤销');
    expect(b.records, hasLength(count));
    expect(find.byKey(_review), findsNothing);
    expect(find.text('已撤销新增'), findsOneWidget);
  });

  testWidgets('相似账单确认期间撤权，即使两笔都留也不会写入', (t) async {
    final b = await _start(t, _buy);
    final prior = _bun(b, day: 0, time: clockTime());
    final count = b.records.length;
    await _ask(t, '记一笔南门包子16.50元');
    await tap(t, _review);
    await tap(t, _save);
    expect(find.text('这笔记过吗？'), findsOneWidget);
    (_host(t).online as OnlineServices).prefs.remove('chat.review');
    await tap(t, '两笔都留');
    expect(b.records[prior.id], same(prior));
    expect(b.records, hasLength(count));
    expect(find.byKey(_save), findsNothing);
  });

  testWidgets('等待删除确认时新增退款，旧按钮无法删除原交易', (t) async {
    final b = await _start(t, _remove);
    final prior = _bun(b);
    await _ask(t, '删除昨天的南门包子');
    await tap(t, _review);
    final confirm = find.byKey(_confirm);
    expect(confirm, findsOneWidget);
    _host(t).change(() {
      b.refund(prior, 400, day: 0, time: '11:12', account: prior.account);
    });
    // Tap the old button before the next frame can remove it.
    await t.tap(confirm);
    await t.pumpAndSettle();
    expect(b.records[prior.id], same(prior));
    expect(b.refundsOf(prior).single.raw.abs(), 400);
    expect(confirm, findsNothing);
  });
}
