import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart'
    show ClassicStatement, Ledger, Overview, device;
import 'package:ledger/period.dart';
import 'package:ledger/storage.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'bills_test.dart' show by, hit, pop;
import 'pass_test.dart' show showAndTap;
import 'posting_test.dart' show press;
import 'recovery_test.dart' show isolated;

// No save-on-close shortcut. Every UI mutation must queue its own real write.
// Fresh readers use stored preferences, including the active ledger, every time.
class _Journey {
  _Journey(this.t, this.lib);
  final WidgetTester t;
  Library lib;
  LedgerBook get book => lib.book;

  static Future<_Journey> start(
    WidgetTester t, {
    void Function(LedgerBook book)? seed,
  }) async {
    final bridge = t.binding.defaultBinaryMessenger;
    bridge.setMockMethodCallHandler(device, (_) async => null);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(375, 790);
    final root = (await t.runAsync(
      () => Directory.systemTemp.createTemp('ledger-reopen-'),
    ))!;
    addTearDown(() async {
      bridge.setMockMethodCallHandler(device, null);
      t.view.reset();
      setBookDay(sampleDay);
      // On Windows a failed assertion can precede the final file rename.
      for (var attempt = 0; await root.exists(); attempt++) {
        try {
          await root.delete(recursive: true);
          break;
        } on PathAccessException {
          if (attempt == 3) rethrow;
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      }
    });
    final first = Library(root);
    await t.runAsync(() => first.open(target: false));
    if (seed != null) {
      seed(first.book);
      expect(
        await t.runAsync(() => first.save()),
        isTrue,
        reason: first.problem,
      );
    }
    final journey = _Journey(t, first);
    await journey.mount();
    return journey;
  }

  Future<void> mount() async {
    await t.pumpWidget(Ledger(key: UniqueKey(), library: lib));
    await t.pumpAndSettle();
  }

  Future<void> drain() async {
    // Pump completions on the widget clock without advancing draft timers.
    var written = false;
    lib.flush().then((_) => written = true);
    for (var i = 0; !written && i < 400; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump();
    }
    expect(written, isTrue);
    expect(lib.failed, isFalse, reason: lib.problem);
    expect(t.takeException(), isNull);
  }

  Future<void> close() async {
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpAndSettle();
    await drain();
  }

  Future<Library> read({DateTime? at}) async {
    final next = Library(lib.root);
    await t.runAsync(() => next.open(now: at));
    expect(next.demo, isFalse);
    expect(next.book, isNot(same(book)));
    return next;
  }

  Future<void> reopen() async {
    await close();
    lib = await read();
    await mount();
  }
}

Future<void> _setAmount(WidgetTester t, String amount) async {
  for (final digit in amount.split('')) {
    await hit(t, by('amount-$digit'));
  }
  await hit(t, find.text('完成'));
}

Future<void> _details(WidgetTester t, String id) async {
  await hit(t, by('dock-search'));
  await hit(t, find.text('别人欠我'));
  await hit(t, by('loan-row-$id'));
}

void main() {
  testWidgets(
    'unified edition preserves personal postings, privacy and appearance',
    (t) async {
      final j = await _Journey.start(
        t,
        seed: (book) {
          book.budget = 12567;
        },
      );
      dynamic owner() => t.state(find.byType(Overview, skipOffstage: false));
      j.lib.preferences['dock'] = 4;
      j.lib.preferences['film'] = true;
      final first = j.book;
      await hit(t, by('tab-4'));
      await hit(t, find.byIcon(Icons.settings_outlined));
      await hit(t, by('appearance'));
      await hit(t, by('amount-private'));
      expect(by('switch-style'), findsNothing);
      expect(owner().studio, isFalse);
      expect(owner().book, same(first));
      expect(owner().hidden, isTrue);
      await j.reopen();
      expect(owner().studio, isFalse);
      expect(owner().hidden, isTrue);
      expect(j.lib.preferences['dock'], 4);
      expect(j.lib.preferences['film'], isTrue);
      expect(j.book.budget, 12567);
      await j.close();
    },
  );
  for (final studio in [false, true]) {
    for (final flow in [Flow.expense, Flow.income, Flow.transfer]) {
      testWidgets(
        'cold receipt reverses only its own $flow occurrence, G=$studio',
        (t) async {
          late String firstId, secondId, firstKey, secondKey;
          final j = await _Journey.start(
            t,
            seed: (b) {
              b.accounts.addAll([
                Account('cash', '零钱', 10000),
                Account('other', '储备金', 1000),
              ]);
              final p = b.add(
                Entry(
                  5,
                  '08:00',
                  '通信套餐',
                  1200,
                  Kind.home,
                  account: 'cash',
                  to: flow == Flow.transfer ? 'other' : '',
                  flow: Flow.planned,
                  plannedFlow: flow,
                  repeat: Repeat.monthly,
                  auto: true,
                ),
              );
              final first = b.nextDue(p)!;
              final row = b.confirm(first)!;
              if (flow == Flow.transfer) {
                b.postEntry(row, previous: row, fee: 17);
              }
              firstKey = first.occurrenceKey;
              firstId = row.id;
              final second = b.nextDue(p)!;
              secondKey = second.occurrenceKey;
              secondId = b.confirm(second, actualDay: -1)!.id;
            },
          );
          Future<void> restart() async {
            await j.close();
            j.lib = await j.read();
            await t.pumpWidget(
              Ledger(key: UniqueKey(), library: j.lib, studio: studio),
            );
            await t.pumpAndSettle();
          }

          await restart();
          final start = (
            j.book.balance('cash'),
            j.book.balance('other'),
            j.book.records.length,
          );
          Future<void> open() async {
            await hit(t, by('deck'));
            if (by('day-item-$firstId').evaluate().isNotEmpty) {
              await hit(t, by('day-item-$firstId'));
            }
            expect(find.text('撤销本期'), findsOneWidget);
            expect(find.text('删除'), findsNothing);
            await hit(t, by('reverse-receipt'));
            expect(find.textContaining(firstKey.split('@').last), findsWidgets);
            if (flow == Flow.transfer) {
              expect(find.textContaining('手续费会一起撤回'), findsOneWidget);
            }
          }

          await open();
          await hit(t, find.text('保留'));
          expect(j.book.records.length, start.$3);
          await hit(t, by('reverse-receipt'));
          await hit(t, by('confirm-remove-entry'));
          void check() {
            final b = j.book;
            expect(b.records.containsKey(firstId), isFalse);
            expect(b.records.length, 1);
            expect(b.linked[secondKey], secondId);
            expect(b.linked[firstKey], isNull);
            expect(b.autoHolds, contains(firstKey));
            expect(b.balance('cash'), flow == Flow.income ? 11200 : 8800);
            expect(b.balance('other'), flow == Flow.transfer ? 2200 : 1000);
            expect(b.nextDue(b.plans.values.single)!.occurrenceKey, firstKey);
          }

          check();
          await hit(t, find.text('恢复'));
          expect((
            j.book.balance('cash'),
            j.book.balance('other'),
            j.book.records.length,
          ), start);
          expect(j.book.linked[firstKey], firstId);
          await restart();
          await open();
          await hit(t, by('confirm-remove-entry'));
          await restart();
          check();
          await j.close();
        },
      );
    }
  }

  testWidgets(
    'the installed edition survives a legacy preview preference and a cold read',
    (t) async {
      final j = await _Journey.start(
        t,
        seed: (b) => b.accounts.add(Account('cash', '现金', 5012)),
      );
      j.lib.preferences['planG'] = true;
      expect(await t.runAsync(() => j.lib.save()), isTrue);
      await j.reopen();
      Overview current() => t.widget<Overview>(find.byType(Overview));
      expect(current().classic, isTrue);
      expect(current().studio, isFalse);
      expect(j.book.balance('cash'), 5012);
      await j.close();
      j.lib.preferences['planG'] = false;
      await t.pumpWidget(Ledger(studio: true, library: j.lib));
      await t.pumpAndSettle();
      expect(current().classic, isTrue);
      expect(current().studio, isFalse);
      expect(j.book.balance('cash'), 5012);
      await j.close();
    },
  );

  testWidgets(
    'F13 backgrounding an open past-month draft saves the last key before debounce and posts it once after restart',
    (t) async {
      late String day;
      final j = await _Journey.start(
        t,
        seed: (b) {
          day = stamp(DateTime(today.year, today.month, 0));
          b.accounts.add(Account('cash', '备用金', 5000));
          // A draft written without newer optional keys must retain its civil date.
          b.draft = {
            'date': day,
            'time': '21:09',
            'title': '夜班车',
            'source': 'cash',
            'amount': '12.5',
            'note': '上月回程',
            'category': 'train',
            'flow': Flow.expense.name,
          };
        },
      );
      await j.reopen();
      await hit(t, find.byKey(const Key('draft-ticket')));
      expect(find.text('上月回程'), findsOneWidget);
      await press(t, '+2');
      await t.pump(const Duration(milliseconds: 650));
      await j.drain();
      expect((await j.read()).book.draft?['amount'], '12.5+2');

      // No pump, back action or unmount before the lifecycle callback. Reading
      // the real file now rules out the composer's dispose() writing it for us.
      await t.tap(by('key-3'));
      expect(j.book.draft?['amount'], '12.5+2');
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      try {
        await j.drain();
        final saved = (await j.read()).book;
        expect(saved.draft?['amount'], '12.5+23');
        expect(saved.draft?['date'], day);
        expect(saved.records, isEmpty);
        expect(saved.plans, isEmpty);
        expect(saved.balance('cash'), 5000);
        expect(Library.export(saved), isNot(contains('上月回程')));
      } finally {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      }
      await j.reopen();
      await hit(t, find.byKey(const Key('draft-ticket')));
      expect(find.text('12.5 + 23'), findsOneWidget);
      await hit(t, by('key-完成'));
      await j.reopen();
      expect(j.book.draft, isNull);
      expect(find.byKey(const Key('draft-ticket')), findsNothing);
      final e = j.book.records.values.single;
      expect((stamp(dateAt(e.day)), e.time, e.account), (day, '21:09', 'cash'));
      expect(
        (e.raw, e.title, e.note, e.categoryId),
        (3550, '夜班车', '上月回程', 'train'),
      );
      expect(
        (j.book.balance('cash'), j.book.month(today).sum(Flow.expense)),
        (1450, 0),
      );
      await j.close();
    },
  );

  testWidgets(
    'F13 a dismissed new expense survives the six-second action timeout and a restart with no posted rows',
    (t) async {
      final j = await _Journey.start(t);
      await hit(t, find.byIcon(Icons.add_rounded).first);
      await press(t, '9+1');
      await pop(t);
      expect(find.text('接着填'), findsOneWidget);
      await t.pump(const Duration(seconds: 7));
      await t.pumpAndSettle();
      expect(find.text('接着填'), findsNothing);
      await j.reopen();
      expect(j.book.draft?['amount'], '9+1');
      expect(j.book.records, isEmpty);
      expect(j.book.plans, isEmpty);
      await hit(t, find.byKey(const Key('draft-ticket')));
      expect(find.text('9 + 1'), findsOneWidget);
      await hit(t, by('key-完成'));
      await j.reopen();
      expect(j.book.draft, isNull);
      expect(j.book.records.values.single.raw, 1000);
      await j.close();
    },
  );

  test('F13 F30 a pending draft crosses leap day without becoming a due plan or entering automatic backups', () async {
    final root = await isolated();
    addTearDown(() => setBookDay(sampleDay));
    var now = DateTime(2028, 2, 28, 23, 59);
    final lib = Library(root, clock: () => now);
    await lib.open(target: false);
    lib.preferences['backup'] = true;
    final b = lib.book
      ..weekStart = DateTime.tuesday
      ..weekBudget = 7000
      ..budget = 30000
      ..statementDay = 25;
    b.add(
      const Entry(
        0,
        '12:30',
        '午餐',
        1250,
        Kind.food,
        account: '',
        categoryId: 'food',
      ),
    );
    b.draft = {
      'date': '2028-02-29',
      'time': '07:30',
      'amount': '12',
      'title': '未确认的定期支出',
      'flow': 'expense',
      'category': 'food',
      'cycle': 'daily',
      'everyDays': 11,
      'plan': true,
      'auto': true,
    };
    final first = lib.save();
    b.draft!['amount'] = '12+8';
    final latest = lib.save();
    now = DateTime(2028, 2, 29, 8);
    expect(await lib.advanceDay(), isTrue);
    expect(await first, isTrue);
    expect(await latest, isTrue);
    expect(lib.book.budgetStatus(weekly: true).spent, 0);
    expect(lib.book.monthRemaining, 28750);
    expect(lib.book.draft?['amount'], '12+8');
    expect(parseDate(lib.book.draft!['date']), 0);

    now = DateTime(2028, 3, 1, 9);
    final cold = Library(root, clock: () => now);
    await cold.open();
    final saved = cold.book;
    expect(saved.draft, b.draft);
    expect(parseDate(saved.draft!['date']), -1);
    expect(saved.plans, isEmpty);
    expect(saved.postDue(start: -2, clock: now), 0);
    expect(saved.records.values.single.raw, 1250);
    expect(saved.budgetStatus(weekly: true).left, 7000);
    expect(saved.monthRemaining, 30000);
    expect(saved.spent(saved.statement(0)), 1250);
    final point = (await cold.restores(automatic: true)).single;
    expect(point, 'auto-2028-02-28');
    final portable = await cold.restorePreview(point);
    expect(portable.draft, isNull);
    expect(portable.records.values.single.raw, 1250);
  });

  testWidgets(
    'F30 settings persist across a new year, Sunday budget reset and the next payday',
    (t) async {
      final j = await _Journey.start(t);
      await hit(t, by('dock-search'));
      await hit(t, find.text('全部设置'));
      await hit(t, by('book-settings'));
      await hit(t, by('monthly-budget'));
      await _setAmount(t, '300');
      await hit(t, by('weekly-budget'));
      await _setAmount(t, '70');
      await hit(t, find.text('每周起始日'));
      await hit(t, find.text('周日'));
      await hit(t, find.text('月报起始日'));
      await hit(t, by('month-origin-25'));
      await hit(t, find.text('分类预算'));
      await hit(t, by('classic-cap-food'));
      await _setAmount(t, '90');
      await j.close();

      // Simulate cold launches on selected civil dates only after unmounting.
      // The live overview's midnight observer intentionally follows device time.
      Future<LedgerBook> openAt(DateTime at) async {
        j.lib = await j.read(at: at);
        final b = j.book;
        expect(today, at);
        expect(
          (b.budget, b.weekBudget, b.weekStart, b.statementDay),
          (30000, 7000, DateTime.sunday, 25),
        );
        expect(b.caps, {'food': 9000});
        return b;
      }

      Future<void> save() async {
        expect(
          await t.runAsync(() => j.lib.save()),
          isTrue,
          reason: j.lib.problem,
        );
      }

      void meal(int day, int fen) => j.book.add(
        Entry(
          day,
          '12:30',
          '午餐',
          fen,
          Kind.food,
          account: '',
          categoryId: 'food',
        ),
      );
      ClassicStatement report(Period p) => ClassicStatement(
        j.book,
        SpendingIndex(j.book.all),
        j.book.rangeFor(p),
      );

      var b = await openAt(DateTime(2027, 12, 31));
      meal(-7, 900); // Friday 24, before both the new statement and week.
      meal(-6, 2000); // Saturday 25, a new statement.
      meal(-5, 1000); // Sunday 26, a new week.
      meal(0, 3000);
      expect((report(Period.month).paid, b.budgetStatus().spent), (6000, 6900));
      expect(
        (report(Period.week).paid, b.budgetStatus(weekly: true).perDay),
        (4000, 1500),
      );
      await save();

      b = await openAt(DateTime(2028, 1, 1));
      final jan = report(Period.month);
      expect(jan.label, '2027年12月25日 – 2028年1月24日');
      expect((jan.paid, jan.budget.spent, b.monthRemaining), (6000, 0, 30000));
      expect(b.budgetStatus(categoryId: 'food').left, 9000);
      final saturday = b.budgetStatus(weekly: true);
      expect(
        (saturday.span, saturday.spent, saturday.perDay),
        (DaySpan(-6, 0), 4000, 3000),
      );
      meal(0, 3500);
      expect(b.budgetStatus(weekly: true).over, isTrue);
      expect(b.budgetStatus(weekly: true).perDay, 0);
      await save();

      b = await openAt(DateTime(2028, 1, 2));
      final sunday = b.budgetStatus(weekly: true);
      final past = b.budgetStatus(weekly: true, anchor: -1);
      expect(
        (sunday.span, sunday.left, sunday.perDay),
        (DaySpan(0, 6), 7000, 1000),
      );
      expect((past.spent, past.left, past.perDay), (7500, -500, null));
      expect((b.monthRemaining, b.dailyRoom), (26500, 883));
      expect(b.budgetStatus(categoryId: 'food').left, 5500);
      expect((report(Period.month).paid, report(Period.week).paid), (9500, 0));
      meal(0, 750);
      await save();

      b = await openAt(DateTime(2028, 1, 25));
      final current = report(Period.month);
      expect(
        (current.start, current.end),
        (DateTime(2028, 1, 25), DateTime(2028, 2, 24)),
      );
      // On payday, "same period" compares only the previous opening day.
      expect(
        (current.paid, current.prior, current.budget.spent),
        (0, 2000, 4250),
      );
      expect(b.spent(b.rangeFor(Period.month, shift: -1)), 10250);
      expect((b.monthRemaining, current.capSpending['food']), (25750, 4250));
      expect(b.records.length, 6);
    },
  );

  for (final kind in [AccountType.loan, AccountType.advance]) {
    testWidgets(
      'F38 ${kind.name} collection and remainder write-off stay distinct on disk; undo only restores the unpaid principal',
      (t) async {
        late String claimId, planId, originId;
        final j = await _Journey.start(
          t,
          seed: (b) {
            final bank = Account('bank', '生活卡', 100000);
            b.accounts.add(bank);
            final ticket = kind == AccountType.advance
                ? b.add(
                    const Entry(
                      -12,
                      '10:20',
                      '车票',
                      10001,
                      Kind.train,
                      account: 'bank',
                      note: '工作出行',
                      categoryId: 'train',
                    ),
                  )
                : null;
            final claim = b.openObligation(
              name: '路费',
              type: kind,
              raw: 10001,
              unit: 'CNY',
              peer: bank,
              advance: ticket,
              day: -12,
            );
            claimId = claim.id;
            originId = ticket?.id ?? b.records.keys.single;
            planId = b
                .arrange(claim, bank, start: 1, periods: 2, auto: true)
                .id;
            b.options.addAll({'postDue': true, 'autoFrom': stamp(today)});
          },
        );
        await _details(t, claimId);
        await hit(t, by('repay'));
        await press(t, '30');
        await hit(t, by('key-完成'));
        await j.reopen();

        void check(LedgerBook b, {required bool writtenOff}) {
          final c = b.card(claimId)!;
          final origin = b.records[originId]!;
          expect(c.type, kind);
          expect(
            (origin.flow, origin.account, origin.to, origin.raw),
            (Flow.transfer, 'bank', claimId, 10001),
          );
          if (kind == AccountType.advance) {
            expect(
              (origin.title, origin.note, origin.categoryId),
              ('车票', '工作出行', 'train'),
            );
          }
          final paid = b.records.values.singleWhere(
            (e) => e.settlementId == claimId,
          );
          expect(
            (paid.account, paid.to, paid.raw, paid.occurrence),
            (claimId, 'bank', 3000, ''),
          );
          expect(b.principalActivity(c), (
            total: 10001,
            paid: 3000,
            writtenOff: writtenOff ? 7001 : 0,
            adjusted: 0,
          ));
          expect(b.outstanding(c), writtenOff ? 0 : 7001);
          expect(
            (b.balance('bank'), b.position().net),
            (92999, writtenOff ? 92999 : 100000),
          );
          expect(b.records.length, writtenOff ? 3 : 2);
          expect(b.all.posted, isEmpty);
          expect(b.linked, isEmpty);
          final adjustments = b.records.values.where((e) => e.claimWriteOff);
          expect(adjustments.map((e) => e.raw), writtenOff ? [-7001] : <int>[]);
          final plan = b.plans[planId]!;
          expect(plan.auto, isTrue);
          expect(
            b.occurrences(plan, firstDay, lastDay).map((e) => e.raw),
            writtenOff ? <int>[] : [5000, 2001],
          );
        }

        check(j.book, writtenOff: false);
        await _details(t, claimId);
        await showAndTap(t, '核销剩余本金');
        await hit(t, find.text('核销'));
        await j.reopen();
        check(j.book, writtenOff: true);
        await _details(t, claimId);
        expect(find.text('已结清 · 部分核销'), findsOneWidget);
        expect(find.text('¥30.00  ·  30%'), findsOneWidget);
        expect(find.text('已核销'), findsOneWidget);
        expect(find.textContaining('已收100%'), findsNothing);
        expect(by('repay'), findsNothing);
        await j.close();

        // Both instalments would have fallen due before this fresh launch.
        final now = today;
        final later = DateTime(now.year, now.month + 3, now.day, 12);
        final afterDue = (await j.read(at: later)).book;
        expect(afterDue.options['postDue'], isTrue);
        final autoFrom = parseDate(afterDue.options['autoFrom'])!;
        expect(afterDue.postDue(start: autoFrom, clock: later), 0);
        check(afterDue, writtenOff: true);

        // Reopen the same persisted fixture on the original date to exercise
        // reversing from the details page before either instalment is due.
        j.lib = await j.read(at: now);
        await j.mount();
        await _details(t, claimId);
        await showAndTap(t, '撤销核销');
        await hit(t, find.text('撤销核销'));
        await j.reopen();
        check(j.book, writtenOff: false);
        await j.close();
      },
    );
  }
}
