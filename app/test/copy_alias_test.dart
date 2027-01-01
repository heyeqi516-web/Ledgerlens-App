import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/services.dart' show localGuide, ledgerHelp;
import 'package:material_ui/material_ui.dart' hide Flow;

import 'classic_ui_test.dart' show back;
import 'overview_test.dart' show boot;
import 'posting_test.dart' show tap;

const _aliases = {
  '代扣账单': '周期账单',
  '待扣账单': '周期账单',
  '周期账单': '周期账单',
  '洞察和建议': '建议',
  '洞察与建议': '建议',
  '建议': '建议',
};

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));

  test('两条本机问答路径都识别新旧名称并使用现行入口', () {
    final b = LedgerBook.showcase();
    for (final pair in _aliases.entries) {
      final question = '怎么设置${pair.key}';
      expect(b.answer(question).action, pair.value, reason: question);
      expect(
        ledgerHelp[localGuide(question)]?.$1,
        pair.value,
        reason: question,
      );
    }
    expect(b.answer('还有哪些代扣账单？').action, '周期账单');
  });

  testWidgets('新旧搜索词直达同一页面，搜索结果只展示新称', (t) async {
    await boot(t, classic: true, size: const Size(360, 745));
    final field = find.byKey(const Key('global-query'));
    for (final pair in {
      ..._aliases,
      'Insights': '建议',
      'Recurring bills': '周期账单',
    }.entries) {
      await tap(t, const Key('dock-search'));
      await t.enterText(field, pair.key);
      await t.pumpAndSettle();
      expect(find.byKey(Key('action-${pair.value}')), findsOneWidget);
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      final key = pair.value == '建议' ? 'insights-master' : 'bill-auto';
      expect(find.byKey(Key(key)), findsOneWidget, reason: pair.key);
      expect(find.text(pair.value), findsOneWidget);
      await back(t);
      expect(find.byKey(const Key('dock-search')), findsOneWidget);
    }
  });
}
