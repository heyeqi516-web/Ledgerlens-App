import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:ledger/main.dart'
    show useReferenceSurface, ClassicStatement, Ledger, Overview, device;
import 'package:ledger/period.dart';
import 'package:ledger/storage.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'bills_test.dart' show by, hit, pop;
import 'overview_test.dart' show boot;
import 'recovery_test.dart' show isolated, personal;
import 'semantics_snapshot.dart' as probe;

dynamic _owner(WidgetTester t) => t.state(find.byType(Overview));
Future<void> _sample(WidgetTester t, {bool compact = false}) async {
  await boot(
    t,
    classic: true,
    referenceSurface: true,
    night: compact,
    size: compact ? const Size(320, 650) : const Size(360, 720),
    scale: compact ? 1.55 : 1,
  );
}

Future<void> _see(WidgetTester t, Finder f) async {
  await Scrollable.ensureVisible(t.element(f.last), alignment: .4);
  await t.pumpAndSettle();
}

Future<void> _search(WidgetTester t, String title) async {
  await hit(t, by('dock-search'));
  await t.enterText(by('global-query'), title);
  await t.pumpAndSettle();
  await hit(t, by('action-$title'));
}

// Wait for the UI's own write queue. Reopening must not force a save.
Future<void> _close(WidgetTester t, Library lib) async {
  await t.pumpWidget(const SizedBox.shrink());
  await t.pumpAndSettle();
  var done = false;
  lib.flush().then((_) => done = true);
  for (var i = 0; !done && i < 400; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await t.pump();
  }
  expect(done, isTrue);
  expect(lib.failed, isFalse, reason: lib.problem);
  expect(t.takeException(), isNull);
}

