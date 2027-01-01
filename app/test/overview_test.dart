import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/main.dart';
import 'package:ledger/services.dart' show SendJson;
import 'package:ledger/book.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

Future<void> boot(
  WidgetTester t, {
  Size size = const Size(394, 853),
  double scale = 1,
  bool night = false,
  bool classic = false,
  bool referenceSurface = false,
  SendJson? transport,
}) async {
  if (referenceSurface) {
    useReferenceSurface(true);
    addTearDown(() => useReferenceSurface(false));
  }
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  t.view.padding = const FakeViewPadding(top: 34, bottom: 19);
  t.platformDispatcher.textScaleFactorTestValue = scale;
  t.platformDispatcher.platformBrightnessTestValue = night
      ? Brightness.dark
      : Brightness.light;
  addTearDown(() {
    t.view.reset();
    t.platformDispatcher.clearAllTestValues();
  });
  await t.pumpWidget(Ledger(planG: !classic, transport: transport));
  await t.pumpAndSettle();
}

void main() {
  test('sample totals exclude upcoming bills and round-trip in fen', () {
    final book = SampleBook();
    expect(book.on(0).sum(Flow.expense), 6650);
    expect(book.on(-2).sum(Flow.income), 80000);
    expect(book.on(-3), isEmpty);
    expect(book.month(today).sum(Flow.expense), 538350);
    expect(book.month(today).sum(Flow.income), 1280000);
    expect(book.all.pending.sum(Flow.planned), 3600);
    expect(book.all.every((e) => e.fen > 0), true);
    expect(parseAmount('18.5'), 1850);
    expect(parseAmount('0.009'), null);
    expect(parseAmount('1e5'), null);
    expect(dayOffset(dateAt(3)), 3);
  });
  final deck = find.byKey(const Key('deck'));
  final stub = find.byKey(const ValueKey('tear-0-12:20-小满食堂'));
  testWidgets('turn, reverse, ruler, independent month and empty state', (
    t,
  ) async {
    await boot(t);
    expect(find.text('小满食堂 等 3 笔'), findsOneWidget);
    await t.timedDrag(
      deck,
      const Offset(130, 0),
      const Duration(milliseconds: 540),
    );
    await t.pumpAndSettle();
    expect(find.text('昨天'), findsOneWidget);
    await t.drag(deck, const Offset(-130, 0));
    await t.pumpAndSettle();
    expect(find.text('今天'), findsOneWidget);
    final scale = find.byKey(const Key('ruler'));
    await t.tapAt(t.getCenter(scale) + const Offset(149, 0));
    await t.pumpAndSettle();
    expect(find.text('1月1日'), findsNWidgets(2));
    expect(find.text('12月支出'), findsOneWidget);
    expect(find.text('暂无记录'), findsOneWidget);
  });
  testWidgets('short tear returns, full tear opens the same unmodified entry', (
    t,
  ) async {
    await boot(t);
    await t.drag(stub, const Offset(29, 1));
    await t.pumpAndSettle();
    expect(find.text('账目详情'), findsNothing);
    await t.drag(stub, const Offset(82, 1));
    await t.pumpAndSettle();
    expect(find.text('账目详情'), findsOneWidget);
    expect(find.text('小满食堂'), findsWidgets);
    await t.tap(find.byIcon(Icons.close_rounded));
    await t.pumpAndSettle();
    expect(stub, findsOneWidget);
    expect(find.text('小满食堂 等 3 笔'), findsOneWidget);
    await t.tap(stub);
    await t.pumpAndSettle();
    expect(find.text('账目详情'), findsOneWidget);
  });
  testWidgets('hidden totals cover vouchers, tag and detail', (t) async {
    await boot(t);
    await t.tap(find.byIcon(Icons.visibility_outlined));
    await t.pumpAndSettle();
    expect(find.text('−¥42.00'), findsNothing);
    await t.tap(stub);
    await t.pumpAndSettle();
    expect(find.textContaining('42.00', findRichText: true), findsNothing);
  });
  testWidgets(
    'narrow dark screen with enlarged text scrolls vertically without tearing',
    (t) async {
      await boot(t, size: const Size(320, 700), scale: 1.5, night: true);
      await t.drag(deck, const Offset(0, -170));
      await t.pumpAndSettle();
      await t.drag(stub, const Offset(6, -220));
      await t.pumpAndSettle();
      expect(find.text('账目详情'), findsNothing);
      expect(find.text('今天'), findsOneWidget);
    },
  );

  testWidgets('a cancelled gesture or shallow drag never advances the day', (
    t,
  ) async {
    await boot(t);
    final hand = await t.startGesture(t.getCenter(deck));
    await hand.moveBy(const Offset(-115, 1));
    await t.pump();
    await hand.moveBy(const Offset(26, 0));
    await t.pump();
    await hand.cancel();
    await t.pumpAndSettle();
    expect(find.text('今天'), findsOneWidget);
    await t.timedDrag(
      deck,
      const Offset(33, 0),
      const Duration(milliseconds: 410),
    );
    await t.pumpAndSettle();
    expect(find.text('今天'), findsOneWidget);
    final pull = await t.startGesture(t.getCenter(stub));
    await pull.moveBy(const Offset(75, 1));
    await t.pump();
    await pull.cancel();
    await t.pumpAndSettle();
    expect(find.text('账目详情'), findsNothing);
  });
  testWidgets('tag flips and budget, insert and undo update the same totals', (
    t,
  ) async {
    await boot(t);
    await t.tap(find.text('预算剩余'));
    await t.pumpAndSettle();
    await t.tap(find.text('预算上限'));
    await t.pumpAndSettle();
    for (final key in ['清空', '5', '4', '0', '0']) {
      await t.tap(find.byKey(Key('key-$key')));
      await t.pump();
    }
    await t.tap(find.text('保存'));
    await t.pumpAndSettle();
    expect(find.text('¥16.50'), findsOneWidget);
    await t.tap(find.byIcon(Icons.add_rounded));
    await t.pumpAndSettle();
    for (final key in ['2', '0', '完成']) {
      await t.tap(find.byKey(Key('key-$key')));
      await t.pump();
    }
    await t.pumpAndSettle();
    expect(find.text('本月超出'), findsOneWidget);
    expect(find.text('¥3.50'), findsOneWidget);
    await t.tap(find.text('撤销'));
    await t.pumpAndSettle();
    expect(find.text('¥16.50'), findsOneWidget);
  });

  Future<void> tapTab(WidgetTester t, int index) async {
    await t.tap(find.byKey(Key('tab-$index')));
    await t.pumpAndSettle();
  }

  testWidgets('tabs own their pages, only add opens a form, context survives', (
    t,
  ) async {
    await boot(t);
    for (final icon in [Icons.search_rounded, Icons.tune_rounded]) {
      await t.tap(find.byIcon(icon));
      await t.pumpAndSettle();
      await t.tap(find.byIcon(Icons.close_rounded));
      await t.pumpAndSettle();
    }
    await tapTab(t, 1);
    expect(find.text('日历'), findsWidgets);
    expect(find.byType(BottomSheet), findsNothing);
    await t.tap(find.byKey(const Key('date--1')));
    await t.pumpAndSettle();
    await tapTab(t, 2);
    expect(find.textContaining('昨天 '), findsOneWidget);
    await t.tap(find.byIcon(Icons.close_rounded));
    await t.pumpAndSettle();
    await tapTab(t, 3);
    expect(find.text('分类构成'), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    await t.tap(find.text('饼图'));
    await t.pumpAndSettle();
    await tapTab(t, 4);
    expect(find.text('净资产'), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    await t.tap(find.text('银行卡'));
    await t.pumpAndSettle();
    await tapTab(t, 3);
    expect(find.text('圆环图'), findsOneWidget);
    await tapTab(t, 1);
    expect(find.textContaining('12月28日'), findsWidgets);
    await tapTab(t, 0);
    expect(find.text('今天'), findsOneWidget);
  });
  testWidgets(
    'calendar range enters report inclusively and back restores selection',
    (t) async {
      await boot(t);
      await t.tap(find.text('今天'));
      await t.pumpAndSettle();
      await t.tap(find.text('选区'));
      await t.pumpAndSettle();
      for (final i in [-1, 0]) {
        await t.tap(find.byKey(Key('date-$i')));
        await t.pumpAndSettle();
      }
      expect(find.textContaining('2 天   ·   支出 ¥250.50'), findsOneWidget);
      await t.tap(find.text('查看报告'));
      await t.pumpAndSettle();
      expect(find.text('分类构成'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('查看报告'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(deck, findsOneWidget);
    },
  );
  testWidgets(
    'fast deck gestures stop at a single day, ruler scrubs multiple days',
    (t) async {
      await boot(t);
      await t.fling(deck, const Offset(230, 0), 2900);
      await t.pumpAndSettle();
      expect(find.text('昨天'), findsOneWidget);
      await t.timedDrag(
        find.byKey(const Key('ruler')),
        const Offset(-148, 0),
        const Duration(milliseconds: 650),
      );
      await t.pumpAndSettle();
      expect(find.text('音乐会员'), findsWidgets);
      expect(find.text('12月31日'), findsWidgets);
      expect(find.text('12月支出'), findsOneWidget);
    },
  );
  testWidgets('pages remain usable at 320 dp with scaled type', (t) async {
    await boot(t, size: const Size(320, 700), scale: 1.45, night: true);
    for (final i in [1, 3, 4, 0]) {
      await tapTab(t, i);
    }
  });

  testWidgets(
    'scrubbing moves the fan in both directions, pauses the list, and settles the tag',
    (t) async {
      await boot(t);
      final ruler = find.byKey(const Key('ruler'));
      final before = t.getCenter(find.text('小满食堂 等 3 笔'));
      final angle = find.byKey(const Key('budget-angle'));
      double tilt() => t.widget<Transform>(angle).transform.entry(1, 0);
      final rest = tilt();
      final finger = await t.startGesture(t.getCenter(ruler));
      await finger.moveBy(const Offset(23, 0));
      await t.pump();
      final halfway = t.getCenter(find.text('小满食堂 等 3 笔'));
      expect(halfway.dx, greaterThan(before.dx + 4));
      await finger.moveBy(const Offset(-23, 0));
      await t.pump();
      expect(t.getCenter(find.text('小满食堂 等 3 笔')), before);
      await finger.moveBy(const Offset(62, 0));
      await t.pump();
      await t.pump(const Duration(milliseconds: 43));
      expect((tilt() - rest).abs(), greaterThan(.03));
      expect(
        t.getCenter(find.text('水电费 等 3 笔')).dx,
        greaterThan(before.dx + 2),
      );
      expect(find.text('今天流水'), findsOneWidget);
      await t.pump(const Duration(milliseconds: 118));
      expect(find.text('昨天流水'), findsOneWidget);
      await finger.up();
      await t.pumpAndSettle();
      expect(tilt(), closeTo(rest, .001));
    },
  );

  testWidgets(
    'year month and day share an animated focus, with reversible transitions',
    (t) async {
      await boot(t);
      await tapTab(t, 1);
      final day = find.byKey(const Key('date-0'));
      final month = find.byKey(const Key('month-12'));
      final summary = find.byKey(const Key('day-summary'));
      expect(day, findsOneWidget);
      await t.tap(find.text('年'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 80));
      expect(month, findsOneWidget);
      expect(day, findsOneWidget);
      await t.pumpAndSettle();
      expect(day, findsNothing);
      await t.tap(month);
      await t.pumpAndSettle();
      expect(day, findsOneWidget);
      await t.tap(day);
      await t.pump();
      await t.pump(const Duration(milliseconds: 92));
      expect(day, findsOneWidget);
      expect(summary, findsOneWidget);
      for (final layer in [day, summary]) {
        final transform = t.renderObject(layer).getTransformTo(null);
        expect(transform.entry(0, 0), closeTo(transform.entry(1, 1), .0001));
      }
      await t.tap(find.text('月'));
      await t.pumpAndSettle();
      expect(day, findsOneWidget);
      expect(summary, findsNothing);
      await t.tap(find.text('日').first);
      await t.pumpAndSettle();
      expect(summary, findsOneWidget);
      await t.tap(find.text('年'));
      await t.pumpAndSettle();
      expect(month, findsOneWidget);
    },
  );
  testWidgets(
    'two fingers expand the month under the gesture and collapse it again',
    (t) async {
      await boot(t);
      await tapTab(t, 1);
      await t.tap(find.text('年'));
      await t.pumpAndSettle();
      final month = find.byKey(const Key('month-6'));
      final focus = t.getCenter(month);
      final a = await t.startGesture(focus - const Offset(22, 0), pointer: 1);
      final b = await t.startGesture(focus + const Offset(22, 0), pointer: 2);
      for (int i = 0; i < 7; i++) {
        await a.moveBy(const Offset(-10, 0));
        await b.moveBy(const Offset(10, 0));
        await t.pump(const Duration(milliseconds: 16));
      }
      await a.up();
      await b.up();
      await t.pumpAndSettle();
      expect(find.text('2026 年 6 月'), findsOneWidget);
      final center = t.getCenter(
        find.byKey(ValueKey('date-${dayOffset(DateTime(2026, 6, 17))}')),
      );
      final c = await t.startGesture(center - const Offset(87, 0), pointer: 3);
      final d = await t.startGesture(center + const Offset(87, 0), pointer: 4);
      for (int i = 0; i < 6; i++) {
        await c.moveBy(const Offset(10, 0));
        await d.moveBy(const Offset(-10, 0));
        await t.pump(const Duration(milliseconds: 16));
      }
      await c.up();
      await d.up();
      await t.pumpAndSettle();
      expect(month, findsOneWidget);
      expect(find.text('2026 年'), findsOneWidget);
    },
  );
  testWidgets(
    'wallet selects another card, interrupted motion returns, privacy and back work',
    (t) async {
      await boot(t);
      await tapTab(t, 4);
      final bank = find.byKey(const Key('bank-0')),
          transit = find.byKey(const Key('bank-2'));
      final y = t.getTopLeft(bank).dy;
      await t.tap(find.text('交通卡'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 135));
      expect(t.getTopLeft(transit).dy, greaterThan(y));
      await t.tap(find.text('全部账户').first);
      await t.pumpAndSettle();
      expect(find.text('全部账户'), findsNothing);
      expect(t.getTopLeft(bank).dy, closeTo(y, .1));
      await t.tap(find.text('交通卡'));
      await t.pumpAndSettle();
      expect(t.getTopLeft(transit).dy, closeTo(y, .1));
      expect(find.text('全部账户'), findsWidgets);
      await t.tap(find.text('银行卡'));
      await t.pumpAndSettle();
      expect(t.getTopLeft(bank).dy, closeTo(y, .1));
      await t.tap(find.byIcon(Icons.visibility_outlined));
      await t.pumpAndSettle();
      expect(find.textContaining('14,123', findRichText: true), findsNothing);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('全部账户'), findsNothing);
      expect(find.text('净资产'), findsOneWidget);
    },
  );
}
