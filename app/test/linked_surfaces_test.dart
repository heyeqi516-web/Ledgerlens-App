import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/book.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;
import 'studio_harness.dart' show back, hit, id, ownerOf;

void main() {
  setUp(() => setBookDay(sampleDay));
  tearDown(() => setBookDay(sampleDay));
  Future<void> reveal(WidgetTester t, String name) async {
    await Scrollable.ensureVisible(t.element(id(name)), alignment: .5);
    await t.pumpAndSettle();
    expect(id(name).hitTestable(), findsOneWidget);
    await hit(t, name);
  }

  testWidgets(
    'the pages share an edge and reverse from the last painted frame',
    (t) async {
      await boot(t, classic: true);
      double position(int i) {
        final slide = find
            .descendant(
              of: id('classic-tab-$i'),
              matching: find.byType(SlideTransition),
            )
            .first;
        final motion = t.widget<SlideTransition>(slide).position.value;
        expect(motion.dy, 0);
        return motion.dx;
      }

      Future<void> start(int index) async {
        await t.tap(id('tab-$index'));
        await t.pump();
      }

      await start(1);
      await t.pump(const Duration(milliseconds: 90));
      final from = position(0), to = position(1);
      expect(to, inExclusiveRange(0, 1));
      expect(to - from, closeTo(1, 1e-5));
      await start(0);
      expect(position(1), closeTo(to, 1e-5));
      expect(position(0), closeTo(from, 1e-5));
      await t.pumpAndSettle();
      expect(position(0), 0);
      expect(t.widget<Offstage>(id('classic-tab-1')).offstage, isTrue);
      await start(3);
      await t.pump(const Duration(milliseconds: 65));
      final homeX = position(0), reportX = position(3);
      await start(4);
      expect(position(0), closeTo(homeX, 1e-5));
      expect(position(3), closeTo(reportX, 1e-5));
      expect(position(4) - position(3), closeTo(1, 1e-5));
      await t.pumpAndSettle();
      expect(position(4), 0);
      expect(t.widget<Offstage>(id('classic-tab-0')).offstage, isTrue);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'one draft docks with the drawer and cancelling discard keeps it intact',
    (t) async {
      await boot(
        t,
        classic: true,
        size: const Size(320, 660),
        night: true,
        scale: 1.35,
      );
      final owner = ownerOf(t);
      final b = owner.book as LedgerBook;
      final count = b.records.length;
      final draft = <String, dynamic>{'amount': '26+3', 'title': '晚餐草稿'};
      owner.change(() => b.draft = draft);
      await t.pumpAndSettle();
      final slip = id('draft-ticket');
      final start = t.getCenter(slip);
      expect(start.dx, greaterThan(245));
      expect(find.text('继续填写草稿'), findsNothing);
      expect(find.text('晚餐草稿'), findsNothing);
      final gesture = await t.startGesture(t.getCenter(id('drawer-grip')));
      await gesture.moveBy(const Offset(0, -36));
      await t.pump();
      await gesture.moveBy(const Offset(0, -48));
      await t.pump();
      expect(t.getCenter(slip).dx, lessThan(start.dx));
      await gesture.moveBy(const Offset(0, -230));
      await gesture.up();
      await t.pumpAndSettle();
      expect(slip.hitTestable(), findsOneWidget);
      expect(t.getCenter(slip).dy, lessThan(start.dy));
      await t.longPress(slip);
      await t.pumpAndSettle();
      expect(find.text('丢弃草稿？'), findsOneWidget);
      await back(t);
      expect(b.draft, same(draft));
      await t.longPress(slip);
      await t.pumpAndSettle();
      await t.tap(find.text('丢弃').last);
      await t.pumpAndSettle();
      expect(b.draft, isNull);
      expect(slip, findsNothing);
      expect(b.records.length, count);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'draft slip tracks the finger, returns on cancel and throws away with undo',
    (t) async {
      await boot(t, classic: true);
      final owner = ownerOf(t);
      final b = owner.book as LedgerBook;
      final old = b.records.length;
      final originalDay = owner.day;
      final draft = <String, dynamic>{'amount': '18', 'title': '工作餐'};
      owner.change(() => b.draft = draft);
      await t.pumpAndSettle();
      final ticket = id('draft-ticket');
      final origin = t.getCenter(ticket);
      final reverse = await t.startGesture(origin);
      await reverse.moveBy(const Offset(-84, 0));
      await t.pump();
      expect(id('draft-bin'), findsOneWidget);
      await reverse.moveTo(origin);
      await reverse.up();
      await t.pumpAndSettle();
      expect(b.draft, same(draft));
      expect(id('draft-bin'), findsNothing);
      final cancelled = await t.startGesture(origin);
      await cancelled.moveBy(const Offset(-86, 0));
      await cancelled.cancel();
      await t.pumpAndSettle();
      expect(b.draft, same(draft));
      await t.fling(ticket, const Offset(-42, -14), 1450);
      await t.pumpAndSettle();
      expect(ticket, findsNothing);
      expect(b.draft, isNull);
      await t.tap(find.text('撤销'));
      await t.pumpAndSettle();
      expect(b.draft, same(draft));
      await t.drag(ticket, const Offset(-108, 8));
      await t.pumpAndSettle();
      expect(b.draft, isNull);
      expect(owner.day, originalDay);
      expect(b.records.length, old);
      final newer = <String, dynamic>{'title': '新的午餐', 'amount': '25'};
      owner.change(() => b.draft = newer);
      await t.pumpAndSettle();
      await t.tap(find.text('撤销'));
      await t.pumpAndSettle();
      expect(b.draft, same(newer));
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'first over-budget day opens only that day and leaves the weekly switch intact',
    (t) async {
      await boot(t, classic: true);
      final owner = ownerOf(t);
      final b = LedgerBook.blank(demo: true)
        ..budget = 10000
        ..weekBudget = 7500;
      b.add(const Entry(-4, '10:10', '周末超市', 9000, Kind.food, account: ''));
      b.add(const Entry(-2, '09:10', '面包店', 1250, Kind.food, account: ''));
      b.add(const Entry(0, '10:10', '今天早饭', 1000, Kind.food, account: ''));
      owner.change(() => owner.book = b);
      await t.pumpAndSettle();
      await hit(t, 'drawer-grip');
      await hit(t, 'summary-budget');
      expect(id('budget-trace'), findsOneWidget);
      expect(find.textContaining('12月27日  首次超支'), findsOneWidget);
      await hit(t, 'budget-day');
      final list = find.byType(BottomSheet).last;
      expect(
        find.descendant(of: list, matching: find.text('面包店')),
        findsWidgets,
      );
      expect(
        find.descendant(of: list, matching: find.text('今天早饭')),
        findsNothing,
      );
      await back(t);
      await t.tapAt(
        t.getRect(id('budget-focus')).centerLeft + const Offset(20, 0),
      );
      await t.pumpAndSettle();
      expect(find.text('本周预算'), findsOneWidget);
      expect(find.textContaining('单日最高'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'gap links to the triggering bill, the projection and the correct transfer account',
    (t) async {
      await boot(t, classic: true, night: true);
      final owner = ownerOf(t);
      expect(owner.prefs['film'], isNull);
      final before = (owner.book as LedgerBook).balance('Plasma 卡');
      await hit(t, 'drawer-grip');
      await reveal(t, 'indicator-1');
      expect(id('gap-plot-Plasma 卡'), findsOneWidget);
      await reveal(t, 'gap-cause-Plasma 卡');
      expect(find.text('暂停'), findsOneWidget);
      await back(t);
      await reveal(t, 'gap-forecast-Plasma 卡');
      expect(find.text('最大缺口'), findsOneWidget);
      expect(find.textContaining('69.05', findRichText: true), findsWidgets);
      await back(t);
      owner.change(() => owner.prefs['film'] = true);
      await t.pumpAndSettle();
      await reveal(t, 'gap-forecast-Plasma 卡');
      expect(find.text('最大缺口'), findsOneWidget);
      expect(find.textContaining('69.05', findRichText: true), findsNothing);
      expect(find.textContaining('55.94', findRichText: true), findsNothing);
      expect(find.text('计划收支'), findsOneWidget);
      await t.tap(find.text('90 天').first);
      await t.pumpAndSettle();
      await back(t);
      await reveal(t, 'gap-fund-Plasma 卡');
      expect(
        find.descendant(of: id('into'), matching: find.text('Plasma 卡')),
        findsOneWidget,
      );
      await back(t);
      expect((owner.book as LedgerBook).balance('Plasma 卡'), before);
      expect(t.takeException(), isNull);
    },
  );
}