void main() {
  setUp(() => useReferenceSurface(true));
  tearDown(() => useReferenceSurface(false));
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));

  test('F25 F29 weekly receipts and complete-month category history survive export', () {
    final b = Library.preview(Library.export(LedgerBook.showcase()));
    final stats = SpendingIndex(b.all);
    final week = ClassicStatement(b, stats, Period.week.at(0, shift: -1));
    final food = week.categories.first;
    expect((food.label, food.rows.length, food.sum), ('餐饮', 18, 80750));
    expect(week.paid, 180341);
    expect(b.postedTotal(food.rows), food.sum);
    final month = ClassicStatement(b, stats, Period.month.at(0));
    final shops = {
      for (final row in month.shops) row.label: (row.rows.length, row.sum),
    };
    expect(shops.length, 42);
    expect(shops['淘宝'], (5, 122960));
    expect(shops['京东'], (5, 91150));
    expect(shops['山姆会员商店'], (2, 81270));
    for (final (offset, meals, shopping) in const [
      (-3, 337380, 124040),
      (-2, 262830, 204760),
      (-1, 275120, 46470),
      (0, 276620, 206910),
    ]) {
      final span = Period.month.at(0, shift: offset);
      final paid = b.allocations(span, posted: true);
      expect((paid['food'], paid['market']), (meals, shopping));
    }
  });

  testWidgets(
    'F17 calendarDay selects an unposted day then opens a sample January bill from the month queue',
    (t) async {
      await _sample(t);
      await hit(t, by('tab-1'));
      final LedgerBook book = _owner(t).book;
      final count = book.records.length;
      await hit(t, by('date-1'));
      expect(by('calendar-no-due'), findsOneWidget);
      expect(find.text('12月流水'), findsOneWidget);
      expect(find.text('结余 ¥10,628.04', findRichText: true), findsOneWidget);
      await _see(t, by('calendar-month-totals'));
      expect(by('calendar-month-empty'), findsOneWidget);
      await t.dragFrom(const Offset(100, 195), const Offset(0, 300));
      await t.pumpAndSettle();
      await t.drag(by('calendar-swipe'), const Offset(-265, 0));
      await t.pumpAndSettle();
      expect(find.text('1月1日 周五'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('1月1日.*2 笔周期账单')), findsOneWidget);
      await hit(t, by('date-6'));
      expect(find.text('1月4日 周一'), findsOneWidget);
      expect(find.text('1月4日  ·  待扣'), findsOneWidget);
      expect(find.text('2027年1月流水'), findsOneWidget);
      await _see(t, by('calendar-month-totals'));
      expect(find.text('2027年1月还要扣 ¥1,989.20'), findsOneWidget);
      expect(book.records.length, count);
      final due = book
          .upcoming(3, 33)
          .firstWhere((e) => e.title == 'YouTube Premium');
      final monthly = by('calendar-month-${due.id}-${due.day}');
      await t.dragFrom(const Offset(170, 477), const Offset(0, -240));
      await t.pumpAndSettle();
      await _see(t, monthly);
      await hit(t, monthly);
      expect(by('confirm-due'), findsOneWidget);
      await hit(t, find.text('暂停'));
      await pop(t);
      expect(find.text('YouTube Premium'), findsNothing);
      await t.dragFrom(const Offset(170, 140), const Offset(0, 350));
      await t.pumpAndSettle();
      expect(
        find.text('2027年1月还要扣 ${book.showTotal(book.scheduledExpense(3, 33))}'),
        findsOneWidget,
      );
      expect(book.records.length, count);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F17 separates projected income and expenses without leaking amounts in private mode',
    (t) async {
      await _sample(t, compact: true);
      final dynamic host = _owner(t);
      final book = host.book as LedgerBook;
      host.change(() {
        book.add(
          const Entry(
            1,
            '08:00',
            '未来工资',
            123456,
            Kind.pay,
            flow: Flow.planned,
            plannedFlow: Flow.income,
            account: '',
            categoryId: 'pay',
          ),
        );
        book.add(
          const Entry(
            2,
            '10:00',
            '房租预约',
            21412,
            Kind.home,
            flow: Flow.planned,
            account: '',
            categoryId: 'home',
          ),
        );
      });
      await hit(t, by('tab-1'));
      await hit(t, by('date-1'));
      await t.drag(by('calendar-selected-day'), const Offset(0, -327));
      await t.pumpAndSettle();
      await _see(t, by('calendar-month-totals'));
      expect(find.text('12月还要扣 ¥214.12'), findsOneWidget);
      expect(find.text('12月待收 ¥1,234.56'), findsOneWidget);
      expect(find.text('结余 ¥10,628.04', findRichText: true), findsOneWidget);
      host.change(() => host.hidden = true);
      await t.pumpAndSettle();
      expect(find.text('12月待收 ••••'), findsOneWidget);
      for (final phrase in ['1,234.56', '214.12', '10,628.04']) {
        expect(find.textContaining(phrase, findRichText: true), findsNothing);
        expect(
          find.bySemanticsLabel(RegExp(RegExp.escape(phrase))),
          findsNothing,
        );
      }
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F24 a report picker can close without changing the period and marks the current slot',
    (t) async {
      await _sample(t);
      await hit(t, by('tab-3'));
      final dynamic host = _owner(t);
      for (final period in [1, 0, 2]) {
        await hit(t, by('classic-report-$period'));
        final span = host.window.span;
        await hit(t, by('classic-period'));
        expect(find.bySemanticsLabel(RegExp('今天在这里')), findsOneWidget);
        expect(find.bySemanticsLabel('关闭'), findsOneWidget);
        await hit(t, by('classic-sheet-close'));
        expect(host.window.span, span);
        expect(find.byType(BottomSheet), findsNothing);
      }
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F25 touching a donut sector selects that category, tapping its centre opens the exact receipts',
    (t) async {
      await _sample(t);
      await hit(t, by('tab-3'));
      await t.drag(by('classic-summary'), const Offset(0, -438));
      await t.pumpAndSettle();
      final donut = by('classic-donut');
      await _see(t, donut);
      final box = t.getRect(donut);
      final centre = box.center;
      await t.tapAt(centre + Offset(0, box.width * .42));
      await t.pumpAndSettle();
      expect(_owner(t).window.selected, '餐饮');
      await t.tapAt(centre);
      await t.pumpAndSettle();
      expect(find.text('餐饮 · 12月'), findsOneWidget);
      expect(find.text('68 笔'), findsOneWidget);
      expect(find.text('¥2,766.20'), findsWidgets);
      await hit(t, by('classic-sheet-close'));
      expect(find.byType(BottomSheet), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F25 exposes category and merchant tabs after leaving a receipt',
    (t) async {
      t.view.devicePixelRatio = 2;
      t.view.physicalSize = const Size(720, 1440);
      t.view.padding = const FakeViewPadding(top: 56);
      addTearDown(t.view.reset);
      await t.pumpWidget(const Ledger());
      await t.pumpAndSettle();
      await hit(t, by('tab-3'));
      await hit(t, by('classic-counter-flow'));
      await pop(t);
      await probe.drag(t, [
        [122, 575, 0],
        [122, 95, 575],
        [122, 95, 762],
      ]);
      await probe.advance(t, 615);
      final item = by('classic-kind-1');
      void verifyPlacement() {
        final row = probe.snapshot(t).singleWhere((e) => e['name'] == '商户');
        final centre = row['center'] as List<double>;
        expect(row['tap'], isTrue);
        expect(t.getRect(item).contains(Offset(centre[0], centre[1])), isTrue);
      }

      verifyPlacement();
      final category = by('classic-category-0');
      final name = t
          .widget<Text>(
            find.descendant(of: category, matching: find.byType(Text)).first,
          )
          .data!;
      await hit(t, category);
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.textContaining('$name · '),
        ),
        findsOneWidget,
      );
      await pop(t);
      verifyPlacement();
      await hit(t, by('classic-kind-1'));
      expect(find.text('未选商户的支出按名称汇总'), findsNothing);
      expect(find.byKey(const Key('classic-merchant-0')), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F27 missing quotes stay distinct from priced zero in currency drill-downs',
    (t) async {
      await _sample(t);
      final dynamic host = _owner(t);
      final book = host.book as LedgerBook;
      host.change(() {
        book.rates.remove('BTC');
        book.rates['USD'] = const Quote(
          7200000,
          '2026-12-31',
          'ExchangeRate-API',
        );
        book.add(
          const Entry(
            0,
            '16:40',
            '链上小额',
            0,
            Kind.food,
            account: '',
            unit: 'BTC',
            nativeAmount: 1,
          ),
        );
      });
      await hit(t, by('tab-3'));
      await t.drag(by('classic-summary'), const Offset(0, -486));
      await t.pumpAndSettle();
      await t.dragFrom(const Offset(191, 487), const Offset(0, -286));
      await t.pumpAndSettle();
      expect(find.text('1 笔缺少报价，未计入折合'), findsOneWidget);
      await _see(t, by('classic-unit-BTC'));
      expect(find.textContaining('ExchangeRate-API'), findsNothing);
      expect(find.textContaining('CoinGecko'), findsNothing);
      expect(find.text('在线汇率 · 12月31日'), findsOneWidget);
      await hit(t, by('report-rates'));
      expect(by('price-refresh'), findsOneWidget);
      expect(find.textContaining('ExchangeRate-API'), findsOneWidget);
      await pop(t);
      await hit(t, by('classic-unit-BTC'));
      final sheet = find.byType(BottomSheet);
      Finder inside(String text) =>
          find.descendant(of: sheet, matching: find.textContaining(text));
      expect(inside('未折算'), findsOneWidget);
      expect(inside('1 笔缺少报价'), findsOneWidget);
      expect(inside('¥0.00'), findsNothing);
      expect(inside('0.00000001'), findsWidgets);
      await hit(t, by('classic-sheet-close'));
      host.change(() {
        book.rates['BTC'] = const Quote(250000000000, '', '手动');
        book.add(
          const Entry(
            0,
            '16:41',
            '有价小额',
            0,
            Kind.food,
            account: '',
            unit: 'BTC',
            nativeAmount: 1,
          ),
        );
      });
      await t.pumpAndSettle();
      await hit(t, by('classic-unit-BTC'));
      expect(inside('1 笔缺少报价'), findsOneWidget);
      expect(inside('未折算'), findsNothing);
      expect(inside('¥0.00'), findsWidgets);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F29 category history excludes the unfinished month, hidden mode does not expose its estimate',
    (t) async {
      await _sample(t);
      await hit(t, by('tab-3'));
      await hit(t, by('classic-cap-list'));
      expect(find.textContaining('平时约 ¥2,918'), findsOneWidget);
      expect(find.textContaining('平时约 ¥1,251'), findsOneWidget);
      expect(find.textContaining('平时约 ¥4,418'), findsOneWidget);
      expect(find.textContaining('本月 ¥4,364.90'), findsOneWidget);
      await pop(t);
      final dynamic host = _owner(t);
      host.change(() => host.hidden = true);
      await t.pumpAndSettle();
      await hit(t, by('classic-cap-list'));
      expect(find.textContaining('平时约'), findsNothing);
      expect(find.bySemanticsLabel(RegExp('4,418|4,364')), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F17 F24 F28 F52 a switch to USD agrees across calendar, summary, budget and income details',
    (t) async {
      await _sample(t);
      await _search(t, '汇率与币价');
      await hit(t, by('price-base'));
      await hit(t, by('base-USD'));
      await pop(t);
      await hit(t, by('tab-1'));
      expect(find.textContaining('3,553.15'), findsWidgets);
      final switcher = by('calendar-month-expense');
      expect(t.getSemantics(switcher).label, contains('1,960.94'));
      await hit(t, switcher);
      expect(find.textContaining('3,553.15'), findsWidgets);
      expect(find.textContaining('1,592.22'), findsWidgets);
      expect(find.textContaining('67.62'), findsWidgets);
      expect(find.textContaining('18.54'), findsWidgets);
      expect(find.textContaining('1,793.29'), findsWidgets);
      expect(find.textContaining('167.65'), findsWidgets);
      expect(find.textContaining('部分旧账'), findsNothing);
      await hit(t, by('classic-counter-flow'));
      expect(find.text('12月 · 收入来源'), findsOneWidget);
      expect(find.textContaining('3,553.15'), findsWidgets);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F28 F29 F30 F52 a budget below one display cent is cleared only by typing zero',
    (t) async {
      await _sample(t);
      final dynamic owner = _owner(t);
      final LedgerBook b = owner.book;
      owner.change(() {
        b.base = 'USD';
        b.budget = 1;
        b.weekBudget = 2;
        b.caps['food'] = 3;
      });
      await _search(t, '全部设置');
      await hit(t, by('book-settings'));
      for (final id in ['monthly-budget', 'weekly-budget']) {
        await hit(t, by(id));
        await hit(t, find.text('完成'));
      }
      await hit(t, find.text('分类预算'));
      await hit(t, by('classic-cap-food'));
      await hit(t, find.text('完成'));
      expect((b.budget, b.weekBudget, b.caps['food']), (1, 2, 3));
      await hit(t, by('classic-cap-food'));
      await hit(t, by('amount-0'));
      await hit(t, find.text('完成'));
      expect(b.caps, isNot(contains('food')));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'F51 F52 a manual cross quote, displayed base, saved budget and booked amount survive a cold personal ledger',
    (t) async {
      final bridge = t.binding.defaultBinaryMessenger;
      bridge.setMockMethodCallHandler(device, (_) async => null);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(375, 780);
      addTearDown(() {
        t.view.reset();
        bridge.setMockMethodCallHandler(device, null);
      });
      final dir = (await t.runAsync(isolated))!;
      final lib = (await t.runAsync(() => personal(dir)))!;
      final book = lib.book;
      book.rates['USD'] = const Quote(7250000, '', '内置');
      book.budget = 72500;
      book.add(
        const Entry(
          0,
          '12:01',
          '午餐',
          7250,
          Kind.food,
          account: '',
          categoryId: 'food',
          unit: 'USD',
          nativeAmount: 1000,
        ),
      );
      expect(await t.runAsync(() => lib.save()), isTrue);
      await t.pumpWidget(Ledger(library: lib));
      await t.pumpAndSettle();
      await _search(t, '汇率与币价');
      await hit(t, by('price-base'));
      await hit(t, by('base-USD'));
      await hit(t, by('price-CNY'));
      for (final k in ['0', '.', '1', '2', '5']) {
        await hit(t, by('price-key-$k'));
      }
      await hit(t, by('price-save'));
      expect(book.rate('USD'), 8000000);
      expect(book.records.values.single.fen, 7250);
      await _close(t, lib);
      final disk = Library(dir);
      await t.runAsync(() => disk.open());
      final saved = disk.book;
      expect(disk.demo, isFalse);
      expect(
        (saved.base, saved.rate('USD'), saved.budget),
        ('USD', 8000000, 72500),
      );
      expect(saved.rates['USD']!.manual, isTrue);
      expect(saved.records.values.single.raw, 1000);
      expect(saved.records.values.single.fen, 7250);
      await t.pumpWidget(Ledger(library: disk));
      await t.pumpAndSettle();
      await _search(t, '汇率与币价');
      await hit(t, by('price-CNY'));
      await hit(t, by('price-restore'));
      expect(saved.rate('USD'), 7250000);
      expect(saved.inBase(saved.budget), 10000);
      expect(saved.records.values.single.fen, 7250);
      await _close(t, disk);
    },
  );
}
