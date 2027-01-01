import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart' show Overview;
import 'package:ledger/period.dart';
import 'package:ledger/statement_import.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;

void main() {
  setUp(() => setBookDay(sampleDay));
  test(
    'exclude from both budgets, preserve actual expenses, category and posting',
    () {
      final source = LedgerBook.blank()
        ..weekBudget = 5000
        ..budget = 20000;
      source.accounts.add(Account('a', '卡', 10000));
      final a = source.postEntry(
        const Entry(
          0,
          '10:21',
          '地铁',
          400,
          Kind.train,
          account: 'a',
          categoryId: 'train',
        ),
      );
      source.postEntry(
        a.copy(
          id: '',
          title: '打车',
          fen: 1300,
          nativeAmount: 1300,
          excludeBudget: true,
        ),
      );
      final b = decodeBook(encodeBook(source));
      expect(b.balance('a'), 8300);
      expect(b.spent(Period.month.at(0)), 400);
      expect(b.postedBudget(weekly: true).spent, 400);
      expect(b.postedBudget(weekly: false).spent, 400);
      expect(b.allocations(Period.month.at(0))['train'], 400);
      expect(b.on(0).sum(Flow.expense), 1700);
      expect(b.records.values.last.excludeBudget, isTrue);
    },
  );
  test(
    'CSV handles quotes, BOM, failed transactions and idempotent append',
    () async {
      final b = LedgerBook.blank()..weekBudget = 1234;
      b.accounts.add(Account('card', '银行卡', 320000));
      b.options['custom'] = true;
      const csv =
          '\ufeff流水明细\r\n交易时间,交易类型,交易对方,收/支,金额(元),当前状态,备注,账户\r\n'
          '2026-12-29 09:03:21,商户消费,"超市,东店",支出,"¥1,230.05",支付成功,"两行\n备注",银行卡\n'
          '2026-12-29 09:04:00,转账,小王,收入,12.00,交易成功,,银行卡\n'
          '2026-12-29 10:12:23,商品,超市,支出,5.20,支付失败,,银行卡\n'
          '2026-12-29 11:02:00,其他,利息,收入,3.58,交易成功,,另一个账户';
      final batch = await previewStatement(b, csv);
      expect(batch.entries.length, 2);
      expect(batch.unbound, 1);
      expect(batch.rejected, 2);
      expect(batch.book.balance('card'), 196995);
      expect(batch.book.options['custom'], true);
      expect(batch.book.weekBudget, 1234);
      expect(b.records, isEmpty);
      expect(batch.entries.first.note, '两行\n备注');
      expect(StatementPreview.read(batch.book, csv).duplicates, 2);
      expect(() => StatementPreview.read(b, '字段未知'), throwsFormatException);
    },
  );
  test(
    'external exports reject transfers, unconfirmed rows, wrong money and time',
    () {
      final row = {
        'type': 'Expend',
        'time': sampleDay.millisecondsSinceEpoch,
        'shopName': '早餐',
        'money': 6.5,
        'state': 'Synced',
      };
      final source = LedgerBook.blank();
      final result = StatementPreview.read(
        source,
        jsonEncode([
          row,
          {...row, 'type': 'Transfer'},
          {...row, 'money': 0.001},
          {...row, 'state': 'Wait2Edit'},
          {...row, 'currency': 'USD'},
          {
            'date': '2026-12-29',
            'time': '08:15',
            'title': '晚餐',
            'type': '支出',
            'amount': '12.30',
            'excludeBudget': true,
          },
          {
            'date': '2026-02-29',
            'time': '23:15',
            'title': '超市',
            'type': '收入',
            'amount': '12.3',
          },
        ]),
      );
      expect(result.entries.length, 2);
      expect(result.rejected, 5);
      expect(result.book.postedBudget(weekly: true).spent, 650);
      expect(result.entries.last.account, '');
    },
  );
  Finder key(String s) => find.byKey(Key(s));
  Future<void> tap(WidgetTester t, String id) async {
    await t.tap(key(id));
    await t.pumpAndSettle();
  }

  testWidgets('unified shell, nested choices and draggable report window', (
    t,
  ) async {
    await boot(t, classic: true, size: const Size(360, 745));
    expect(key('dock-search'), findsOneWidget);
    final dynamic picker = t.state(find.byType(Overview));
    picker.book.merchants['早餐'] = 'food';
    await tap(t, 'tab-2');
    await tap(t, 'cat-food');
    await t.drag(key('shops-food'), const Offset(-1000, 0));
    await t.pumpAndSettle();
    expect(key('shortcut-早餐'), findsNothing);
    expect(key('children-food'), findsOneWidget);
    await tap(t, 'cat-quick_food_0');
    await tap(t, 'cat-train');
    await tap(t, 'cat-quick_train_0');
    expect(key('children-food'), findsNothing);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await tap(t, 'tab-1');
    expect(key('calendar-atlas'), findsOneWidget);
    expect(key('drain'), findsNothing);
    await tap(t, 'tab-3');
    await tap(t, 'classic-custom');
    expect(key('g-window'), findsOneWidget);
    final dynamic state = t.state(find.byType(Overview));
    final initial = state.window.span;
    await t.dragFrom(t.getCenter(key('g-left-handle')), const Offset(41, 0));
    await t.pumpAndSettle();
    expect(state.window.span, isNot(initial));
    await tap(t, 'classic-report-0');
    expect(key('g-window'), findsNothing);
    expect(state.window.span.length, 7);
  });
  testWidgets('merchant shortcuts keep meal and merchant independent', (
    t,
  ) async {
    await boot(t, classic: true, size: const Size(360, 745));
    await tap(t, 'tab-2');
    await tap(t, 'cat-coffee');
    await tap(t, 'shortcut-瑞幸咖啡');
    expect(find.textContaining('瑞幸咖啡', findRichText: true), findsWidgets);
    await tap(t, 'cat-food');
    await tap(t, 'shortcut-塔斯汀');
    await tap(t, 'cat-quick_food_1');
    await tap(t, 'key-8');
    await tap(t, 'key-完成');
    final dynamic host = t.state(find.byType(Overview));
    final b = host.book as LedgerBook;
    final item = b.records.values.last;
    expect(
      (item.title, item.subtype, item.categoryId),
      ('塔斯汀', '午餐', 'quick_food_1'),
    );
    expect(b.rootLabel(item), '餐饮');
  });

  testWidgets('budget settings return to settings and leave the tour opt-in', (
    t,
  ) async {
    await boot(t, classic: true, size: const Size(360, 745));
    final dynamic host = t.state(find.byType(Overview));
    await tap(t, 'tab-4');
    await t.tap(find.byIcon(Icons.settings_outlined));
    await t.pumpAndSettle();
    await tap(t, 'book-settings');
    final target = key('settings-budget-focus');
    await t.tapAt(t.getRect(target).centerLeft + const Offset(28, 0));
    await t.pumpAndSettle();
    expect(host.prefs['budget.focus'], 'week');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    final replay = key('replay-tour');
    expect(
      find.descendant(of: replay, matching: find.text('使用引导')),
      findsOneWidget,
    );
    expect(ModalRoute.isCurrentOf(t.element(replay)), isTrue);
    expect(host.tab, 4);
    expect(key('try-tour'), findsNothing);
  });
  testWidgets('weekly focus does not replace either budget or the ledger', (
    t,
  ) async {
    await boot(t, classic: true);
    final dynamic host = t.state(find.byType(Overview));
    final b = host.book as LedgerBook;
    host.mutate(() {
      b.weekBudget = 30000;
      b.budget = 150000;
    });
    await t.pumpAndSettle();
    final count = b.records.length;
    expect(key('budget-focus'), findsNothing);
    await tap(t, 'summary-budget');
    final switcher = key('budget-focus');
    await Scrollable.ensureVisible(t.element(switcher), alignment: .5);
    await t.pumpAndSettle();
    final rect = t.getRect(switcher);
    await t.tapAt(rect.centerLeft + const Offset(23, 0));
    await t.pumpAndSettle();
    expect(host.prefs['budget.focus'], 'week');
    await t.tapAt(rect.centerRight - const Offset(23, 0));
    await t.pumpAndSettle();
    expect(host.prefs['budget.focus'], 'month');
    expect((b.weekBudget, b.budget, b.records.length), (30000, 150000, count));
  });
  testWidgets('wallet edge scroll cancels cleanly and a new drag can start', (
    t,
  ) async {
    await boot(t, classic: true, size: const Size(360, 690));
    await tap(t, 'tab-4');
    final dynamic state = t.state(find.byType(Overview));
    final b = state.book as LedgerBook;
    final old = b.usable;
    final rect = t.getRect(key('bank-0'));
    final gesture = await t.startGesture(rect.topLeft + const Offset(48, 25));
    await t.pump(const Duration(milliseconds: 620));
    await gesture.moveTo(const Offset(54, 624));
    for (int i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(t.getRect(key('bank-0')).top, lessThan(rect.top));
    await gesture.cancel();
    await t.pumpAndSettle();
    expect(b.usable, old);
    final next = await t.startGesture(
      t.getTopLeft(key('bank-0')) + const Offset(50, 25),
    );
    await t.pump(const Duration(milliseconds: 620));
    await next.moveBy(Offset(0, rect.width * .45));
    await t.pump(const Duration(milliseconds: 240));
    await next.up();
    await t.pumpAndSettle();
    expect(b.usable[2], old.first);
  });
  testWidgets('wallet long press reorders without moving any balance', (
    t,
  ) async {
    await boot(t, classic: true);
    await tap(t, 'tab-4');
    final dynamic state = t.state(find.byType(Overview));
    final b = state.book as LedgerBook;
    final old = b.usable;
    final balance = b.balance(old.first.id);
    final rect = t.getRect(key('bank-0'));
    final gesture = await t.startGesture(rect.topLeft + const Offset(56, 25));
    await t.pump(const Duration(milliseconds: 650));
    await gesture.moveBy(Offset(0, rect.width * .24));
    await t.pump(const Duration(milliseconds: 210));
    final lifted = key('wallet-lifted-pass');
    expect(t.getSize(lifted).height, closeTo(rect.height, .001));
    expect(t.getSize(lifted).width, closeTo(rect.width, .001));
    final clip = t.widget<ClipRect>(
      find.descendant(of: lifted, matching: find.byType(ClipRect)).first,
    );
    expect(clip.clipper!.getClip(rect.size).height, closeTo(rect.height, .001));
    await gesture.up();
    await t.pump(const Duration(milliseconds: 60));
    expect(
      b.usable.first,
      old.first,
      reason: 'avoid rekeying the card while the drop is settling',
    );
    await t.pumpAndSettle();
    expect(b.usable[1], old.first);
    expect(b.balance(old.first.id), balance);
    expect(decodeBook(encodeBook(b)).usable[1].id, old.first.id);
  });
}
