import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart';
import 'package:ledger/storage.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;

Finder by(String key) => find.byKey(Key(key));

Future<LedgerBook> start(
  WidgetTester t,
  String command, {
  bool narrow = false,
  int? defaultReminder,
}) async {
  await boot(
    t,
    classic: true,
    night: narrow,
    size: narrow ? const Size(320, 646) : const Size(360, 725),
    scale: narrow ? 1.35 : 1,
  );
  final owner = t.state(find.byType(Overview)) as dynamic;
  if (defaultReminder != null) owner.prefs['bill.lead'] = defaultReminder;
  final ledger = owner.book as LedgerBook;
  await hit(t, by('dock-search'));
  await hit(t, find.text(command));
  return ledger;
}

Future<void> hit(WidgetTester t, Finder target) async {
  expect(target, findsWidgets);
  final item = target.last;
  if (item.hitTestable().evaluate().isEmpty) {
    await Scrollable.ensureVisible(t.element(item), alignment: .5);
    await t.pumpAndSettle();
  }
  await t.tap(item);
  await t.pumpAndSettle();
}

Future<void> pop(WidgetTester t) async {
  await t.binding.handlePopRoute();
  await t.pumpAndSettle();
}

void main() {
  setUp(() => setBookDay(sampleDay));
  testWidgets('home opens subscriptions with totals above forecast', (t) async {
    await boot(t, classic: true, size: const Size(360, 725));
    await hit(t, find.text('管理').last);
    expect(find.text('月均固定支出 · 18 项'), findsOneWidget);
    expect(by('bill-auto'), findsOneWidget);
    expect(find.text('待扣'), findsOneWidget);
    expect(find.text('18 个'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets(
    '18 active bills, post one, pause and resume preserve the paid occurrence',
    (t) async {
      final b = await start(t, '周期账单');
      expect(find.text('月均固定支出 · 18 项'), findsOneWidget);
      expect(find.textContaining('22,870.49'), findsOneWidget);
      final p = b.plans.values.firstWhere((p) => p.title == '1Password 个人');
      final first = b.nextDue(p)!;
      await hit(t, find.text(p.title));
      await hit(t, by('confirm-due'));
      expect(b.linked.containsKey(first.occurrenceKey), true);
      expect(b.nextDue(p)!.day, greaterThan(first.day));
      await hit(t, find.text('暂停'));
      expect(b.plans[p.id]!.paused, true);
      await hit(t, find.text('恢复'));
      expect(b.plans[p.id]!.paused, false);
      await pop(t);
      expect(Library.preview(Library.export(b)).linked.length, b.linked.length);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'the report and bill list count only fixed plans with charges in the next 12 full months',
    (t) async {
      await boot(t, classic: true, night: true, size: const Size(336, 720));
      final dynamic owner = t.state(find.byType(Overview));
      final book = LedgerBook.blank(demo: true)
        ..add(
          const Entry(
            1,
            '11:00',
            '月费',
            1200,
            Kind.cloud,
            account: '',
            flow: Flow.planned,
            repeat: Repeat.monthly,
            limit: 3,
          ),
        )
        ..add(
          const Entry(
            1,
            '12:00',
            '本月结束',
            9999,
            Kind.home,
            account: '',
            flow: Flow.planned,
            repeat: Repeat.monthly,
            limit: 1,
          ),
        )
        ..add(
          const Entry(
            5,
            '13:00',
            '单次付款',
            7000,
            Kind.food,
            account: '',
            flow: Flow.planned,
          ),
        );
      owner.change(() => owner.book = book);
      await t.pumpAndSettle();
      await hit(t, by('tab-3'));
      final summary = by('classic-recurring');
      await t.drag(by('classic-summary'), const Offset(0, -320));
      await t.pumpAndSettle();
      await Scrollable.ensureVisible(t.element(summary), alignment: .5);
      await t.pumpAndSettle();
      // December itself is excluded. January and February have a ¥12 charge.
      expect(
        find.descendant(of: summary, matching: find.text('固定支出 · 1 项')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: summary, matching: find.text('月均 ¥2.00')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: summary, matching: find.text('下月起 12 个月约 ¥24.00')),
        findsOneWidget,
      );
      await hit(t, summary);
      expect(find.text('月均固定支出 · 1 项'), findsOneWidget);
      expect(t.widget<Amount>(by('bill-monthly-average')).fen, 200);
      expect(find.text('下月起 12 个月约 ¥24.00'), findsOneWidget);
      expect(find.text('待扣'), findsOneWidget);
      expect(find.text('单次付款'), findsOneWidget);
      expect(find.text('本月结束'), findsOneWidget);
      await pop(t);
      owner.change(() {
        book.rates.remove('BTC');
        book.add(
          const Entry(
            1,
            '15:00',
            '未折算月费',
            0,
            Kind.cloud,
            account: '',
            flow: Flow.planned,
            repeat: Repeat.monthly,
            unit: 'BTC',
            nativeAmount: 1,
          ),
        );
      });
      await t.pumpAndSettle();
      expect(
        find.descendant(of: summary, matching: find.text('部分账单缺少汇率')),
        findsOneWidget,
      );
      await hit(t, summary);
      expect(find.text('月均固定支出 · 2 项'), findsOneWidget);
      expect(by('bill-monthly-average'), findsNothing);
      expect(find.text('下月起 12 个月 · 部分账单缺少汇率'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'game 6 yuan prefill, return, 30-day membership subscription on a narrow dark display',
    (t) async {
      final b = await start(t, '游戏充值', narrow: true, defaultReminder: -1);
      await hit(t, by('select-service-原神'));
      await hit(t, by('tier-充值档位-6'));
      expect(find.text('60创世结晶'), findsOneWidget);
      await pop(t);
      if (by('select-service-原神').evaluate().isEmpty) {
        await hit(t, find.text('放弃'));
      }
      await hit(t, by('select-service-原神'));
      await hit(t, by('game-auto-monthly'));
      await hit(t, by('bill-save'));
      final p = b.plans.values.singleWhere((e) => e.title == '原神 月卡');
      expect(p.remind, isFalse);
      expect((p.repeat, p.raw, p.note), (Repeat.every30Days, 3000, '空月祝福'));
      expect(b.occurrences(p, 0, 95).map((e) => e.day), [0, 30, 60, 90]);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'manual bill keypad and a scheduled debit update an account projection',
    (t) async {
      final b = await start(t, '加账单', defaultReminder: 3);
      await hit(t, find.text('自己填一个'));
      await t.enterText(by('bill-name'), '房租测试');
      await t.pumpAndSettle();
      await hit(t, by('bill-amount'));
      for (final n in '450'.split('')) {
        await hit(t, by('amount-$n'));
      }
      await hit(t, find.text('完成'));
      await hit(t, by('bill-date-1'));
      await hit(t, by('bill-save'));
      final p = b.plans.values.firstWhere((e) => e.title == '房租测试');
      expect((p.remind, p.reminderLead), (true, 3));
      expect((p.raw, p.day, p.repeat), (45000, 1, Repeat.monthly));
      final card = b.card(p.account)!;
      expect(b.forecast(card, 1).finalBalance, b.balance(card.id) - 45000);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'custom interval keypad previews, cancels and saves every 17 days in a narrow dark sheet',
    (t) async {
      final b = await start(t, '加账单', narrow: true);
      await hit(t, find.text('自己填一个'));
      await t.enterText(by('bill-name'), '洗衣服务');
      await t.pumpAndSettle();
      await hit(t, by('bill-amount'));
      await hit(t, by('amount-8'));
      await hit(t, find.text('完成'));
      expect(find.text('按天重复'), findsNothing);
      await hit(t, by('bill-cycle-toggle'));
      await hit(t, find.text('按天重复'));
      await hit(t, by('interval-清空'));
      await hit(t, by('interval-1'));
      await hit(t, by('interval-7'));
      expect(find.textContaining('1月15日'), findsOneWidget);
      await hit(t, find.text('完成'));
      await hit(t, by('bill-cycle-toggle'));
      await hit(t, find.text('每 17 天'));
      await hit(t, by('interval-9'));
      await pop(t);
      expect(find.text('每 17 天'), findsOneWidget);
      await hit(t, by('bill-save'));
      final p = b.plans.values.firstWhere((e) => e.title == '洗衣服务');
      expect((p.repeat, p.everyDays), (Repeat.daily, 17));
      expect(b.occurrences(p, 0, 50).map((e) => e.day), [0, 17, 34]);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'repay Huabei from its selected account and undo without changing costs',
    (t) async {
      final b = await start(t, '欠款');
      final owed = b.card('huabei')!;
      final before = b.position();
      final monthly = b.month(today).sum(Flow.expense);
      await hit(t, by('loan-row-huabei'));
      await hit(t, by('repay'));
      await hit(t, by('key-完成'));
      expect(b.outstanding(owed), 82000);
      expect(b.position().debts, 1524600);
      expect(b.position().net, before.net);
      expect(b.month(today).sum(Flow.expense), monthly);
      final newPayment = b.records.values
          .where((e) => e.settlementId == 'huabei' && e.day == 0)
          .single;
      expect(newPayment.account, '支付宝');
      await hit(t, by('loan-payment-${newPayment.id}'));
      await hit(t, find.text('撤回这笔'));
      await hit(t, find.text('撤回这笔'));
      expect(b.outstanding(owed), 164000);
      expect(b.position().net, before.net);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('old receivable can be collected from a narrow, dark screen', (
    t,
  ) async {
    final b = await start(t, '别人欠我', narrow: true);
    await hit(t, find.text('记一笔应收'));
    await hit(t, find.text('以前借出的'));
    await t.enterText(by('debt-name'), '晓梨');
    await hit(t, by('debt-amount'));
    await hit(t, by('amount-8'));
    await hit(t, find.text('完成'));
    await hit(t, by('debt-save'));
    final c = b.accounts.singleWhere((a) => a.name == '晓梨');
    expect(b.outstanding(c), 800);
    final before = b.position().net;
    await hit(t, by('repay'));
    await hit(t, by('key-完成'));
    expect(b.outstanding(c), 0);
    expect(b.position().net, before);
    expect(Library.preview(Library.export(b)).position().net, before);
    expect(t.takeException(), isNull);
  });
}
