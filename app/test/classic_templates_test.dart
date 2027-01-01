import 'hold_harness.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Flow;

import 'overview_test.dart' show boot;
import 'posting_test.dart' show tap, press;

Finder id(String name) => find.byKey(Key(name));
Future<void> reveal(WidgetTester t, String key) async {
  final finder = id(key).last;
  await t.ensureVisible(finder);
  await t.pumpAndSettle();
  await t.tap(finder);
  await t.pumpAndSettle();
}

Future<void> pop(WidgetTester t) async {
  await t.binding.handlePopRoute();
  await t.pumpAndSettle();
}

Future<void> dragCell(WidgetTester t, Finder cell, Finder target) async {
  final destination = t.getCenter(target);
  final g = await t.startGesture(t.getCenter(cell));
  await t.pump(const Duration(milliseconds: 600));
  await g.moveTo(destination);
  await t.pump();
  await g.up();
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'closing a sheet twice cannot tap the book switch before the sheet leaves',
    (t) async {
      await boot(t, classic: true, size: const Size(394, 877));
      final switcher = id('use-personal');
      final area = t.getRect(switcher);
      await selectQuickHold(t);
      await t.longPress(find.byIcon(Icons.add_rounded).first);
      await t.pumpAndSettle();
      final grip = id('receipt-close');
      final route = ModalRoute.of(t.element(grip))!;
      final point = t.getCenter(grip);
      expect(area.contains(point), isTrue);
      await t.tapAt(point);
      await t.pump(const Duration(milliseconds: 45));
      expect(route.animation!.status, AnimationStatus.reverse);
      await t.tapAt(point);
      await t.pumpAndSettle();
      expect(id('quick-manage'), findsNothing);
      expect(find.text('切换到个人账本？'), findsNothing);
      expect(switcher.hitTestable(), findsOneWidget);
      await t.tapAt(point);
      await t.pumpAndSettle();
      expect(find.text('切换到个人账本？'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'classic templates: create, preview, edit, reorder, delete and undo',
    (t) async {
      await boot(t, classic: true, size: const Size(360, 745));
      await selectQuickHold(t);
      await t.longPress(find.byIcon(Icons.add_rounded).first);
      await t.pumpAndSettle();
      expect(id('quick-manage'), findsOneWidget);
      await tap(t, const Key('quick-manage'));
      expect(id('quick-add'), findsOneWidget);
      expect(find.text('长按拖动排序'), findsNothing);
      expect(find.byIcon(Icons.drag_handle_rounded), findsWidgets);
      await tap(t, const Key('quick-add'));
      await t.enterText(id('quick-name'), '冰拿铁');
      await t.pumpAndSettle();
      await tap(t, const Key('quick-amount'));
      await tap(t, const Key('amount-4'));
      await tap(t, '完成');
      expect(find.text('¥4.00'), findsWidgets);
      await t.longPress(id('quick-amount'));
      await t.pumpAndSettle();
      await press(t, '10+3');
      await tap(t, const Key('key-保存'));
      await reveal(t, 'quick-shop-瑞幸咖啡');
      await reveal(t, 'quick-account-toggle');
      await reveal(t, 'quick-account-微信');
      await reveal(t, 'quick-account-toggle');
      expect(id('quick-account-微信'), findsOneWidget);
      await reveal(t, 'quick-save');
      expect(find.textContaining('冰拿铁  ¥13.00'), findsOneWidget);
      await t.tap(find.textContaining('冰拿铁  ¥13.00'));
      await t.pumpAndSettle();
      await t.enterText(id('quick-name'), '热拿铁');
      await t.pumpAndSettle();
      await reveal(t, 'quick-save');
      final newItem = find.textContaining('热拿铁  ¥13.00'),
          snack = find.textContaining('零食  ¥12.00');
      final before = t.getCenter(snack);
      await dragCell(t, newItem, snack);
      expect(t.getCenter(newItem).dy, closeTo(before.dy, 1));
      expect(t.getCenter(newItem).dx, closeTo(before.dx, 14));
      await t.tap(find.byIcon(Icons.delete_outline_rounded).first);
      await t.pumpAndSettle();
      expect(id('quick-undo'), findsOneWidget);
      expect(find.textContaining('咖啡  ¥15.90'), findsNothing);
      await tap(t, const Key('quick-undo'));
      expect(find.textContaining('咖啡  ¥15.90'), findsOneWidget);
      await pop(t);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'hand panel: edit before posting, dismiss and post with one tap on compact dark screen',
    (t) async {
      await boot(
        t,
        classic: true,
        size: const Size(320, 660),
        scale: 1.4,
        night: true,
      );
      Future<void> open() async {
        await tap(t, const Key('dock-search'));
        await reveal(t, 'action-随手记');
        expect(id('quick-manage'), findsOneWidget);
      }

      await open();
      await t.longPress(find.text('咖啡').last);
      await t.pumpAndSettle();
      expect(id('merchant'), findsOneWidget);
      await pop(t);
      expect(id('quick-manage'), findsNothing);
      await open();
      await t.tap(find.text('咖啡').last);
      await t.pumpAndSettle();
      expect(id('quick-manage'), findsNothing);
      expect(find.textContaining('13,105', findRichText: true), findsWidgets);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'classic category order applies to the picker and custom icon persists',
    (t) async {
      await boot(t, classic: true);
      await tap(t, const Key('dock-search'));
      await reveal(t, 'action-分类');
      expect(find.text('长按拖动排序'), findsNothing);
      expect(find.byIcon(Icons.drag_handle_rounded), findsWidgets);
      await tap(t, '收入');
      expect(id('catalog-true'), findsOneWidget);
      await tap(t, '支出');
      expect(id('catalog-false'), findsOneWidget);
      expect(
        t.getCenter(id('category-food')).dy,
        t.getCenter(id('category-coffee')).dy,
      );
      await dragCell(t, id('category-food'), id('category-coffee'));
      expect(
        t.getCenter(id('category-food')).dx,
        greaterThan(t.getCenter(id('category-coffee')).dx),
      );
      await tap(t, const Key('category-food'));
      await t.enterText(id('category-name'), '午饭');
      await t.pumpAndSettle();
      await t.tap(find.byIcon(Icons.local_pizza_outlined).last);
      await t.pumpAndSettle();
      await reveal(t, 'save-category');
      await pop(t);
      await t.tap(find.byIcon(Icons.add_rounded).first);
      await t.pumpAndSettle();
      expect(
        t.getCenter(id('cat-food')).dx,
        greaterThan(t.getCenter(id('cat-coffee')).dx),
      );
      expect(
        find.descendant(
          of: id('cat-food'),
          matching: find.byIcon(Icons.local_pizza_outlined),
        ),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    },
  );
}
